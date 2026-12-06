import Foundation

public enum BuyAmount: String, CaseIterable, Sendable {
    case one, ten, max
}

public enum ResearchStatus: Equatable, Sendable {
    case locked
    case available
    case running(ResearchJob)
    case done
    case maxed
}

public struct RunRewards: Equatable, Sendable {
    public var wave: Int
    public var scrap: Double
    public var bossGems: Int
    public var milestoneGems: Int
    public var previousBest: Int
    public var overclocked: Bool

    public var gems: Int { bossGems + milestoneGems }
    public var isNewRecord: Bool { wave > previousBest }
}

public struct OfflineEarnings: Equatable, Sendable {
    public var scrap: Double
    public var seconds: Double
    public var capSeconds: Double

    public var isFull: Bool { seconds >= capSeconds - 1 }
}

/// Permanent progression: currencies, workshop, research lab, offline patrol,
/// daily missions, the login calendar and purchases. Operates on `SaveData`.
public struct MetaGame: Sendable {
    public var save: SaveData
    public private(set) var balance: Balance
    public var calendar: Calendar

    public init(save: SaveData, balance: Balance, calendar: Calendar = .current) {
        self.save = save
        self.balance = balance
        self.calendar = calendar
    }

    public mutating func updateBalance(_ balance: Balance) {
        self.balance = balance
    }

    // MARK: - Clock

    /// Time the game trusts: never earlier than the latest time it has seen.
    /// If the device clock moves back, timers and offline earnings pause until
    /// real time catches up again. Nothing is reset.
    public func trusted(_ wall: Date) -> Date {
        max(wall, save.clockHighWater)
    }

    @discardableResult
    public mutating func observe(_ wall: Date) -> Date {
        if wall > save.clockHighWater { save.clockHighWater = wall }
        return save.clockHighWater
    }

    /// True when the device clock is more than 10 minutes behind the latest time seen.
    public func clockMovedBack(_ wall: Date) -> Bool {
        save.clockHighWater.timeIntervalSince(wall) > 600
    }

    public func dayKey(_ wall: Date) -> DayKey {
        DayKey(trusted(wall), calendar: calendar)
    }

    // MARK: - Currencies

    public mutating func addScrap(_ amount: Double) {
        guard amount > 0 else { return }
        save.scrap += amount
        save.lifetimeScrap += amount
    }

    public mutating func addGems(_ amount: Int) {
        guard amount > 0 else { return }
        save.gems += amount
        save.lifetimeGems += amount
    }

    @discardableResult
    public mutating func spendGems(_ amount: Int) -> Bool {
        guard amount >= 0, save.gems >= amount else { return false }
        save.gems -= amount
        return true
    }

    @discardableResult
    public mutating func spendScrap(_ amount: Double) -> Bool {
        guard amount >= 0, save.scrap + 0.0001 >= amount else { return false }
        save.scrap = max(0, save.scrap - amount)
        return true
    }

    // MARK: - Workshop

    public func workshopLevel(_ kind: WorkshopKind) -> Int { save.workshop[kind] ?? 0 }

    public var workshopCapBonus: Int {
        (save.researchLevels[.workshopCaps] ?? 0) * balance.economy.workshopCapBonusPerLevel
    }

    public func workshopMaxLevel(_ kind: WorkshopKind) -> Int {
        let def = balance.workshopDef(kind)
        return def.maxLevel + (def.capBonusApplies ? workshopCapBonus : 0)
    }

    public func isWorkshopMaxed(_ kind: WorkshopKind) -> Bool {
        workshopLevel(kind) >= workshopMaxLevel(kind)
    }

    public var anyWorkshopAtCap: Bool {
        WorkshopKind.allCases.contains { kind in
            balance.workshopDef(kind).capBonusApplies && isWorkshopMaxed(kind)
        }
    }

