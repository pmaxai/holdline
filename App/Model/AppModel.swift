import Foundation
import StoreKit
import SwiftUI
import UIKit
import HoldlineCore

/// A gem purchase waiting for the player to confirm it.
struct GemConfirmation: Identifiable {
    let id = UUID()
    let title: String
    let gems: Int
    /// Shown inside a sheet (the welcome-back sheet) rather than over the tabs.
    let inSheet: Bool
    let perform: () -> Void
}

enum AppTab: Hashable {
    case battle, workshop, lab, army, store
}

enum ActiveSheet: Identifiable {
    case missions
    case settings
    case welcomeBack(OfflineEarnings)
    case starterPack
    case charter

    var id: String {
        switch self {
        case .missions: return "missions"
        case .settings: return "settings"
        case .welcomeBack: return "welcomeBack"
        case .starterPack: return "starterPack"
        case .charter: return "charter"
        }
    }
}

struct RunSummary: Identifiable {
    let id = UUID()
    let result: RunResult
    let rewards: RunRewards
    let bestWave: Int
    let suggestion: WorkshopKind?
    let recovered: Bool
}

struct Toast: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let systemImage: String
}

/// The app's single source of truth: permanent progress (`meta`), the battle,
/// and the services around them.
@MainActor
@Observable
final class AppModel {
    private(set) var meta: MetaGame
    let battle = BattleController()
    let store = StoreService()
    let gameCenter = GameCenterService()

    var tab: AppTab = .battle
    var sheet: ActiveSheet?
    var summary: RunSummary?
    var toast: Toast?
    var now = Date()
    var barrageAiming = false
    var showRetreatConfirm = false
    var gemConfirmation: GemConfirmation?
    var newRecordThisRun = false
    private(set) var runStartBest = 0
    private(set) var storeMessage: String?

    @ObservationIgnored let notifications = NotificationService()
    @ObservationIgnored let audio = AudioEngine()
    @ObservationIgnored let haptics = Haptics()
    @ObservationIgnored let demo: DemoMode?
    @ObservationIgnored private let persistence: Persistence
    @ObservationIgnored private var pendingBalance: Balance?
    @ObservationIgnored private var clock: Timer?
    @ObservationIgnored private var lastSave = Date.distantPast
    @ObservationIgnored private var started = false
    @ObservationIgnored private var toastTask: Task<Void, Never>?

    init(demo: DemoMode? = DemoMode.fromLaunchArguments()) {
        self.demo = demo
        let persistence = Persistence(enabled: demo == nil)
        self.persistence = persistence
        let bundled = BalanceLoader.bundled()
        let balance = BalanceLoader.choose(bundled: bundled, remoteData: persistence.cachedRemoteBalance())
        let now = Date()
        let save: SaveData
        if let demo {
            save = demo.makeSave(now: now, balance: balance)
        } else {
            save = persistence.load() ?? SaveData(now: now)
        }
        meta = MetaGame(save: save, balance: balance)
        if let demo { tab = demo.tab }
        if demo?.reviewPrices == true { store.demoCatalog = DemoMode.reviewCatalog }
        wire()
    }

    var balance: Balance { meta.balance }
    var save: SaveData { meta.save }
    var settings: HoldlineCore.Settings { meta.save.settings }
    var tutorial: TutorialStep { meta.save.tutorial }

    // MARK: - Lifecycle

    func start() {
        guard !started else { return }
        started = true
        applySettings()
        audio.start()
        store.start()
        if demo == nil { gameCenter.start() }
        now = Date()
        meta.observe(now)

        if let abandoned = meta.save.abandonedRun, demo == nil {
            meta.save.abandonedRun = nil
            presentRunEnd(result: abandoned, recovered: true)
        }
        meta.completeFinishedResearch(now: now)
        meta.refreshDaily(now: now)
        if demo == nil, meta.hasOfflineToCollect(now: now) {
            sheet = .welcomeBack(meta.pendingOffline(now: now))
        } else {
            meta.markActive(now: now)
        }
        if summary == nil { startRun() }
        if let demo, let sheet = demo.sheet { self.sheet = sheet }

        clock = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        persist()
        if demo == nil {
            Task { await fetchRemoteBalance() }
        }
    }

    /// True while the welcome-back sheet waits for the player to collect.
    /// The offline clock must not be reset then, or the Scrap it shows is lost.
    private var offlineWaiting: Bool {
        if case .welcomeBack = sheet { return true }
        return false
    }

