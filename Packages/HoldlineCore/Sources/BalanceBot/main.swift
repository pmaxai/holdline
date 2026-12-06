import Foundation
import HoldlineCore

// Headless balancing bot. Plays simulated weeks for four player profiles and
// reports the best wave reached by session and by day, against the pacing
// targets from the design document.
//
//   swift run -c release BalanceBot [--runs 1000] [--balance path.json] [--report out.md] [--strict]

struct Profile {
    var name: String
    var sessionHours: [Double]
    var firstSessionMinutes: Double
    var sessionMinutes: Double
    var decisionInterval: Double
    var usesAbilities: Bool
    var buysStarterPack: Bool
    var buysCharter: Bool
    var speedsUpResearch: Bool
    var revives: Bool
    var buysResearchSlot: Bool
    /// Gems bought each day (550 = the €4.99 bag).
    var gemsBoughtPerDay: Int = 0
    /// Spends gems on workshop upgrades once Scrap runs out.
    var buysWorkshopWithGems: Bool = false
    /// Most gems spent to finish one research job early.
    var maxSpeedUpGems: Int = 40
}

let profiles: [Profile] = [
    Profile(name: "idle", sessionHours: [9, 13, 20], firstSessionMinutes: 12, sessionMinutes: 6,
            decisionInterval: 20, usesAbilities: false, buysStarterPack: false, buysCharter: false,
            speedsUpResearch: false, revives: false, buysResearchSlot: false),
    Profile(name: "active", sessionHours: [8, 12.5, 18, 21.5], firstSessionMinutes: 12, sessionMinutes: 10,
            decisionInterval: 2, usesAbilities: true, buysStarterPack: false, buysCharter: false,
            speedsUpResearch: false, revives: false, buysResearchSlot: true),
    Profile(name: "paying", sessionHours: [8, 12.5, 18, 21.5], firstSessionMinutes: 12, sessionMinutes: 10,
            decisionInterval: 2, usesAbilities: true, buysStarterPack: true, buysCharter: true,
            speedsUpResearch: true, revives: true, buysResearchSlot: true),
    Profile(name: "spender", sessionHours: [8, 12.5, 18, 21.5], firstSessionMinutes: 12, sessionMinutes: 10,
            decisionInterval: 2, usesAbilities: true, buysStarterPack: true, buysCharter: true,
            speedsUpResearch: true, revives: true, buysResearchSlot: true,
            // One Gem bag ($4.99) a day.
            gemsBoughtPerDay: 5_500, buysWorkshopWithGems: true, maxSpeedUpGems: 20_000),
]

struct Target {
    var label: String
    var low: Double
    var high: Double
    var value: (Trace) -> Double
}

struct Trace {
    var session1 = 0
    var days = [Int](repeating: 0, count: 7)
    var runs = 0
    var runMinutes: [Double] = []
    var firstRunWave = 0
    var firstRunMinutes = 0.0
    var gemsEarned = 0
    var researchDoneDay: [ResearchKind: Int] = [:]
    var bossDeaths = 0
    var deaths = 0
    /// Game seconds from the first hit on the Citadel to its fall, per defeat.
    var lastStands: [Double] = []
    /// Times enemies reached the Citadel, and how many of those it survived.
    var breaches = 0
    var breachesHeld = 0
    /// Times enemies stood in the ward for a few seconds and were driven out.
    var wardHolds = 0
}

let targets: [Target] = [
    Target(label: "Session 1 (10–12)", low: 10, high: 12) { Double($0.session1) },
    Target(label: "Day 1 (about 20)", low: 20, high: 20) { Double($0.days[0]) },
    Target(label: "Day 3 (35–40)", low: 35, high: 40) { Double($0.days[2]) },
    Target(label: "Day 7 (50)", low: 50, high: 50) { Double($0.days[6]) },
]
let tolerance = 0.2

let workshopWeights: [WorkshopKind: Double] = [
    .troopDamage: 1.0, .troopHP: 0.8, .attackSpeed: 0.8, .fieldCap: 1.0, .bastionHP: 0.7,
    .critChance: 0.6, .scrapPerRun: 0.6, .turretDamage: 0.5, .bastionRegen: 0.5, .coinsPerKill: 0.5,
    .startingCoins: 0.4, .archerRange: 0.3, .shieldBlock: 0.3, .offlineRate: 0.3, .bossBounty: 0.2,
]