    /// Levels and total Scrap for a purchase. `.max` buys as many as the player can afford.
    public func workshopPurchase(_ kind: WorkshopKind, amount: BuyAmount) -> (levels: Int, cost: Double) {
        let def = balance.workshopDef(kind)
        var level = workshopLevel(kind)
        let maxLevel = workshopMaxLevel(kind)
        let limit: Int
        switch amount {
        case .one: limit = 1
        case .ten: limit = 10
        case .max: limit = Int.max
        }
        var levels = 0
        var cost = 0.0
        while levels < limit, level < maxLevel {
            let next = Formulas.workshopCost(def, level: level)
            if amount == .max, cost + next > save.scrap { break }
            cost += next
            level += 1
            levels += 1
        }
        return (levels, cost)
    }

    public func canBuyWorkshop(_ kind: WorkshopKind, amount: BuyAmount) -> Bool {
        let purchase = workshopPurchase(kind, amount: amount)
        return purchase.levels > 0 && purchase.cost <= save.scrap + 0.0001
    }

    @discardableResult
    public mutating func buyWorkshop(_ kind: WorkshopKind, amount: BuyAmount) -> Int {
        let purchase = workshopPurchase(kind, amount: amount)
        guard purchase.levels > 0, spendScrap(purchase.cost) else { return 0 }
        save.workshop[kind, default: 0] += purchase.levels
        record(.spendScrap, purchase.cost)
        record(.buyWorkshopLevels, Double(purchase.levels))
        return purchase.levels
    }

    // MARK: - Workshop with gems

    /// Scrap one run pays at the player's best wave: the yardstick for gem
    /// prices, so they stay fair as Scrap amounts grow.
    public var scrapPerTypicalRun: Double {
        let wave = max(bestWave, balance.gemPrices.workshopReferenceWave ?? 10)
        let scrap = Formulas.scrapForRun(
            wave: wave,
            battlefield: save.currentBattlefield,
            scrapBonus: workshopBonuses.scrapPerRun,
            balance: balance
        )
        return max(1, scrap)
    }

    /// Gems that stand in for `scrap` Scrap (at least 1).
    public func gemsForScrap(_ scrap: Double) -> Int {
        guard scrap > 0 else { return 0 }
        let gemsPerRun = balance.gemPrices.workshopGemsPerRun ?? 10
        return max(1, Int((scrap / scrapPerTypicalRun * gemsPerRun - 1e-9).rounded(.up)))
    }

    /// The most gems the level after `level` can cost: it climbs with the
    /// square of the level and reaches the cap (30,000 by default) at the
    /// item's last level. Levels past it (from research) stay at the cap.
    public func workshopLevelGemCeiling(_ kind: WorkshopKind, level: Int) -> Double {
        let cap = Double(balance.gemPrices.workshopLevelGemCap ?? 30_000)
        let last = Double(max(1, balance.workshopDef(kind).maxLevel))
        let share = min(1, Double(level + 1) / last)
        return max(1, cap * share * share)
    }

    /// Gems for the level after `level`: the Scrap price in gems, never above
    /// the level's ceiling. Not rounded; purchases round their total up.
    func workshopLevelGems(_ kind: WorkshopKind, level: Int) -> Double {
        let scrap = Formulas.workshopCost(balance.workshopDef(kind), level: level)
        let gemsPerRun = balance.gemPrices.workshopGemsPerRun ?? 10
        return min(workshopLevelGemCeiling(kind, level: level), scrap / scrapPerTypicalRun * gemsPerRun)
    }

    /// Levels and gem price for buying `kind` with gems instead of Scrap.
    /// `.max` buys as many levels as the player's gems cover.
    public func workshopGemPurchase(_ kind: WorkshopKind, amount: BuyAmount) -> (levels: Int, gems: Int) {
        var level = workshopLevel(kind)
        let maxLevel = workshopMaxLevel(kind)
        let limit: Int
        switch amount {
        case .one: limit = 1
        case .ten: limit = 10
        case .max: limit = Int.max
        }
        var levels = 0
        var exact = 0.0
        var gems = 0
        while levels < limit, level < maxLevel {
            let nextExact = exact + workshopLevelGems(kind, level: level)
            let nextGems = max(1, Int((nextExact - 1e-9).rounded(.up)))
            if amount == .max, nextGems > save.gems { break }
            exact = nextExact
            gems = nextGems
            level += 1
            levels += 1
        }
        return (levels, gems)
    }

