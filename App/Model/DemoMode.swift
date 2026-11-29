import Foundation
import HoldlineCore

/// A mid-game state for App Store screenshots and UI tests. Enabled with the
/// launch argument `-HLDemo <tab>` (battle, workshop, lab, army, store,
/// missions). Nothing is saved and no sign-in prompts appear.
struct DemoMode {
    var tab: AppTab
    var sheet: ActiveSheet?
    var seed: UInt64 = 2026
    var startWave = 23
    var prewarmSeconds = 18.0

    static func fromLaunchArguments(_ arguments: [String] = ProcessInfo.processInfo.arguments) -> DemoMode? {
        guard let index = arguments.firstIndex(of: "-HLDemo") else { return nil }
        let value = index + 1 < arguments.count ? arguments[index + 1] : "battle"
        switch value {
        case "workshop": return DemoMode(tab: .workshop)
        case "lab": return DemoMode(tab: .lab)
        case "army": return DemoMode(tab: .army)
        case "store": return DemoMode(tab: .store)
        case "missions": return DemoMode(tab: .battle, sheet: .missions)
        default: return DemoMode(tab: .battle)
        }
    }

    func makeSave(now: Date, balance: Balance) -> SaveData {
        var save = SaveData(now: now.addingTimeInterval(-5 * 86_400))
        save.scrap = 1_840
        save.lifetimeScrap = 46_000
        save.gems = 420
        save.lifetimeGems = 900
        save.runsPlayed = 58
        save.bestWave = [1: 34]
        save.milestonesClaimed = [1: 30]
        save.totalKills = 18_400
        save.tutorial = .done
        save.askedForNotifications = true
        save.askedForGameCenter = true
        save.starterPackOffered = true
        save.charterOffered = true
        save.gameSpeed = 2
        save.researchDone = [.unlockArchers, .rally, .unlockShields, .barrage, .gameSpeed2x]
        save.researchLevels = [.offlinePatrol: 1]
        save.researchJobs = [
            ResearchJob(kind: .autoCast, level: 0, startedAt: now.addingTimeInterval(-9_000), endsAt: now.addingTimeInterval(5_400)),
        ]
        save.workshop = [
            .troopDamage: 24, .attackSpeed: 9, .archerRange: 4, .critChance: 6, .turretDamage: 12,
            .troopHP: 21, .bastionHP: 18, .bastionRegen: 8, .shieldBlock: 5, .fieldCap: 3,
            .coinsPerKill: 14, .scrapPerRun: 11, .startingCoins: 9, .offlineRate: 4, .bossBounty: 3,
        ]
        save.skinsOwned = [SkinDef.defaultID, "glacier"]
        save.recentRuns = [RunRecord(wave: 32, battlefield: 1, scrap: 380, realSeconds: 380, endedAt: now)]
        save.lastActiveAt = now
        save.clockHighWater = now
        var meta = MetaGame(save: save, balance: balance)
        meta.refreshDaily(now: now)
        for index in meta.save.missions.missions.indices {
            let target = meta.save.missions.missions[index].target
            meta.save.missions.missions[index].progress = index == 0 ? target : (target * 0.6).rounded()
        }
        return meta.save
    }
}
