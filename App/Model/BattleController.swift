import Foundation
import QuartzCore
import HoldlineCore

/// What the battle HUD shows. Refreshed about ten times a second so SwiftUI
/// doesn't re-render on every simulation tick.
struct HUDSnapshot: Equatable {
    struct Upgrade: Equatable {
        var kind: InRunUpgradeKind
        var level: Int
        var cost: Double
        var affordable: Bool
        var maxed: Bool
    }

    struct Ability: Equatable {
        var kind: AbilityKind
        var cooldownFraction: Double
        var secondsLeft: Int
        var ready: Bool
        var active: Bool
    }

    var wave = 1
    var waveProgress = 0.0
    var bossWave = false
    var bastionHP = 1.0
    var bastionMaxHP = 1.0
    var coins = 0.0
    var troops = 0
    var fieldCap = 12
    var kills = 0
    var state: RunState = .running
    var revivesUsed = 0
    var upgrades: [Upgrade] = []
    var abilities: [Ability] = []
    var elapsed = 0.0
    var nextWaveCost = 0.0
    var canCallNextWave = false

    var bastionFraction: Double { bastionMaxHP > 0 ? bastionHP / bastionMaxHP : 0 }
}

/// Runs the simulation in real time with a display link: 30 ticks per second
/// at 1×, two or three ticks per frame budget at 2× and 3×.
@MainActor
@Observable
final class BattleController {
    private(set) var hud = HUDSnapshot()
    private(set) var isRunning = false
    /// A run is on and the Citadel still stands (not waiting on a revive).
    /// Changes only when that flips, so views can watch it cheaply.
    private(set) var isFighting = false
    private(set) var runID = 0
    var speed = 1 {
        didSet { simulation?.speed = speed }
    }

    @ObservationIgnored private(set) var simulation: BattleSimulation?
    @ObservationIgnored weak var scene: BattleScene?
    @ObservationIgnored var onEvents: (([SimEvent]) -> Void)?
    @ObservationIgnored var onStateChange: ((RunState) -> Void)?
    @ObservationIgnored var onHUD: ((HUDSnapshot) -> Void)?

    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var proxy: DisplayLinkProxy?
    @ObservationIgnored private var lastTimestamp: CFTimeInterval?
    @ObservationIgnored private var accumulator = 0.0
    @ObservationIgnored private var lastHUD: CFTimeInterval = 0
    @ObservationIgnored private var paused = false
    @ObservationIgnored private var lastState: RunState = .running

    var sim: BattleSimulation? { simulation }

    func start(balance: Balance, setup: RunSetup, speed: Int, autoCast: Bool, prewarmSeconds: Double = 0) {
        let simulation = BattleSimulation(balance: balance, setup: setup)
        simulation.speed = speed
        simulation.autoCastEnabled = autoCast
        if prewarmSeconds > 0 {
            // Demo state: play the opening seconds instantly, buying upgrades
            // the way an engaged player would, so the field is busy.
            simulation.emitsDetailedEvents = false
            var elapsed = 0.0
            while elapsed < prewarmSeconds, simulation.state == .running {
                var bought = true
                while bought {
                    bought = false
                    let affordable = InRunUpgradeKind.allCases.filter { simulation.canBuy($0) }
                    if let cheapest = affordable.min(by: { simulation.upgradeCost($0) < simulation.upgradeCost($1) }) {
                        bought = simulation.buy(cheapest)
                    }
                }
                simulation.advance(seconds: 1)
                elapsed += 1
            }
            simulation.discardEvents()
            simulation.emitsDetailedEvents = true
        }
        self.simulation = simulation
        self.speed = speed
        runID += 1
        isRunning = true
        setFighting(true)
        paused = false
        lastState = .running
        accumulator = 0
        lastTimestamp = nil
        scene?.reset(for: simulation)
        refreshHUD()
        startLink()
    }

    func stop() {
        isRunning = false
        setFighting(false)
        link?.invalidate()
        link = nil
        refreshHUD()
    }

    func pause() {
        paused = true
        lastTimestamp = nil
    }

    func resume() {
        paused = false
        lastTimestamp = nil
    }

    func setAutoCast(_ enabled: Bool) {
        simulation?.autoCastEnabled = enabled
    }

    func updateWorkshop(_ bonuses: WorkshopBonuses) {
        simulation?.workshop = bonuses
        refreshHUD()
    }

    @discardableResult
    func buy(_ kind: InRunUpgradeKind) -> Bool {
        guard let simulation, simulation.buy(kind) else { return false }
        flushEvents()
        refreshHUD()
        return true
    }