    public func canBuyWorkshopWithGems(_ kind: WorkshopKind, amount: BuyAmount) -> Bool {
        let purchase = workshopGemPurchase(kind, amount: amount)
        return purchase.levels > 0 && purchase.gems <= save.gems
    }

    /// Buys workshop levels with gems only (no mix of currencies in one purchase).
    @discardableResult
    public mutating func buyWorkshopWithGems(_ kind: WorkshopKind, amount: BuyAmount) -> Int {
        let purchase = workshopGemPurchase(kind, amount: amount)
        guard purchase.levels > 0, spendGems(purchase.gems) else { return 0 }
        save.workshop[kind, default: 0] += purchase.levels
        record(.buyWorkshopLevels, Double(purchase.levels))
        return purchase.levels
    }

    public var workshopBonuses: WorkshopBonuses {
        func effect(_ kind: WorkshopKind) -> Double {
            Double(workshopLevel(kind)) * balance.workshopDef(kind).effectPerLevel
        }
        var bonuses = WorkshopBonuses()
        bonuses.troopDamage = effect(.troopDamage)
        bonuses.attackSpeed = effect(.attackSpeed)
        bonuses.archerRange = effect(.archerRange)
        bonuses.critChance = effect(.critChance)
        bonuses.turretDamage = effect(.turretDamage)
        bonuses.troopHP = effect(.troopHP)
        bonuses.bastionHP = effect(.bastionHP)
        bonuses.bastionRegen = effect(.bastionRegen)
        bonuses.shieldBlock = effect(.shieldBlock)
        bonuses.fieldCap = Int(effect(.fieldCap))
        bonuses.coinsPerKill = effect(.coinsPerKill)
        bonuses.scrapPerRun = effect(.scrapPerRun)
        bonuses.startingCoins = effect(.startingCoins)
        bonuses.offlineRate = effect(.offlineRate)
        bonuses.bossBounty = effect(.bossBounty)
        bonuses.armyPower = aetherEffect(.army)
        bonuses.citadelPower = aetherEffect(.citadel)
        return bonuses
    }

    // MARK: - Research

    public var researchSlotCount: Int {
        1 + ((save.boughtSecondSlot || save.ownsCharter) ? 1 : 0) + (save.boughtThirdSlot ? 1 : 0)
    }

    public var freeResearchSlots: Int { max(0, researchSlotCount - save.researchJobs.count) }

    /// Gem price of the next research slot, or nil when no more can be bought.
    public var nextSlotPrice: Int? {
        if !save.boughtSecondSlot && !save.ownsCharter { return balance.gemPrices.secondSlot }
        if !save.boughtThirdSlot { return balance.gemPrices.thirdSlot }
        return nil
    }

    @discardableResult
    public mutating func buyResearchSlot() -> Bool {
        guard let price = nextSlotPrice, spendGems(price) else { return false }
        if !save.boughtSecondSlot && !save.ownsCharter {
            save.boughtSecondSlot = true
        } else {
            save.boughtThirdSlot = true
        }
        return true
    }

    /// Completed levels of a repeatable project.
    public func researchLevel(_ kind: ResearchKind) -> Int { save.researchLevels[kind] ?? 0 }

    public func researchCost(_ kind: ResearchKind) -> Double {
        Formulas.researchCost(balance.researchDef(kind), level: researchLevel(kind))
    }

    public func researchDuration(_ kind: ResearchKind) -> Double {
        Formulas.researchTime(balance.researchDef(kind), level: researchLevel(kind)) / (1 + aetherEffect(.research))
    }