    func enterBackground() {
        battle.pause()
        guard demo == nil else { return }
        if !offlineWaiting { meta.markActive(now: Date()) }
        persist()
        notifications.reschedule(meta: meta, now: Date())
    }

    func enterForeground() {
        guard started else { return }
        now = Date()
        meta.observe(now)
        let finished = meta.completeFinishedResearch(now: now)
        if !finished.isEmpty { announceResearch(finished) }
        meta.refreshDaily(now: now)
        if demo == nil, sheet == nil, summary == nil, meta.hasOfflineToCollect(now: now) {
            sheet = .welcomeBack(meta.pendingOffline(now: now))
        } else if !offlineWaiting {
            meta.markActive(now: now)
        }
        notifications.clearDelivered()
        audio.resume()
        battle.resume()
    }

    private func tick() {
        now = Date()
        let trusted = meta.trusted(now)
        if meta.save.researchJobs.contains(where: { $0.endsAt <= trusted }) {
            let finished = meta.completeFinishedResearch(now: now)
            announceResearch(finished)
            persist()
        }
        if meta.save.missions.day != meta.dayKey(now) {
            meta.refreshDaily(now: now)
        }
        if now.timeIntervalSince(lastSave) > 30 {
            if !offlineWaiting { meta.markActive(now: now) }
            persist()
        }
    }

    private func persist() {
        guard demo == nil else { return }
        if battle.isRunning, let sim = battle.sim, sim.state != .finished {
            meta.save.abandonedRun = sim.result
        } else {
            meta.save.abandonedRun = nil
        }
        meta.save.updatedAt = Date()
        persistence.save(meta.save)
        lastSave = Date()
    }

    private func wire() {
        battle.onEvents = { [weak self] events in self?.handle(events) }
        battle.onStateChange = { [weak self] state in self?.battleStateChanged(state) }
        battle.onHUD = { [weak self] hud in self?.hudChanged(hud) }
        store.onConsumable = { [weak self] productID, transactionID in
            guard let self else { return }
            if self.meta.applyConsumable(productID: productID, transactionID: transactionID) {
                let gems = self.balance.productDef(productID)?.gems ?? 0
                self.showToast(String(localized: "+\(gems) gems"), systemImage: "diamond.fill")
                self.persist()
            }
        }
        store.onEntitlements = { [weak self] owned in
            // The demo save owns its offers; a simulator has no purchases to check.
            guard let self, self.demo?.ownsOffers != true else { return }
            let hadStarter = self.meta.save.starterPackGranted
            let hadCharter = self.meta.save.ownsCharter
            self.meta.applyEntitlements(owned)
            if !hadStarter && self.meta.save.starterPackGranted {
                self.showToast(String(localized: "Starter Pack unlocked"), systemImage: "gift.fill")
            }
            if !hadCharter && self.meta.save.ownsCharter {
                self.showToast(String(localized: "Commander's Charter active"), systemImage: "seal.fill")
            }
            self.battle.speed = self.meta.gameSpeed
            self.persist()
        }
        persistence.onCloudChange = { [weak self] remote in
            guard let self else { return }
            if SaveCoding.resolve(local: self.meta.save, remote: remote) == remote, remote != self.meta.save {
                self.meta.save = remote
                self.applySettings()
            }
        }
    }

    private func fetchRemoteBalance() async {
        guard let data = await RemoteBalance.fetch() else { return }
        persistence.storeRemoteBalance(data)
        let chosen = BalanceLoader.choose(bundled: BalanceLoader.bundled(), remoteData: data)
        if chosen.version > meta.balance.version {
            pendingBalance = chosen
        }
    }

    // MARK: - Runs

    func startRun() {
        if let pendingBalance {
            meta.updateBalance(pendingBalance)
            self.pendingBalance = nil
        }
        summary = nil
        barrageAiming = false
        newRecordThisRun = false
        runStartBest = meta.bestWave
        var setup = meta.runSetup(seed: demo?.seed ?? UInt64.random(in: 1...UInt64.max))
        var prewarm = 0.0
        if let demo {
            setup.startWave = demo.startWave
            prewarm = demo.prewarmSeconds
        }
        battle.start(
            balance: meta.balance,
            setup: setup,
            speed: meta.gameSpeed,
            autoCast: settings.autoCast,
            prewarmSeconds: prewarm
        )
        updateIdleTimer()
    }