let inRunWeights: [InRunUpgradeKind: Double] = [
    .troopDamage: 1.0, .troopHP: 0.9, .fieldCap: 1.2, .spawnSpeed: 0.8, .bastionHP: 0.6,
    .bastionRegen: 0.5, .coinBonus: 0.5, .turretDamage: 0.4,
]

let researchOrder: [ResearchKind] = [
    .unlockArchers, .rally, .unlockShields, .barrage, .gameSpeed2x, .autoCast, .offlinePatrol, .workshopCaps,
]

func spendWorkshop(_ meta: inout MetaGame) {
    while true {
        var best: (WorkshopKind, Double)?
        for kind in WorkshopKind.allCases where meta.canBuyWorkshop(kind, amount: .one) {
            let cost = meta.workshopPurchase(kind, amount: .one).cost
            let score = cost / (workshopWeights[kind] ?? 0.1)
            if best == nil || score < best!.1 { best = (kind, score) }
        }
        guard let pick = best else { return }
        meta.buyWorkshop(pick.0, amount: .one)
    }
}

func spendResearch(_ meta: inout MetaGame, now: Date, profile: Profile) {
    if profile.buysResearchSlot, meta.nextSlotPrice == meta.balance.gemPrices.secondSlot,
       meta.save.gems >= meta.balance.gemPrices.secondSlot {
        meta.buyResearchSlot()
    }
    for kind in researchOrder where meta.freeResearchSlots > 0 {
        // Keep enough Scrap flowing into the workshop: research only takes a
        // share of the bank, except for the cheap early unlocks.
        if meta.canStartResearch(kind) {
            meta.startResearch(kind, now: now)
        }
    }
    if profile.speedsUpResearch {
        for job in meta.save.researchJobs {
            if let cost = meta.speedUpCost(job.kind, now: now), cost > 0, cost <= profile.maxSpeedUpGems, meta.save.gems >= cost + 50 {
                meta.speedUp(job.kind, now: now)
            }
        }
    }
}

/// After Scrap: the best-weighted workshop level for gems, keeping enough
/// gems for a revive.
func spendWorkshopGems(_ meta: inout MetaGame) {
    let reserve = meta.balance.gemPrices.revive
    while true {
        var best: (WorkshopKind, Double)?
        for kind in WorkshopKind.allCases {
            let purchase = meta.workshopGemPurchase(kind, amount: .one)
            guard purchase.levels > 0, purchase.gems + reserve <= meta.save.gems else { continue }
            let score = Double(purchase.gems) / (workshopWeights[kind] ?? 0.1)
            if best == nil || score < best!.1 { best = (kind, score) }
        }
        guard let pick = best else { return }
        meta.buyWorkshopWithGems(pick.0, amount: .one)
    }
}

func spend(_ meta: inout MetaGame, now: Date, profile: Profile) {
    meta.completeFinishedResearch(now: now)
    spendResearch(&meta, now: now, profile: profile)
    spendWorkshop(&meta)
    if profile.buysWorkshopWithGems { spendWorkshopGems(&meta) }
}

var lastRunBossAlive = false
var lastRunStand: Double?
var lastRunBreaches = 0
var lastRunBreachesHeld = 0
var lastRunWardHolds = 0
var lastRunPeakEnemies = 0

/// A breach ends when the Citadel goes this many game seconds without a hit.
let breachQuietSeconds = 15.0