    public var bestWaveAnywhere: Int { save.bestWave.values.max() ?? 0 }

    public var bestWave: Int { save.bestWave[save.currentBattlefield] ?? 0 }

    public func isMet(_ requirement: Requirement) -> Bool {
        switch requirement.type {
        case .none: return true
        case .runs: return save.runsPlayed >= (requirement.value ?? 0)
        case .research: return requirement.research.map { save.researchDone.contains($0) } ?? true
        case .bestWave: return bestWaveAnywhere >= (requirement.value ?? 0)
        case .workshopAtCap: return anyWorkshopAtCap
        }
    }

    public func researchStatus(_ kind: ResearchKind) -> ResearchStatus {
        let def = balance.researchDef(kind)
        if let job = save.researchJobs.first(where: { $0.kind == kind }) { return .running(job) }
        if def.isRepeatable {
            if let max = def.maxLevel, researchLevel(kind) >= max { return .maxed }
        } else if save.researchDone.contains(kind) {
            return .done
        }
        return isMet(def.requirement) ? .available : .locked
    }

    public func canStartResearch(_ kind: ResearchKind) -> Bool {
        researchStatus(kind) == .available && freeResearchSlots > 0 && save.scrap + 0.0001 >= researchCost(kind)
    }

    @discardableResult
    public mutating func startResearch(_ kind: ResearchKind, now: Date) -> Bool {
        guard canStartResearch(kind) else { return false }
        let cost = researchCost(kind)
        guard spendScrap(cost) else { return false }
        let start = trusted(now)
        let job = ResearchJob(
            kind: kind,
            level: researchLevel(kind),
            startedAt: start,
            endsAt: start.addingTimeInterval(researchDuration(kind))
        )
        save.researchJobs.append(job)
        record(.startResearch, 1)
        return true
    }

    /// Finishes every job whose end time has passed. Returns what finished.
    @discardableResult
    public mutating func completeFinishedResearch(now: Date) -> [ResearchKind] {
        let current = trusted(now)
        var finished: [ResearchKind] = []
        save.researchJobs.removeAll { job in
            guard job.endsAt <= current else { return false }
            finished.append(job.kind)
            return true
        }
        for kind in finished {
            if balance.researchDef(kind).isRepeatable {
                save.researchLevels[kind, default: 0] += 1
            } else {
                save.researchDone.insert(kind)
            }
        }
        return finished
    }

    public func secondsLeft(_ job: ResearchJob, now: Date) -> Double {
        max(0, job.endsAt.timeIntervalSince(trusted(now)))
    }

    public func speedUpCost(_ kind: ResearchKind, now: Date) -> Int? {
        guard let job = save.researchJobs.first(where: { $0.kind == kind }) else { return nil }
        return Formulas.speedUpGems(secondsLeft: secondsLeft(job, now: now), balance: balance)
    }

    @discardableResult
    public mutating func speedUp(_ kind: ResearchKind, now: Date) -> Bool {
        guard let cost = speedUpCost(kind, now: now), spendGems(cost),
              let index = save.researchJobs.firstIndex(where: { $0.kind == kind }) else { return false }
        save.researchJobs[index].endsAt = trusted(now)
        completeFinishedResearch(now: now)
        return true
    }

    // MARK: - Unlocks

    public var unlockedTroops: Set<TroopKind> {
        var troops: Set<TroopKind> = [.pikeman]
        if save.researchDone.contains(.unlockArchers) { troops.insert(.archer) }
        if save.researchDone.contains(.unlockShields) { troops.insert(.shield) }
        if balance.troopDef(.lancer).enabled, bestWaveAnywhere >= 25 { troops.insert(.lancer) }
        if balance.troopDef(.sapper).enabled, (save.bestWave[1] ?? 0) >= (balance.battlefieldDef(2)?.unlockWave ?? 50) {
            troops.insert(.sapper)
        }
        return troops
    }