    func retreat() {
        battle.retreat()
    }

    /// Pays coins to start the next wave now.
    func callNextWave() {
        guard battle.callNextWave() else { return }
        haptics.upgrade()
    }

    /// The next-wave button stays hidden until the first-run tutorial is done.
    var showsNextWave: Bool { meta.save.tutorial > .buyUpgrade }

    var canRevive: Bool {
        guard let sim = battle.sim else { return false }
        return sim.state == .defeated && sim.revivesUsed == 0
    }

    func revive() {
        guard canRevive else { return }
        confirmGems(balance.gemPrices.revive, for: String(localized: "Revive")) { [weak self] in
            self?.performRevive()
        }
    }

    private func performRevive() {
        guard canRevive else { return }
        guard meta.buyRevive() else {
            showToast(String(localized: "Not enough gems"), systemImage: "diamond")
            return
        }
        _ = battle.revive()
        updateIdleTimer()
        persist()
    }

    func acceptDefeat() {
        battle.endRun()
    }

    private func battleStateChanged(_ state: RunState) {
        defer { updateIdleTimer() }
        switch state {
        case .defeated:
            audio.play(.defeat)
            haptics.warning()
            barrageAiming = false
        case .finished:
            guard let sim = battle.sim else { return }
            battle.stop()
            presentRunEnd(result: sim.result, recovered: false)
        case .running:
            break
        }
    }

    private func presentRunEnd(result: RunResult, recovered: Bool) {
        let rewards = meta.finishRun(result, now: Date())
        if meta.save.tutorial < .openWorkshop {
            meta.save.tutorial = .openWorkshop
        }
        gameCenter.submit(bestWave: meta.bestWave)
        summary = RunSummary(
            result: result,
            rewards: rewards,
            bestWave: meta.bestWave,
            suggestion: suggestedWorkshopUpgrade(),
            recovered: recovered
        )
        persist()
    }

    /// Called from the run summary.
    func continueAfterSummary(openWorkshop: Bool) {
        summary = nil
        if openWorkshop {
            tab = .workshop
        } else {
            tab = .battle
            startRun()
        }
        if meta.shouldOfferStarterPack, store.product(StoreService.starterPackID) != nil {
            meta.save.starterPackOffered = true
            sheet = .starterPack
        }
    }

    func suggestedWorkshopUpgrade() -> WorkshopKind? {
        let priority: [WorkshopKind] = [
            .troopDamage, .troopHP, .bastionHP, .attackSpeed, .fieldCap, .scrapPerRun,
            .critChance, .turretDamage, .bastionRegen, .coinsPerKill, .startingCoins,
        ]
        let affordable = priority.filter { meta.canBuyWorkshop($0, amount: .one) }
        return affordable.min { meta.workshopPurchase($0, amount: .one).cost < meta.workshopPurchase($1, amount: .one).cost }
    }

    // MARK: - Battle actions

    func buyInRun(_ kind: InRunUpgradeKind) {
        if battle.buy(kind), meta.save.tutorial <= .buyUpgrade {
            meta.save.tutorial = .finishFirstRun
        }
    }

    func tapAbility(_ kind: AbilityKind) {
        if kind == .barrage {
            if barrageAiming {
                barrageAiming = false
                battle.cast(.barrage)
            } else if battle.sim?.canCast(.barrage) == true {
                barrageAiming = true
            }
            battle.scene?.aiming = barrageAiming
        } else {
            battle.cast(kind)
        }
    }

    func dropBarrage(at position: Double) {
        guard barrageAiming else { return }
        barrageAiming = false
        battle.scene?.aiming = false
        battle.cast(.barrage, at: position)
    }

    func cycleSpeed() {
        let maxSpeed = meta.maxGameSpeed
        guard maxSpeed > 1 else {
            showToast(String(localized: "Research Game speed 2× in the Arcanum"), systemImage: "forward.fill")
            return
        }
        let next = meta.gameSpeed >= maxSpeed ? 1 : meta.gameSpeed + 1
        meta.save.gameSpeed = next
        battle.speed = next
    }