func playRun(_ meta: inout MetaGame, profile: Profile, seed: UInt64) -> RunResult {
    let sim = BattleSimulation(balance: meta.balance, setup: meta.runSetup(seed: seed))
    lastRunBossAlive = false
    lastRunStand = nil
    lastRunBreaches = 0
    lastRunBreachesHeld = 0
    lastRunWardHolds = 0
    lastRunPeakEnemies = 0
    sim.emitsDetailedEvents = false
    sim.speed = meta.maxGameSpeed
    var nextDecision = 0.0
    var previousHP = sim.bastionHP
    var breachStart: Double?
    var lastHit = -Double.infinity
    var wardSince: Double?
    while sim.state != .finished {
        if sim.state == .defeated {
            lastRunBossAlive = sim.units.contains { $0.alive && $0.isBoss }
            if lastRunStand == nil { lastRunStand = sim.time - (breachStart ?? sim.time) }
            if profile.revives, sim.revivesUsed == 0, meta.buyRevive() {
                sim.revive()
                breachStart = nil
                previousHP = sim.bastionHP
            } else {
                sim.endRun()
                break
            }
        }
        sim.step()
        sim.discardEvents()
        lastRunPeakEnemies = max(lastRunPeakEnemies, sim.aliveEnemies)
        if sim.bastionHP < previousHP - 1e-9 {
            if breachStart == nil {
                breachStart = sim.time
                lastRunBreaches += 1
            }
            lastHit = sim.time
        } else if breachStart != nil, sim.time - lastHit > breachQuietSeconds {
            breachStart = nil
            lastRunBreachesHeld += 1
        }
        previousHP = sim.bastionHP
        if sim.wardActive {
            if wardSince == nil { wardSince = sim.time }
        } else if let since = wardSince {
            if sim.state == .running, sim.time - since >= 3 { lastRunWardHolds += 1 }
            wardSince = nil
        }
        if sim.time >= nextDecision {
            nextDecision += profile.decisionInterval
            while true {
                var best: (InRunUpgradeKind, Double)?
                for kind in InRunUpgradeKind.allCases where sim.canBuy(kind) {
                    let score = sim.upgradeCost(kind) / (inRunWeights[kind] ?? 0.1)
                    if best == nil || score < best!.1 { best = (kind, score) }
                }
                guard let pick = best else { break }
                sim.buy(pick.0)
            }
            if profile.usesAbilities, sim.aliveEnemies >= 3 {
                if sim.canCast(.rally) { sim.cast(.rally) }
                if sim.canCast(.barrage) { sim.cast(.barrage) }
            }
        }
        if sim.time > 4 * 3600 { sim.retreat() }
    }
    return sim.result
}

func simulatePlayer(profile: Profile, seed: UInt64, balance: Balance) -> Trace {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    let start = Date(timeIntervalSince1970: 1_800_000_000 - 8 * 3600)
    var meta = MetaGame(save: SaveData(now: start), balance: balance, calendar: calendar)
    var rng = SeededRandom(seed: seed)
    var now = start
    var trace = Trace()

    for day in 0..<7 {
        for (index, hour) in profile.sessionHours.enumerated() {
            let sessionStart = start.addingTimeInterval(Double(day) * 86_400 + hour * 3600)
            if sessionStart > now { now = sessionStart }
            meta.completeFinishedResearch(now: now)
            if meta.hasOfflineToCollect(now: now) {
                meta.collectOffline(now: now, doubled: false)
            } else {
                meta.markActive(now: now)
            }
            meta.refreshDaily(now: now)
            meta.claimLoginReward(now: now)
            if index == 0, profile.gemsBoughtPerDay > 0 { meta.addGems(profile.gemsBoughtPerDay) }
            spend(&meta, now: now, profile: profile)

            let minutes = (day == 0 && index == 0) ? profile.firstSessionMinutes : profile.sessionMinutes
            let end = now.addingTimeInterval(minutes * 60)
            while now < end {
                let gemsBefore = meta.save.lifetimeGems
                let result = playRun(&meta, profile: profile, seed: rng.next())
                now = now.addingTimeInterval(max(10, result.realSeconds))
                meta.finishRun(result, now: now)
                meta.markActive(now: now)
                trace.runs += 1
                trace.runMinutes.append(result.realSeconds / 60)
                if !result.retreated {
                    trace.deaths += 1
                    if lastRunBossAlive { trace.bossDeaths += 1 }
                }
                if let stand = lastRunStand { trace.lastStands.append(stand) }
                trace.breaches += lastRunBreaches
                trace.breachesHeld += lastRunBreachesHeld
                trace.wardHolds += lastRunWardHolds
                if trace.runs == 1 {
                    trace.firstRunWave = result.wave
                    trace.firstRunMinutes = result.realSeconds / 60
                }
                if profile.buysStarterPack, meta.shouldOfferStarterPack {
                    meta.save.starterPackOffered = true
                    meta.applyEntitlements(Set(["holdline.starterpack"] + (meta.save.ownsCharter ? ["holdline.charter"] : [])))
                }
                if profile.buysCharter, !meta.save.ownsCharter, meta.save.runsPlayed >= 2 {
                    meta.applyEntitlements(Set(["holdline.charter"] + (meta.save.ownsStarterPack ? ["holdline.starterpack"] : [])))
                }
                spend(&meta, now: now, profile: profile)
                trace.gemsEarned += meta.save.lifetimeGems - gemsBefore
            }
            for missionIndex in meta.save.missions.missions.indices {
                meta.claimMission(at: missionIndex)
            }
            meta.claimMissionBonus()
            for kind in ResearchKind.allCases where trace.researchDoneDay[kind] == nil {
                if meta.save.researchDone.contains(kind) || meta.researchLevel(kind) > 0 {
                    trace.researchDoneDay[kind] = day + 1
                }
            }
            if day == 0 && index == 0 { trace.session1 = meta.bestWave }
        }
        trace.days[day] = meta.bestWave
    }
    trace.gemsEarned = meta.save.lifetimeGems
    return trace
}