    public var unlockedAbilities: Set<AbilityKind> {
        var abilities: Set<AbilityKind> = []
        if save.researchDone.contains(.rally) { abilities.insert(.rally) }
        if save.researchDone.contains(.barrage) { abilities.insert(.barrage) }
        if balance.abilityDef(.holdFast).enabled, save.researchDone.contains(.barrage) { abilities.insert(.holdFast) }
        return abilities
    }

    public var hasAutoCast: Bool { save.researchDone.contains(.autoCast) }

    public var maxGameSpeed: Int {
        if save.ownsCharter { return 3 }
        return save.researchDone.contains(.gameSpeed2x) ? 2 : 1
    }

    public var gameSpeed: Int { min(max(1, save.gameSpeed), maxGameSpeed) }

    // MARK: - Runs

    public func runSetup(seed: UInt64) -> RunSetup {
        RunSetup(
            seed: seed,
            battlefield: save.currentBattlefield,
            troops: unlockedTroops,
            abilities: unlockedAbilities,
            autoCast: hasAutoCast,
            workshop: workshopBonuses,
            startWave: 1
        )
    }

    public func scrapPreview(wave: Int) -> Double {
        let base = Formulas.scrapForRun(
            wave: wave,
            battlefield: save.currentBattlefield,
            scrapBonus: workshopBonuses.scrapPerRun,
            balance: balance
        ) * essenceMultiplier
        return (save.overclockNextRun ? base * 2 : base).rounded(.down)
    }

    /// Essence from runs, multiplied by the Aether Essence upgrade.
    public var essenceMultiplier: Double { 1 + aetherEffect(.essence) }

    /// Pays out a finished run and updates records, milestones and missions.
    @discardableResult
    public mutating func finishRun(_ result: RunResult, now: Date) -> RunRewards {
        let field = result.battlefield
        var scrap = Formulas.scrapForRun(
            wave: result.wave,
            battlefield: field,
            scrapBonus: workshopBonuses.scrapPerRun,
            balance: balance
        )
        scrap = (scrap * essenceMultiplier).rounded(.down)
        let overclocked = save.overclockNextRun
        if overclocked { scrap *= 2 }
        save.overclockNextRun = false
        addScrap(scrap)

        let day = dayKey(now)
        if save.bossGemsDay != day {
            save.bossGemsDay = day
            save.bossGemsToday = 0
        }
        let bossRoom = max(0, balance.economy.bossGemsDailyCap - save.bossGemsToday)
        let bossGems = min(result.stats.bossKills * balance.economy.gemsPerBossKill, bossRoom)
        save.bossGemsToday += bossGems

        let every = max(1, balance.economy.milestoneEvery)
        var claimed = save.milestonesClaimed[field] ?? 0
        var milestoneGems = 0
        var next = claimed + every
        while next <= result.wave {
            milestoneGems += balance.economy.milestoneGemsPerBattlefield * field
            claimed = next
            next += every
        }
        save.milestonesClaimed[field] = claimed
        addGems(bossGems + milestoneGems)

        let previousBest = save.bestWave[field] ?? 0
        if result.wave > previousBest { save.bestWave[field] = result.wave }
        save.allTimeBestWave = max(save.allTimeBestWave, result.wave)
        save.runsPlayed += 1
        save.totalKills += result.stats.kills
        save.recentRuns.append(RunRecord(
            wave: result.wave,
            battlefield: field,
            scrap: scrap,
            realSeconds: result.realSeconds,
            endedAt: trusted(now)
        ))
        if save.recentRuns.count > balance.offline.recentRuns {
            save.recentRuns.removeFirst(save.recentRuns.count - balance.offline.recentRuns)
        }

        record(.playRuns, 1)
        record(.defeatEnemies, Double(result.stats.kills))
        record(.defeatBosses, Double(result.stats.bossKills))
        record(.buyInRunUpgrades, Double(result.stats.upgradesBought))
        record(.earnCoins, result.stats.coinsEarned)
        record(.spawnTroops, Double(result.stats.troopsSpawned))
        record(.reachWave, Double(result.wave))
        record(.useRally, Double(result.stats.rallyUses))
        record(.useBarrage, Double(result.stats.barrageUses))
        record(.useAbilities, Double(result.stats.abilityUses))
        record(.battleMinutes, result.realSeconds / 60)
        record(.earnScrap, scrap)

        return RunRewards(
            wave: result.wave,
            scrap: scrap,
            bossGems: bossGems,
            milestoneGems: milestoneGems,
            previousBest: previousBest,
            overclocked: overclocked
        )
    }

