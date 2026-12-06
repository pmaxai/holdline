import Foundation

/// A research project in progress. End times are absolute, so research keeps
/// running while the app is closed.
public struct ResearchJob: Codable, Sendable, Equatable {
    public var kind: ResearchKind
    /// Level being researched (repeatable projects), 0 for one-off projects.
    public var level: Int
    public var startedAt: Date
    public var endsAt: Date

    public init(kind: ResearchKind, level: Int, startedAt: Date, endsAt: Date) {
        self.kind = kind
        self.level = level
        self.startedAt = startedAt
        self.endsAt = endsAt
    }
}

public struct RunRecord: Codable, Sendable, Equatable {
    public var wave: Int
    public var battlefield: Int
    public var scrap: Double
    public var realSeconds: Double
    public var endedAt: Date

    public var scrapPerMinute: Double { scrap / max(1, realSeconds / 60) }

    public init(wave: Int, battlefield: Int, scrap: Double, realSeconds: Double, endedAt: Date) {
        self.wave = wave
        self.battlefield = battlefield
        self.scrap = scrap
        self.realSeconds = realSeconds
        self.endedAt = endedAt
    }
}

public struct Mission: Codable, Sendable, Equatable, Identifiable {
    public var id: String { templateID }
    public var templateID: String
    public var type: MissionType
    public var target: Double
    public var progress: Double
    public var reward: Int
    public var claimed: Bool

    public init(templateID: String, type: MissionType, target: Double, progress: Double, reward: Int, claimed: Bool) {
        self.templateID = templateID
        self.type = type
        self.target = target
        self.progress = progress
        self.reward = reward
        self.claimed = claimed
    }

    public var isComplete: Bool { progress >= target }
    public var fraction: Double { target > 0 ? min(1, progress / target) : 1 }
}

public struct MissionState: Codable, Sendable, Equatable {
    public var day: DayKey?
    public var missions: [Mission] = []
    public var bonusClaimed = false

    public init() {}
}

public struct LoginCalendarState: Codable, Sendable, Equatable {
    /// Index of the next reward to claim (0…6).
    public var nextIndex = 0
    public var lastClaimDay: DayKey?

    public init() {}
}

public struct Settings: Codable, Sendable, Equatable {
    public var sound = true
    public var music = true
    public var haptics = true
    public var damageNumbers = true
    public var reduceMotion = false
    public var dailyReminder = false
    public var autoCast = true
    /// Stops the screen from dimming while a battle is running.
    public var keepScreenOn = true

    public init() {}

    /// Tolerant decoding: settings added later fall back to their defaults
    /// instead of resetting every setting.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Settings()
        func value(_ key: CodingKeys, _ fallback: Bool) -> Bool {
            (try? c.decodeIfPresent(Bool.self, forKey: key)) ?? fallback
        }
        sound = value(.sound, defaults.sound)
        music = value(.music, defaults.music)
        haptics = value(.haptics, defaults.haptics)
        damageNumbers = value(.damageNumbers, defaults.damageNumbers)
        reduceMotion = value(.reduceMotion, defaults.reduceMotion)
        dailyReminder = value(.dailyReminder, defaults.dailyReminder)
        autoCast = value(.autoCast, defaults.autoCast)
        keepScreenOn = value(.keepScreenOn, defaults.keepScreenOn)
    }
}

public enum TutorialStep: Int, Codable, Sendable, Comparable {
    case firstRun = 0
    case buyUpgrade
    case finishFirstRun
    case openWorkshop
    case openLab
    case startResearch
    case done

    public static func < (lhs: TutorialStep, rhs: TutorialStep) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// The whole save file. Small enough for iCloud key-value storage.
public struct SaveData: Codable, Sendable, Equatable {
    public static let currentVersion = 1

    public var version = SaveData.currentVersion
    public var createdAt: Date
    public var updatedAt: Date

    // Currencies
    public var scrap: Double = 0
    public var gems: Int = 0
    public var lifetimeScrap: Double = 0
    public var lifetimeGems: Int = 0

    // Permanent progress
    public var workshop: [WorkshopKind: Int] = [:]
    public var researchDone: Set<ResearchKind> = []
    public var researchLevels: [ResearchKind: Int] = [:]
    public var researchJobs: [ResearchJob] = []
    public var boughtSecondSlot = false
    public var boughtThirdSlot = false

    // Runs
    public var runsPlayed = 0
    public var bestWave: [Int: Int] = [:]
    public var milestonesClaimed: [Int: Int] = [:]
    public var recentRuns: [RunRecord] = []
    public var totalKills = 0
    public var currentBattlefield = 1
    public var overclockNextRun = false
    public var gameSpeed = 1

    // Daily play
    public var missions = MissionState()
    public var loginCalendar = LoginCalendarState()
    public var bossGemsDay: DayKey?
    public var bossGemsToday = 0

    // Offline patrol
    public var lastActiveAt: Date
    /// Highest wall-clock time seen. Timers never run backwards past it.
    public var clockHighWater: Date