    @discardableResult
    func cast(_ kind: AbilityKind, at position: Double? = nil) -> Bool {
        guard let simulation, simulation.cast(kind, at: position) else { return false }
        flushEvents()
        refreshHUD()
        return true
    }

    @discardableResult
    func callNextWave() -> Bool {
        guard let simulation, simulation.callNextWave() else { return false }
        flushEvents()
        refreshHUD()
        return true
    }

    func retreat() {
        simulation?.retreat()
        checkState()
    }

    func revive() -> Bool {
        guard let simulation, simulation.revive() else { return false }
        lastState = .running
        lastTimestamp = nil
        flushEvents()
        refreshHUD()
        return true
    }

    func endRun() {
        simulation?.endRun()
        checkState()
    }

    // MARK: - Loop

    private func startLink() {
        guard link == nil else { return }
        let proxy = DisplayLinkProxy { [weak self] link in self?.frame(link) }
        let link = CADisplayLink(target: proxy, selector: #selector(DisplayLinkProxy.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.proxy = proxy
        self.link = link
    }

    private func frame(_ link: CADisplayLink) {
        guard let simulation, isRunning else { return }
        defer { lastTimestamp = link.timestamp }
        guard !paused, simulation.state == .running, let last = lastTimestamp else { return }
        let elapsed = min(0.25, max(0, link.timestamp - last))
        accumulator += elapsed * Double(speed)
        var steps = 0
        while accumulator >= simulation.dt && steps < 12 {
            simulation.step()
            accumulator -= simulation.dt
            steps += 1
            if simulation.state != .running { break }
        }
        if steps == 12 { accumulator = 0 }
        flushEvents()
        if link.timestamp - lastHUD > 0.1 {
            lastHUD = link.timestamp
            refreshHUD()
        }
        checkState()
    }

    private func flushEvents() {
        guard let simulation else { return }
        let events = simulation.drainEvents()
        scene?.render(simulation, events: events)
        if !events.isEmpty { onEvents?(events) }
    }

    private func checkState() {
        guard let simulation else { return }
        if simulation.state != lastState {
            lastState = simulation.state
            setFighting(isRunning && simulation.state == .running)
            refreshHUD()
            onStateChange?(simulation.state)
        }
    }

    private func setFighting(_ value: Bool) {
        if isFighting != value { isFighting = value }
    }

    func refreshHUD() {
        guard let sim = simulation else { return }
        var snapshot = HUDSnapshot()
        snapshot.wave = sim.wave
        snapshot.waveProgress = sim.waveProgress
        snapshot.bossWave = sim.isBossWave
        snapshot.bastionHP = sim.bastionHP
        snapshot.bastionMaxHP = sim.bastionMaxHP
        snapshot.coins = sim.coins
        snapshot.troops = sim.aliveTroops
        snapshot.fieldCap = sim.fieldCap
        snapshot.kills = sim.stats.kills
        snapshot.state = sim.state
        snapshot.revivesUsed = sim.revivesUsed
        snapshot.elapsed = sim.time
        snapshot.nextWaveCost = sim.nextWaveCost
        snapshot.canCallNextWave = sim.canCallNextWave
        snapshot.upgrades = InRunUpgradeKind.allCases.map { kind in
            HUDSnapshot.Upgrade(
                kind: kind,
                level: sim.level(kind),
                cost: sim.upgradeCost(kind),
                affordable: sim.canBuy(kind),
                maxed: sim.isMaxed(kind)
            )
        }
        snapshot.abilities = AbilityKind.allCases.filter { sim.hasAbility($0) }.map { kind in
            let cooldown = sim.balance.abilityDef(kind).cooldown
            let left = sim.cooldownRemaining(kind)
            return HUDSnapshot.Ability(
                kind: kind,
                cooldownFraction: cooldown > 0 ? left / cooldown : 0,
                secondsLeft: Int(left.rounded(.up)),
                ready: sim.canCast(kind),
                active: sim.isActive(kind)
            )
        }
        if snapshot != hud {
            hud = snapshot
            onHUD?(snapshot)
        }
    }
}

/// CADisplayLink retains its target; this proxy breaks the cycle.
@MainActor
private final class DisplayLinkProxy: NSObject {
    private let handler: (CADisplayLink) -> Void

    init(_ handler: @escaping (CADisplayLink) -> Void) {
        self.handler = handler
    }

    @objc func tick(_ link: CADisplayLink) {
        handler(link)
    }
}