    @discardableResult
    public mutating func buyOverclock() -> Bool {
        guard !save.overclockNextRun, spendGems(balance.gemPrices.overclock) else { return false }
        save.overclockNextRun = true
        return true
    }

    @discardableResult
    public mutating func buyRevive() -> Bool {
        spendGems(balance.gemPrices.revive)
    }

    // MARK: - Offline patrol

    public var offlineCapSeconds: Double {
        let config = balance.offline
        return (config.baseCapHours + config.capHoursPerLevel * Double(researchLevel(.offlinePatrol))) * 3600
    }

    /// Scrap per minute earned while away: 10% of the best recent run's Scrap per minute.
    public var offlineScrapPerMinute: Double {
        let best = save.recentRuns.map(\.scrapPerMinute).max() ?? 0
        var rate = best * balance.offline.rateFraction * (1 + workshopBonuses.offlineRate)
        if save.ownsCharter { rate *= balance.offline.charterMultiplier }
        return rate
    }

    public func pendingOffline(now: Date) -> OfflineEarnings {
        let cap = offlineCapSeconds
        let elapsed = trusted(now).timeIntervalSince(save.lastActiveAt)
        let seconds = min(max(0, elapsed), cap)
        let scrap = (seconds / 60 * offlineScrapPerMinute).rounded(.down)
        return OfflineEarnings(scrap: scrap, seconds: seconds, capSeconds: cap)
    }

    /// True when the welcome-back screen should show.
    public func hasOfflineToCollect(now: Date) -> Bool {
        let pending = pendingOffline(now: now)
        return pending.seconds >= balance.offline.minAwaySeconds && pending.scrap >= 1
    }

    /// Collects offline Scrap. Doubling costs gems and fails without enough.
    @discardableResult
    public mutating func collectOffline(now: Date, doubled: Bool) -> Double {
        let pending = pendingOffline(now: now)
        if doubled, !spendGems(balance.gemPrices.doubleOffline) { return 0 }
        let amount = doubled ? pending.scrap * 2 : pending.scrap
        addScrap(amount)
        save.lastActiveAt = trusted(now)
        if amount > 0 { record(.collectOffline, 1) }
        return amount
    }

    /// Call while the player is in the app, so time spent playing does not count as offline.
    public mutating func markActive(now: Date) {
        observe(now)
        save.lastActiveAt = trusted(now)
        save.updatedAt = now
    }

    // MARK: - Daily missions

    /// Draws new missions at local midnight. Returns true when a new set was drawn.
    @discardableResult
    public mutating func refreshDaily(now: Date) -> Bool {
        let today = dayKey(now)
        guard save.missions.day != today else { return false }
        save.missions = MissionState()
        save.missions.day = today
        save.missions.missions = drawMissions(for: today)
        return true
    }