func median(_ values: [Double]) -> Double {
    guard !values.isEmpty else { return 0 }
    let sorted = values.sorted()
    let mid = sorted.count / 2
    return sorted.count % 2 == 0 ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
}

func format(_ value: Double) -> String {
    let rounded = (value * 10).rounded() / 10
    return rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
}

// MARK: - Main

let arguments = Array(CommandLine.arguments.dropFirst())
func option(_ name: String) -> String? {
    guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
    return arguments[index + 1]
}

let runsPerProfile = Int(option("--runs") ?? "") ?? 1000
let strict = arguments.contains("--strict")
let reportPath = option("--report")
let balance: Balance
if let path = option("--balance") {
    balance = try BalanceLoader.decode(Data(contentsOf: URL(fileURLWithPath: path)))
} else {
    balance = BalanceLoader.bundled()
}

let clock = Date()
var lines: [String] = []
lines.append("# Balancing bot report")
lines.append("")
lines.append("Balance version \(balance.version). Best wave on battlefield 1, median across simulated players; about \(runsPerProfile) runs per profile. Pass band: target ±\(Int(tolerance * 100))%.")
lines.append("")
lines.append("| Profile | Players | Runs | First run | Session 1 | Day 1 | Day 2 | Day 3 | Day 5 | Day 7 | Median run | Boss alive at defeat | Last stand | Breaches held | Ward holds per run | Gems by day 7 |")
lines.append("| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |")

var failures: [String] = []
var rows: [String] = []
var notes: [String] = []
for profile in profiles {
    var traces: [Trace] = []
    var totalRuns = 0
    var seed: UInt64 = 1
    while totalRuns < runsPerProfile {
        let trace = simulatePlayer(profile: profile, seed: seed &* 0x9E37_79B9 &+ 7, balance: balance)
        traces.append(trace)
        totalRuns += trace.runs
        seed += 1
        if traces.count >= 200 { break }
    }
    let first = median(traces.map { Double($0.firstRunWave) })
    let firstMinutes = median(traces.map(\.firstRunMinutes))
    let session1 = median(traces.map { Double($0.session1) })
    let day1 = median(traces.map { Double($0.days[0]) })
    let day2 = median(traces.map { Double($0.days[1]) })
    let day3 = median(traces.map { Double($0.days[2]) })
    let day5 = median(traces.map { Double($0.days[4]) })
    let bossShare = Double(traces.map(\.bossDeaths).reduce(0, +)) / Double(max(1, traces.map(\.deaths).reduce(0, +)))
    let day7 = median(traces.map { Double($0.days[6]) })
    let runLength = median(traces.flatMap(\.runMinutes))
    let gems = median(traces.map { Double($0.gemsEarned) })
    let stand = median(traces.flatMap(\.lastStands))
    let held = Double(traces.map(\.breachesHeld).reduce(0, +)) / Double(max(1, traces.map(\.breaches).reduce(0, +)))
    let wardHolds = Double(traces.map(\.wardHolds).reduce(0, +)) / Double(max(1, totalRuns))
    rows.append("| \(profile.name) | \(traces.count) | \(totalRuns) | wave \(format(first)) in \(format(firstMinutes)) min | \(format(session1)) | \(format(day1)) | \(format(day2)) | \(format(day3)) | \(format(day5)) | \(format(day7)) | \(format(runLength)) min | \(Int((bossShare * 100).rounded()))% | \(format(stand)) s | \(Int((held * 100).rounded()))% | \(format(wardHolds)) | \(format(gems)) |")

    if profile.name == "active" {
        for target in targets {
            let value = median(traces.map(target.value))
            let low = target.low * (1 - tolerance)
            let high = target.high * (1 + tolerance)
            if value < low || value > high {
                failures.append("\(target.label): got \(format(value)), allowed \(format(low))–\(format(high))")
            }
        }
        var unlocks: [String] = []
        for kind in researchOrder {
            let days = traces.compactMap { $0.researchDoneDay[kind] }.map(Double.init)
            unlocks.append("\(kind.rawValue): day \(days.isEmpty ? "–" : format(median(days)))")
        }
        notes.append("Active player research finished (median day): " + unlocks.joined(separator: ", ") + ".")
    }
}