    // Store
    public var processedTransactions: Set<UInt64> = []
    public var ownsStarterPack = false
    public var ownsCharter = false
    public var starterPackGranted = false
    public var starterPackOffered = false
    public var charterOffered = false

    // Ascension
    public var ascensions = 0
    public var aether = 0
    public var lifetimeAether = 0
    public var aetherUpgrades: [AetherKind: Int] = [:]
    /// Best wave over all ascensions; `bestWave` starts over with each one.
    public var allTimeBestWave = 0

    // Cosmetics
    public var skinsOwned: Set<String> = [SkinDef.defaultID]
    public var equippedSkin = SkinDef.defaultID

    // Misc
    public var settings = Settings()
    public var tutorial: TutorialStep = .firstRun
    public var askedForNotifications = false
    public var askedForGameCenter = false
    /// Snapshot of the run in progress. If the app is closed mid-run, the next
    /// launch pays it out as a retreat, so nothing earned is lost.
    public var abandonedRun: RunResult?

    public init(now: Date) {
        createdAt = now
        updatedAt = now
        lastActiveAt = now
        clockHighWater = now
    }

    enum CodingKeys: String, CodingKey {
        case version, createdAt, updatedAt, scrap, gems, lifetimeScrap, lifetimeGems
        case workshop, researchDone, researchLevels, researchJobs, boughtSecondSlot, boughtThirdSlot
        case runsPlayed, bestWave, milestonesClaimed, recentRuns, totalKills, currentBattlefield, overclockNextRun, gameSpeed
        case missions, loginCalendar, bossGemsDay, bossGemsToday
        case lastActiveAt, clockHighWater
        case processedTransactions, ownsStarterPack, ownsCharter, starterPackGranted, starterPackOffered, charterOffered
        case skinsOwned, equippedSkin, settings, tutorial, askedForNotifications, askedForGameCenter
        case abandonedRun
        case ascensions, aether, lifetimeAether, aetherUpgrades, allTimeBestWave
    }

