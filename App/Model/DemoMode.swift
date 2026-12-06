import Foundation
import HoldlineCore

/// A mid-game state for App Store screenshots and UI tests. Enabled with the
/// launch argument `-HLDemo <tab>` (battle, workshop, lab, army, store,
/// missions, and iap-offers, iap-gems, iap-starter, iap-charter for the
/// in-app purchase review screenshots). Nothing is saved and no sign-in
/// prompts appear.
struct DemoMode {
    var tab: AppTab
    var sheet: ActiveSheet?
    /// Show the review catalog's names and US prices in the Store, since a
    /// simulator in CI has no App Store to load them from.
    var reviewPrices = false
    /// Scroll the Store to this section when it appears ("gems").
    var storeAnchor: String?
    /// The Starter Pack and the Charter are already bought.
    var ownsOffers = false
    /// A player past the Ascension wave who has ascended before.
    var ascended = false
    var seed: UInt64 = 2026
    var startWave = 19
    var prewarmSeconds = 40.0

    static func fromLaunchArguments(_ arguments: [String] = ProcessInfo.processInfo.arguments) -> DemoMode? {
        guard let index = arguments.firstIndex(of: "-HLDemo") else { return nil }
        let value = index + 1 < arguments.count ? arguments[index + 1] : "battle"
        switch value {
        case "workshop": return DemoMode(tab: .workshop)
        case "lab": return DemoMode(tab: .lab)
        case "army": return DemoMode(tab: .army)
        case "store": return DemoMode(tab: .store)
        case "missions": return DemoMode(tab: .battle, sheet: .missions)
        case "iap-offers": return DemoMode(tab: .store, reviewPrices: true)
        case "iap-gems": return DemoMode(tab: .store, reviewPrices: true, storeAnchor: "gems")
        case "iap-starter": return DemoMode(tab: .store, sheet: .starterPack, reviewPrices: true)
        case "iap-charter": return DemoMode(tab: .store, sheet: .charter, reviewPrices: true)
        case "iap-bought": return DemoMode(tab: .store, reviewPrices: true, ownsOffers: true)
        case "ascension": return DemoMode(tab: .lab, ascended: true)
        default: return DemoMode(tab: .battle)
        }
    }

    /// The products as set up in App Store Connect (US prices), for the
    /// review screenshots. Real players always see StoreKit's prices.
    static let reviewCatalog: [String: (name: String, price: String)] = [
        "holdline.gems.pouch": ("Gem pouch", "$0.99"),
        "holdline.gems.bag": ("Gem bag", "$4.99"),
        "holdline.gems.chest": ("Gem chest", "$9.99"),
        "holdline.gems.crate": ("Gem crate", "$19.99"),
        "holdline.gems.trove": ("Gem trove", "$49.99"),
        "holdline.gems.vault": ("Gem vault", "$99.99"),
        "holdline.starterpack": ("Starter Pack", "$4.99"),
        "holdline.charter": ("Commander's Charter", "$9.99"),
    ]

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
        if ascended {
            save.bestWave = [1: 118]
            save.allTimeBestWave = 131
            save.ascensions = 2
            save.aether = 14
            save.lifetimeAether = 61
            save.aetherUpgrades = [.essence: 4, .army: 3, .citadel: 2, .research: 1]
        }
        if ownsOffers {
            save.ownsStarterPack = true
            save.starterPackGranted = true
            save.ownsCharter = true
        }
        save.starterPackOffered = true
        save.charterOffered = true
        save.gameSpeed = 2
        save.researchDone = [.unlockArchers, .rally, .unlockShields, .barrage, .gameSpeed2x]
        save.researchLevels = [.offlinePatrol: 1]
        save.researchJobs = [
            ResearchJob(kind: .autoCast, level: 0, startedAt: now.addingTimeInterval(-9_000), endsAt: now.addingTimeInterval(5_400)),
        ]
        save.workshop = [
            .troopDamage: 34, .attackSpeed: 14, .archerRange: 6, .critChance: 10, .turretDamage: 16,
            .troopHP: 31, .bastionHP: 24, .bastionRegen: 10, .shieldBlock: 8, .fieldCap: 4,
            .coinsPerKill: 18, .scrapPerRun: 14, .startingCoins: 30, .offlineRate: 6, .bossBounty: 4,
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