    public func drawMissions(for day: DayKey) -> [Mission] {
        let config = balance.missions
        let available = config.pool.filter { template in
            template.requires.map { save.researchDone.contains($0) } ?? true
        }
        var rng = SeededRandom(seed: stableHash(day.description) ^ UInt64(max(0, save.createdAt.timeIntervalSince1970)))
        var chosen: [MissionTemplate] = []
        for slot in 0..<config.perDay {
            var candidates = available.filter { $0.tier == slot && !chosen.contains($0) }
            if candidates.isEmpty { candidates = available.filter { !chosen.contains($0) } }
            guard !candidates.isEmpty else { break }
            let pick = candidates[Int(rng.next() % UInt64(candidates.count))]
            chosen.append(pick)
        }
        let best = Double(bestWaveAnywhere)
        return chosen.enumerated().map { slot, template in
            var target = template.base + (template.perBestWave ?? 0) * best
            if let step = template.roundTo, step > 0 {
                target = max(step, (target / step).rounded() * step)
            }
            target = max(target.rounded(.up), 1)
            let reward = config.rewards.indices.contains(slot) ? config.rewards[slot] : config.rewards.last ?? 5
            return Mission(templateID: template.id, type: template.type, target: target, progress: 0, reward: reward, claimed: false)
        }
    }

    public mutating func record(_ type: MissionType, _ amount: Double) {
        guard amount > 0 else { return }
        for index in save.missions.missions.indices where save.missions.missions[index].type == type {
            if type == .reachWave {
                save.missions.missions[index].progress = max(save.missions.missions[index].progress, amount)
            } else {
                save.missions.missions[index].progress += amount
            }
        }
    }

    @discardableResult
    public mutating func claimMission(at index: Int) -> Int {
        guard save.missions.missions.indices.contains(index) else { return 0 }
        let mission = save.missions.missions[index]
        guard mission.isComplete, !mission.claimed else { return 0 }
        save.missions.missions[index].claimed = true
        addGems(mission.reward)
        return mission.reward
    }

    public var canClaimMissionBonus: Bool {
        !save.missions.bonusClaimed && !save.missions.missions.isEmpty
            && save.missions.missions.allSatisfy(\.claimed)
    }

    @discardableResult
    public mutating func claimMissionBonus() -> Int {
        guard canClaimMissionBonus else { return 0 }
        save.missions.bonusClaimed = true
        addGems(balance.missions.allDoneBonus)
        return balance.missions.allDoneBonus
    }

    public var unclaimedMissionCount: Int {
        save.missions.missions.filter { $0.isComplete && !$0.claimed }.count + (canClaimMissionBonus ? 1 : 0)
    }

    // MARK: - Login calendar

    /// Missing a day pauses the calendar; it never resets.
    public func loginRewardAvailable(now: Date) -> Bool {
        save.loginCalendar.lastClaimDay != dayKey(now)
    }

    public var nextLoginReward: CalendarReward {
        let rewards = balance.loginCalendar
        return rewards[save.loginCalendar.nextIndex % rewards.count]
    }

    @discardableResult
    public mutating func claimLoginReward(now: Date) -> CalendarReward? {
        guard loginRewardAvailable(now: now) else { return nil }
        let reward = nextLoginReward
        addScrap(reward.scrap)
        addGems(reward.gems)
        save.loginCalendar.lastClaimDay = dayKey(now)
        save.loginCalendar.nextIndex = (save.loginCalendar.nextIndex + 1) % balance.loginCalendar.count
        return reward
    }

    // MARK: - Store

    /// Credits a consumable exactly once per transaction ID.
    @discardableResult
    public mutating func applyConsumable(productID: String, transactionID: UInt64) -> Bool {
        guard !save.processedTransactions.contains(transactionID),
              let product = balance.productDef(productID), product.type == .consumable else { return false }
        save.processedTransactions.insert(transactionID)
        addGems(product.gems ?? 0)
        addScrap(product.scrap ?? 0)
        return true
    }