    private func handle(_ events: [SimEvent]) {
        for event in events {
            switch event {
            case .waveStarted(let wave, let boss):
                if boss {
                    audio.play(.bossAlarm)
                    haptics.boss()
                } else if wave > 1 {
                    audio.play(.waveCleared)
                }
                if wave > runStartBest, runStartBest > 0, !newRecordThisRun {
                    newRecordThisRun = true
                    haptics.record()
                    showToast(String(localized: "New record: wave \(wave)"), systemImage: "trophy.fill")
                }
            case .spawned(_, let type):
                if case .troop = type { audio.play(.spawn) }
            case .damaged:
                audio.play(.hit)
            case .upgradeBought:
                audio.play(.upgrade)
                haptics.upgrade()
            case .barrageHit:
                audio.play(.barrage)
            default:
                break
            }
        }
    }

    private func hudChanged(_ hud: HUDSnapshot) {
        if meta.save.tutorial == .firstRun, hud.coins >= 10 {
            meta.save.tutorial = .buyUpgrade
        }
        updateIdleTimer()
    }

    /// Keeps the screen on while a battle is running (a setting, on by
    /// default), and lets it dim again once the run stops or is defeated.
    func updateIdleTimer() {
        let keepAwake = settings.keepScreenOn && battle.isRunning && battle.hud.state == .running
        if UIApplication.shared.isIdleTimerDisabled != keepAwake {
            UIApplication.shared.isIdleTimerDisabled = keepAwake
        }
    }

    // MARK: - Workshop

    func buyWorkshop(_ kind: WorkshopKind, amount: BuyAmount) {
        let levels = meta.buyWorkshop(kind, amount: amount)
        workshopBought(levels)
    }

    /// The gem price shown on a workshop row. With "Max" and too few gems
    /// for even one level, the price of one level.
    func workshopGemOffer(_ kind: WorkshopKind, amount: BuyAmount) -> (levels: Int, gems: Int, amount: BuyAmount) {
        let purchase = meta.workshopGemPurchase(kind, amount: amount)
        if purchase.levels == 0 {
            let one = meta.workshopGemPurchase(kind, amount: .one)
            return (one.levels, one.gems, .one)
        }
        return (purchase.levels, purchase.gems, amount)
    }

    func buyWorkshopWithGems(_ kind: WorkshopKind, amount: BuyAmount) {
        let offer = workshopGemOffer(kind, amount: amount)
        guard offer.levels > 0 else { return }
        let name = String(localized: kind.name)
        let title = offer.levels == 1
            ? String(localized: "\(name), +1 level")
            : String(localized: "\(name), +\(offer.levels) levels")
        confirmGems(offer.gems, for: title) { [weak self] in
            guard let self else { return }
            self.workshopBought(self.meta.buyWorkshopWithGems(kind, amount: offer.amount))
        }
    }

    // MARK: - Ascension

    /// Best wave since the last Ascension, counting the battle in progress.
    var ascensionWave: Int {
        max(meta.bestWaveAnywhere, battle.isRunning ? battle.hud.wave : 0)
    }

    /// Aether that ascending now would give.
    var aetherIfAscendingNow: Int {
        guard let config = balance.ascension else { return 0 }
        return Formulas.aether(forWave: ascensionWave, config: config)
    }

    /// Starts over for Aether. The battle in progress counts as a retreat first.
    func ascend() {
        guard aetherIfAscendingNow > 0 else { return }
        if battle.isRunning, let sim = battle.sim {
            battle.stop()
            var result = sim.result
            result.retreated = true
            _ = meta.finishRun(result, now: Date())
            gameCenter.submit(bestWave: meta.bestWave)
        }
        summary = nil
        let gained = meta.ascend(now: Date())
        guard gained > 0 else { return }
        haptics.record()
        audio.play(.waveCleared)
        persist()
        tab = .battle
        startRun()
        showToast(String(localized: "Ascended: +\(gained) Aether"), systemImage: "sparkles")
    }

    func buyAether(_ kind: AetherKind) {
        guard meta.buyAether(kind) else { return }
        haptics.upgrade()
        audio.play(.upgrade)
        battle.updateWorkshop(meta.workshopBonuses)
        persist()
    }

    private func workshopBought(_ levels: Int) {
        guard levels > 0 else { return }
        haptics.upgrade()
        audio.play(.upgrade)
        battle.updateWorkshop(meta.workshopBonuses)
        if meta.save.tutorial == .openWorkshop {
            meta.save.tutorial = .openLab
        }
        persist()
    }