    /// Tolerant decoding: fields added in later versions fall back to defaults,
    /// and unknown upgrade or research names from newer builds are skipped.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let now = Date()
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        version = value(.version, SaveData.currentVersion)
        createdAt = value(.createdAt, now)
        updatedAt = value(.updatedAt, now)
        scrap = value(.scrap, 0)
        gems = value(.gems, 0)
        lifetimeScrap = value(.lifetimeScrap, 0)
        lifetimeGems = value(.lifetimeGems, 0)
        let rawWorkshop: [String: Int] = value(.workshop, [:])
        workshop = Dictionary(uniqueKeysWithValues: rawWorkshop.compactMap { key, level in
            WorkshopKind(rawValue: key).map { ($0, level) }
        })
        let rawDone: [String] = value(.researchDone, [])
        researchDone = Set(rawDone.compactMap(ResearchKind.init(rawValue:)))
        let rawLevels: [String: Int] = value(.researchLevels, [:])
        researchLevels = Dictionary(uniqueKeysWithValues: rawLevels.compactMap { key, level in
            ResearchKind(rawValue: key).map { ($0, level) }
        })
        researchJobs = value(.researchJobs, [])
        boughtSecondSlot = value(.boughtSecondSlot, false)
        boughtThirdSlot = value(.boughtThirdSlot, false)
        runsPlayed = value(.runsPlayed, 0)
        let rawBest: [String: Int] = value(.bestWave, [:])
        bestWave = Dictionary(uniqueKeysWithValues: rawBest.compactMap { key, wave in Int(key).map { ($0, wave) } })
        let rawMilestones: [String: Int] = value(.milestonesClaimed, [:])
        milestonesClaimed = Dictionary(uniqueKeysWithValues: rawMilestones.compactMap { key, wave in Int(key).map { ($0, wave) } })
        recentRuns = value(.recentRuns, [])
        totalKills = value(.totalKills, 0)
        currentBattlefield = value(.currentBattlefield, 1)
        overclockNextRun = value(.overclockNextRun, false)
        gameSpeed = value(.gameSpeed, 1)
        missions = value(.missions, MissionState())
        loginCalendar = value(.loginCalendar, LoginCalendarState())
        bossGemsDay = (try? c.decodeIfPresent(DayKey.self, forKey: .bossGemsDay)) ?? nil
        bossGemsToday = value(.bossGemsToday, 0)
        lastActiveAt = value(.lastActiveAt, now)
        clockHighWater = value(.clockHighWater, lastActiveAt)
        processedTransactions = value(.processedTransactions, [])
        ownsStarterPack = value(.ownsStarterPack, false)
        ownsCharter = value(.ownsCharter, false)
        starterPackGranted = value(.starterPackGranted, false)
        starterPackOffered = value(.starterPackOffered, false)
        charterOffered = value(.charterOffered, false)
        skinsOwned = value(.skinsOwned, [SkinDef.defaultID])
        equippedSkin = value(.equippedSkin, SkinDef.defaultID)
        settings = value(.settings, Settings())
        tutorial = value(.tutorial, TutorialStep.firstRun)
        askedForNotifications = value(.askedForNotifications, false)
        askedForGameCenter = value(.askedForGameCenter, false)
        abandonedRun = (try? c.decodeIfPresent(RunResult.self, forKey: .abandonedRun)) ?? nil
        ascensions = value(.ascensions, 0)
        aether = value(.aether, 0)
        lifetimeAether = value(.lifetimeAether, 0)
        let rawAether: [String: Int] = value(.aetherUpgrades, [:])
        aetherUpgrades = Dictionary(uniqueKeysWithValues: rawAether.compactMap { key, level in
            AetherKind(rawValue: key).map { ($0, level) }
        })
        // Saves from before Ascension start with their best wave so far.
        allTimeBestWave = value(.allTimeBestWave, bestWave.values.max() ?? 0)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(version, forKey: .version)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(scrap, forKey: .scrap)
        try c.encode(gems, forKey: .gems)
        try c.encode(lifetimeScrap, forKey: .lifetimeScrap)
        try c.encode(lifetimeGems, forKey: .lifetimeGems)
        try c.encode(Dictionary(uniqueKeysWithValues: workshop.map { ($0.key.rawValue, $0.value) }), forKey: .workshop)
        try c.encode(researchDone.map(\.rawValue).sorted(), forKey: .researchDone)
        try c.encode(Dictionary(uniqueKeysWithValues: researchLevels.map { ($0.key.rawValue, $0.value) }), forKey: .researchLevels)
        try c.encode(researchJobs, forKey: .researchJobs)
        try c.encode(boughtSecondSlot, forKey: .boughtSecondSlot)
        try c.encode(boughtThirdSlot, forKey: .boughtThirdSlot)
        try c.encode(runsPlayed, forKey: .runsPlayed)
        try c.encode(Dictionary(uniqueKeysWithValues: bestWave.map { (String($0.key), $0.value) }), forKey: .bestWave)
        try c.encode(Dictionary(uniqueKeysWithValues: milestonesClaimed.map { (String($0.key), $0.value) }), forKey: .milestonesClaimed)
        try c.encode(recentRuns, forKey: .recentRuns)
        try c.encode(totalKills, forKey: .totalKills)
        try c.encode(currentBattlefield, forKey: .currentBattlefield)
        try c.encode(overclockNextRun, forKey: .overclockNextRun)
        try c.encode(gameSpeed, forKey: .gameSpeed)
        try c.encode(missions, forKey: .missions)
        try c.encode(loginCalendar, forKey: .loginCalendar)
        try c.encodeIfPresent(bossGemsDay, forKey: .bossGemsDay)
        try c.encode(bossGemsToday, forKey: .bossGemsToday)
        try c.encode(lastActiveAt, forKey: .lastActiveAt)
        try c.encode(clockHighWater, forKey: .clockHighWater)
        try c.encode(processedTransactions.sorted(), forKey: .processedTransactions)
        try c.encode(ownsStarterPack, forKey: .ownsStarterPack)
        try c.encode(ownsCharter, forKey: .ownsCharter)
        try c.encode(starterPackGranted, forKey: .starterPackGranted)
        try c.encode(starterPackOffered, forKey: .starterPackOffered)
        try c.encode(charterOffered, forKey: .charterOffered)
        try c.encode(skinsOwned.sorted(), forKey: .skinsOwned)
        try c.encode(equippedSkin, forKey: .equippedSkin)
        try c.encode(settings, forKey: .settings)
        try c.encode(tutorial, forKey: .tutorial)
        try c.encode(askedForNotifications, forKey: .askedForNotifications)
        try c.encode(askedForGameCenter, forKey: .askedForGameCenter)
        try c.encodeIfPresent(abandonedRun, forKey: .abandonedRun)
        try c.encode(ascensions, forKey: .ascensions)
        try c.encode(aether, forKey: .aether)
        try c.encode(lifetimeAether, forKey: .lifetimeAether)
        try c.encode(Dictionary(uniqueKeysWithValues: aetherUpgrades.map { ($0.key.rawValue, $0.value) }), forKey: .aetherUpgrades)
        try c.encode(allTimeBestWave, forKey: .allTimeBestWave)
    }
}

public enum SaveCoding {
    public static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    public static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }

    public static func encode(_ save: SaveData) throws -> Data {
        try encoder().encode(save)
    }

    public static func decode(_ data: Data) throws -> SaveData {
        try decoder().decode(SaveData.self, from: data)
    }

    /// iCloud conflict rule: keep the save with the higher lifetime Scrap, never merge.
    public static func resolve(local: SaveData?, remote: SaveData?) -> SaveData? {
        switch (local, remote) {
        case let (local?, remote?):
            if remote.lifetimeScrap > local.lifetimeScrap { return remote }
            if remote.lifetimeScrap == local.lifetimeScrap, remote.updatedAt > local.updatedAt { return remote }
            return local
        case let (local?, nil): return local
        case let (nil, remote?): return remote
        default: return nil
        }
    }
}