lines.append(contentsOf: rows)
lines.append("")
lines.append("Last stand: median game seconds from the first hit on the Citadel to its fall. Breaches held: share of times enemies reached the Citadel that it survived (\(Int(breachQuietSeconds)) s without a hit). Ward holds: enemies stood in the ward for 3 s or more and were driven out.")
lines.append("")
lines.append(contentsOf: notes)
lines.append("")

// Endgame: armies far stronger than any player builds in a week must still
// fall, so no run goes on forever. A run still going after four game hours
// counts as endless.
struct Veteran {
    var name: String
    var capResearch: Int
    var aetherLevels: Int
}
let veterans = [
    Veteran(name: "veteran (Forge maxed, Forge caps 5, Aether 15 each)", capResearch: 5, aetherLevels: 15),
    Veteran(name: "maxed (Forge caps 20, Aether 40 each)", capResearch: 20, aetherLevels: 40),
]
let endgameProfile = profiles.first { $0.name == "spender" }!
lines.append("Endgame (5 runs each, spender's in-battle choices):")
lines.append("")
lines.append("| Army | Median wave | Highest wave | Endless runs | Most enemies on the field |")
lines.append("| --- | --- | --- | --- | --- |")
for veteran in veterans {
    var save = SaveData(now: clock)
    save.bestWave = [1: 150]
    save.ownsCharter = true
    for def in balance.research {
        save.researchDone.insert(def.kind)
        if def.isRepeatable { save.researchLevels[def.kind] = def.maxLevel ?? veteran.capResearch }
    }
    save.researchLevels[.workshopCaps] = veteran.capResearch
    for kind in AetherKind.allCases { save.aetherUpgrades[kind] = veteran.aetherLevels }
    var meta = MetaGame(save: save, balance: balance)
    for kind in WorkshopKind.allCases { meta.save.workshop[kind] = meta.workshopMaxLevel(kind) }
    var waves: [Double] = []
    var endless = 0
    var peak = 0
    for seed in 1...5 {
        var runMeta = meta
        let result = playRun(&runMeta, profile: endgameProfile, seed: UInt64(seed) * 7919)
        waves.append(Double(result.wave))
        if result.retreated { endless += 1 }
        peak = max(peak, lastRunPeakEnemies)
    }
    lines.append("| \(veteran.name) | \(format(median(waves))) | \(format(waves.max() ?? 0)) | \(endless) of 5 | \(peak) |")
    if endless > 0 { failures.append("Endgame: \(endless) of 5 runs never ended for the \(veteran.name) army") }
    if let limit = balance.waves.maxEnemiesOnField, peak > limit + 20 {
        failures.append("Endgame: \(peak) enemies on the field at once, limit \(limit)")
    }
}
lines.append("")
if failures.isEmpty {
    lines.append("Result: the active free player hits every pacing target within ±20%, and every endgame run ends.")
} else {
    lines.append("Result: \(failures.count) target(s) missed:")
    for failure in failures { lines.append("- \(failure)") }
}
lines.append("")
lines.append("Took \(format(Date().timeIntervalSince(clock))) s.")

let report = lines.joined(separator: "\n")
print(report)
if let reportPath {
    try report.write(toFile: reportPath, atomically: true, encoding: .utf8)
}
if strict && !failures.isEmpty {
    exit(1)
}