    /// Applies the non-consumables the player owns (from StoreKit entitlements).
    /// Starter Pack contents are granted once; the Charter is a permanent perk.
    public mutating func applyEntitlements(_ owned: Set<String>) {
        for id in owned {
            guard let product = balance.productDef(id), product.type == .nonConsumable else { continue }
            if product.charter == true {
                save.ownsCharter = true
            } else {
                save.ownsStarterPack = true
                if !save.starterPackGranted {
                    save.starterPackGranted = true
                    addGems(product.gems ?? 0)
                    addScrap(product.scrap ?? 0)
                }
                if let skin = product.skin { save.skinsOwned.insert(skin) }
            }
        }
        let charterIDs = balance.products.filter { $0.charter == true }.map(\.id)
        if !charterIDs.contains(where: owned.contains) { save.ownsCharter = false }
    }

    public var shouldOfferStarterPack: Bool {
        !save.ownsStarterPack && !save.starterPackOffered && save.runsPlayed >= balance.offers.starterPackAfterRuns
    }

    @discardableResult
    public mutating func buySkin(_ id: String) -> Bool {
        guard let skin = balance.skinDef(id), skin.exclusive == nil, !save.skinsOwned.contains(id),
              spendGems(skin.price) else { return false }
        save.skinsOwned.insert(id)
        return true
    }

    public mutating func equipSkin(_ id: String) {
        guard save.skinsOwned.contains(id) else { return }
        save.equippedSkin = id
    }

    public var equippedSkin: SkinDef {
        balance.skinDef(save.equippedSkin) ?? balance.skinDef(SkinDef.defaultID)!
    }

    // MARK: - Ascension

    /// The wave from which the player may ascend, nil while Ascension is off.
    public var ascensionUnlockWave: Int? { balance.ascension?.unlockWave }

    /// Aether that ascending now would give: it grows with the best wave
    /// since the last Ascension. Zero before the unlock wave.
    public var aetherForAscension: Int {
        guard let config = balance.ascension, bestWaveAnywhere >= config.unlockWave else { return 0 }
        return Formulas.aether(forWave: bestWaveAnywhere, config: config)
    }

    public var canAscend: Bool { aetherForAscension > 0 }

    public func aetherLevel(_ kind: AetherKind) -> Int { save.aetherUpgrades[kind] ?? 0 }

    /// The upgrade's total effect, e.g. 0.3 for +30%.
    public func aetherEffect(_ kind: AetherKind) -> Double {
        guard let def = balance.aetherDef(kind) else { return 0 }
        return Double(aetherLevel(kind)) * def.effectPerLevel
    }

    /// Aether for the next level, nil while Ascension is off.
    public func aetherCost(_ kind: AetherKind) -> Int? {
        guard let def = balance.aetherDef(kind) else { return nil }
        return Int((def.baseCost * pow(def.growth, Double(aetherLevel(kind)))).rounded(.up))
    }

    public func canBuyAether(_ kind: AetherKind) -> Bool {
        guard let cost = aetherCost(kind) else { return false }
        return save.aether >= cost
    }

    @discardableResult
    public mutating func buyAether(_ kind: AetherKind) -> Bool {
        guard let cost = aetherCost(kind), save.aether >= cost else { return false }
        save.aether -= cost
        save.aetherUpgrades[kind, default: 0] += 1
        return true
    }

    /// Starts over for Aether: waves, Forge levels, Essence and Arcanum
    /// research reset. Gems, purchases, skins, missions, milestones, Aether
    /// and its upgrades stay. Returns the Aether gained (0 if not allowed).
    @discardableResult
    public mutating func ascend(now: Date) -> Int {
        let gained = aetherForAscension
        guard gained > 0 else { return 0 }
        save.allTimeBestWave = max(save.allTimeBestWave, bestWaveAnywhere)
        save.aether += gained
        save.lifetimeAether += gained
        save.ascensions += 1
        save.scrap = 0
        save.workshop = [:]
        save.researchDone = []
        save.researchLevels = [:]
        save.researchJobs = []
        save.bestWave = [:]
        save.currentBattlefield = 1
        save.recentRuns = []
        save.abandonedRun = nil
        save.lastActiveAt = trusted(now)
        return gained
    }
}