    // MARK: - Research

    func startResearch(_ kind: ResearchKind) {
        if meta.freeResearchSlots == 0 {
            if !meta.save.ownsCharter, !meta.save.charterOffered, store.product(StoreService.charterID) != nil {
                meta.save.charterOffered = true
                sheet = .charter
            } else {
                showToast(String(localized: "All research slots are busy"), systemImage: "hourglass")
            }
            return
        }
        guard meta.startResearch(kind, now: Date()) else { return }
        haptics.upgrade()
        audio.play(.upgrade)
        notifications.reschedule(meta: meta, now: Date())
        if meta.save.tutorial < .done {
            meta.save.tutorial = .done
            askForNotifications()
            // First session: research is running, so send the player into run 2.
            if !battle.isRunning, summary == nil {
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 1_200_000_000)
                    guard let self else { return }
                    self.tab = .battle
                    if !self.battle.isRunning { self.startRun() }
                }
            }
        }
        persist()
    }

    private func askForNotifications() {
        guard !meta.save.askedForNotifications, demo == nil else { return }
        meta.save.askedForNotifications = true
        Task {
            _ = await notifications.requestAuthorization()
            notifications.reschedule(meta: meta, now: Date())
        }
    }

    func speedUp(_ kind: ResearchKind) {
        let cost = meta.speedUpCost(kind, now: Date()) ?? 0
        let name = String(localized: kind.name)
        confirmGems(cost, for: String(localized: "Finish \(name) now")) { [weak self] in
            self?.performSpeedUp(kind)
        }
    }

    private func performSpeedUp(_ kind: ResearchKind) {
        guard meta.speedUp(kind, now: Date()) else {
            showToast(String(localized: "Not enough gems"), systemImage: "diamond")
            return
        }
        announceResearch([kind])
        notifications.reschedule(meta: meta, now: Date())
        persist()
    }

    func buyResearchSlot() {
        guard let price = meta.nextSlotPrice else { return }
        confirmGems(price, for: String(localized: "Research slot")) { [weak self] in
            self?.performBuyResearchSlot()
        }
    }

    private func performBuyResearchSlot() {
        guard meta.buyResearchSlot() else {
            showToast(String(localized: "Not enough gems"), systemImage: "diamond")
            return
        }
        showToast(String(localized: "New research slot"), systemImage: "plus.square.fill")
        persist()
    }

    private func announceResearch(_ kinds: [ResearchKind]) {
        guard let first = kinds.first else { return }
        let name = String(localized: first.name)
        showToast(String(localized: "Research finished: \(name)"), systemImage: "flask.fill")
        battle.updateWorkshop(meta.workshopBonuses)
        battle.speed = meta.gameSpeed
    }

    // MARK: - Daily

    func claimMission(_ index: Int) {
        let gems = meta.claimMission(at: index)
        guard gems > 0 else { return }
        haptics.upgrade()
        showToast(String(localized: "+\(gems) gems"), systemImage: "diamond.fill")
        persist()
    }

    func claimMissionBonus() {
        let gems = meta.claimMissionBonus()
        guard gems > 0 else { return }
        haptics.record()
        showToast(String(localized: "+\(gems) gems"), systemImage: "diamond.fill")
        persist()
    }

    func claimLoginReward() {
        guard meta.claimLoginReward(now: Date()) != nil else { return }
        haptics.record()
        persist()
    }

    var missionBadge: Int {
        meta.unclaimedMissionCount + (meta.loginRewardAvailable(now: now) ? 1 : 0)
    }

    func collectOffline(doubled: Bool) {
        guard doubled else {
            performCollectOffline(doubled: false)
            return
        }
        confirmGems(balance.gemPrices.doubleOffline, for: String(localized: "Double Essence from offline patrol"), inSheet: true) { [weak self] in
            self?.performCollectOffline(doubled: true)
        }
    }

    private func performCollectOffline(doubled: Bool) {
        let amount = meta.collectOffline(now: Date(), doubled: doubled)
        sheet = nil
        if amount > 0 {
            showToast(String(localized: "+\(BigNumber.format(amount)) Essence"), systemImage: "drop.fill")
        }
        persist()
    }

    // MARK: - Store

    func buy(_ productID: String) async {
        storeMessage = nil
        switch await store.purchase(productID) {
        case .success:
            if sheet?.id == "starterPack" || sheet?.id == "charter" { sheet = nil }
        case .pending:
            storeMessage = String(localized: "Your purchase is waiting for approval.")
        case .cancelled:
            break
        case .failed:
            storeMessage = String(localized: "The purchase didn't go through. Please try again.")
        }
    }

    func restorePurchases() async {
        let ok = await store.restore()
        showToast(
            ok ? String(localized: "Purchases restored") : String(localized: "Couldn't reach the App Store"),
            systemImage: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
        )
    }

    func buyOverclock() {
        guard !meta.save.overclockNextRun else { return }
        confirmGems(balance.gemPrices.overclock, for: String(localized: "Overclock")) { [weak self] in
            self?.performBuyOverclock()
        }
    }

    private func performBuyOverclock() {
        if meta.buyOverclock() {
            showToast(String(localized: "Overclock ready: 2× Essence next run"), systemImage: "bolt.circle.fill")
            persist()
        } else if !meta.save.overclockNextRun {
            showToast(String(localized: "Not enough gems"), systemImage: "diamond")
        }
    }

    func buySkin(_ id: String) {
        guard let skin = balance.skinDef(id) else { return }
        confirmGems(skin.price, for: SkinNames.name(id)) { [weak self] in
            self?.performBuySkin(id)
        }
    }

    private func performBuySkin(_ id: String) {
        if meta.buySkin(id) {
            equipSkin(id)
        } else {
            showToast(String(localized: "Not enough gems"), systemImage: "diamond")
        }
    }

    func equipSkin(_ id: String) {
        meta.equipSkin(id)
        battle.scene?.skin = meta.equippedSkin
        persist()
    }

    // MARK: - Gem purchases

    /// Every gem purchase goes through one confirmation. The real-money value
    /// sits behind an info button there. Without enough gems, the Store opens.
    func confirmGems(_ gems: Int, for title: String, inSheet: Bool = false, perform: @escaping () -> Void) {
        guard gems > 0 else {
            perform()
            return
        }
        guard meta.save.gems >= gems else {
            showToast(String(localized: "Not enough gems"), systemImage: "diamond")
            if !inSheet { tab = .store }
            return
        }
        gemConfirmation = GemConfirmation(title: title, gems: gems, inSheet: inSheet, perform: perform)
    }

    func confirmPendingGems() {
        let request = gemConfirmation
        gemConfirmation = nil
        request?.perform()
    }

    func cancelPendingGems() {
        gemConfirmation = nil
    }

    /// What `gems` cost in real money at the price of the smallest gem pack,
    /// formatted in the player's App Store currency. Nil until prices load.
    func moneyValue(ofGems gems: Int) -> String? {
        let packs = StoreService.gemPackIDs.compactMap { id -> (product: Product, gems: Int)? in
            guard let product = store.product(id), let packGems = balance.productDef(id)?.gems, packGems > 0 else { return nil }
            return (product, packGems)
        }
        guard let smallest = packs.min(by: { $0.gems < $1.gems }) else { return nil }
        let value = smallest.product.price * Decimal(gems) / Decimal(smallest.gems)
        return value.formatted(smallest.product.priceFormatStyle)
    }

    // MARK: - Settings

    func updateSettings(_ change: (inout HoldlineCore.Settings) -> Void) {
        change(&meta.save.settings)
        applySettings()
        persist()
        notifications.reschedule(meta: meta, now: Date())
    }

    private func applySettings() {
        let settings = meta.save.settings
        audio.soundEnabled = settings.sound
        audio.musicEnabled = settings.music && demo == nil
        haptics.enabled = settings.haptics
        battle.setAutoCast(settings.autoCast)
        battle.scene?.showDamageNumbers = settings.damageNumbers
        battle.scene?.reduceMotion = settings.reduceMotion
        battle.scene?.skin = meta.equippedSkin
        updateIdleTimer()
    }

    func configure(scene: BattleScene) {
        battle.scene = scene
        scene.onTapLane = { [weak self] position in self?.dropBarrage(at: position) }
        applySettings()
        if let sim = battle.sim { scene.reset(for: sim) }
    }

    var isCloudAvailable: Bool { persistence.isCloudAvailable }

    // MARK: - Toasts

    func showToast(_ text: String, systemImage: String) {
        toast = Toast(text: text, systemImage: systemImage)
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }
}
