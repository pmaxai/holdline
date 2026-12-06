import Foundation

// MARK: - Identifiers

public enum TroopKind: String, Codable, CaseIterable, Sendable, Hashable {
    case pikeman, archer, shield, lancer, sapper
}

public enum EnemyKind: String, Codable, CaseIterable, Sendable, Hashable {
    case drone, brute, shooter, monolith, swarm, breaker
}

public enum AbilityKind: String, Codable, CaseIterable, Sendable, Hashable {
    case rally, barrage, holdFast
}

public enum InRunUpgradeKind: String, Codable, CaseIterable, Sendable, Hashable {
    case troopDamage, troopHP, spawnSpeed, fieldCap, bastionHP, bastionRegen, turretDamage, coinBonus
}

public enum WorkshopKind: String, Codable, CaseIterable, Sendable, Hashable {
    case troopDamage, attackSpeed, archerRange, critChance, turretDamage
    case troopHP, bastionHP, bastionRegen, shieldBlock, fieldCap
    case coinsPerKill, scrapPerRun, startingCoins, offlineRate, bossBounty
}

public enum WorkshopGroup: String, Codable, CaseIterable, Sendable, Hashable {
    case attack, defense, economy
}

public enum ResearchKind: String, Codable, CaseIterable, Sendable, Hashable {
    case unlockArchers, rally, unlockShields, barrage, gameSpeed2x, autoCast, offlinePatrol, workshopCaps
}

public enum MissionType: String, Codable, CaseIterable, Sendable, Hashable {
    case playRuns, defeatEnemies, buyInRunUpgrades, earnCoins, spawnTroops, collectOffline, startResearch
    case reachWave, useRally, useBarrage, spendScrap, buyWorkshopLevels, battleMinutes
    case defeatBosses, useAbilities, earnScrap
}

// MARK: - Definitions

public struct LaneConfig: Codable, Sendable {
    public var length: Double
    public var ticksPerSecond: Int
    public var troopSpawnPosition: Double
    /// Troops advance no further than this; enemies walk down to meet them.
    public var troopHoldPosition: Double
    public var enemySpawnPosition: Double
    public var fieldCap: Int
    /// How far behind the hold line ranged troops stand (default 60).
    public var rangedHoldOffsetValue: Double?

    public var rangedHoldOffset: Double { rangedHoldOffsetValue ?? 60 }

    enum CodingKeys: String, CodingKey {
        case length, ticksPerSecond, troopSpawnPosition, troopHoldPosition, enemySpawnPosition, fieldCap
        case rangedHoldOffsetValue = "rangedHoldOffset"
    }
}

public struct BastionConfig: Codable, Sendable {
    public var hp: Double
    public var regen: Double
    public var frontPosition: Double
    public var turretDamage: Double
    public var turretInterval: Double
    public var turretRange: Double
    /// The Citadel's ward: troops this close to the Citadel front fight
    /// harder and take less damage, so a broken line can still recover.
    public var wardRangeValue: Double?
    public var wardDamageBonusValue: Double?
    public var wardDamageReductionValue: Double?
    /// Enemies the crystal hits with each shot (nearest first).
    public var turretTargetsValue: Int?
    /// Share of enemy damage the Citadel's walls let through.
    public var damageTakenValue: Double?
    /// Extra troop spawn speed while an enemy is inside the ward.
    public var wardSpawnSpeedValue: Double?
    /// Most enemies that can strike the Citadel at once; the rest wait their
    /// turn at the wall. Nil means no limit.
    public var wallAttackersValue: Int?
    /// Share of their damage that enemies waiting at the wall still deal.
    public var wallQueueDamageValue: Double?

    public var wardRange: Double { wardRangeValue ?? 0 }
    public var wardDamageBonus: Double { wardDamageBonusValue ?? 0 }
    public var wardDamageReduction: Double { wardDamageReductionValue ?? 0 }
    public var turretTargets: Int { max(1, turretTargetsValue ?? 1) }
    public var damageTaken: Double { damageTakenValue ?? 1 }
    public var wardSpawnSpeed: Double { wardSpawnSpeedValue ?? 0 }
    public var wallAttackers: Int { max(1, wallAttackersValue ?? Int.max) }
    public var wallQueueDamage: Double { wallQueueDamageValue ?? 0 }
    /// Where the ward ends, measured along the lane.
    public var wardEdge: Double { frontPosition + wardRange }

    enum CodingKeys: String, CodingKey {
        case hp, regen, frontPosition, turretDamage, turretInterval, turretRange
        case wardRangeValue = "wardRange"
        case wardDamageBonusValue = "wardDamageBonus"
        case wardDamageReductionValue = "wardDamageReduction"
        case turretTargetsValue = "turretTargets"
        case damageTakenValue = "damageTaken"
        case wardSpawnSpeedValue = "wardSpawnSpeed"
        case wallAttackersValue = "wallAttackers"
        case wallQueueDamageValue = "wallQueueDamage"
    }
}

public struct TroopDef: Codable, Sendable {
    public var kind: TroopKind
    public var hp: Double
    public var damage: Double
    public var attackInterval: Double
    public var range: Double
    public var speed: Double
    public var spawnInterval: Double
    public var firstHitMultiplier: Double?
    public var splashRadius: Double?
    public var enabled: Bool

    public var dps: Double { damage / attackInterval }
}

public struct EnemyDef: Codable, Sendable {
    public var kind: EnemyKind
    public var hp: Double
    public var damage: Double
    public var attackInterval: Double
    public var range: Double
    public var speed: Double
    public var coins: Double
    public var firstWave: Int
    public var isBoss: Bool?
    public var groupSize: Int?
    public var ignoresTroops: Bool?
    public var enabled: Bool
}

public struct WaveConfig: Codable, Sendable {
    public var duration: Double
    public var baseCount: Double
    public var countPerWave: Double
    public var bruteFromWave: Int
    public var bruteEvery: Int
    public var shooterFromWave: Int
    public var shooterEvery: Int
    public var bossEvery: Int
    public var bossWaveStreamFactor: Double
    public var bossSpawnDelay: Double
    public var hpGrowth: Double
    public var damageGrowth: Double
    public var coinGrowth: Double
    /// Bosses may scale more slowly than the normal stream, so early bosses
    /// stay a firm gate while late ones remain beatable. Defaults to the
    /// normal growth.
    public var bossHpGrowth: Double?
    public var bossDamageGrowth: Double?
    /// Calling the next wave early costs this many times the coins the
    /// current wave's enemies are worth (default 1).
    public var nextWaveCostFactor: Double?
    /// From this wave on, every enemy (bosses too) grows by the late rates
    /// instead, so even the strongest army falls eventually.
    public var lateWave: Int?
    public var lateHpGrowth: Double?
    public var lateDamageGrowth: Double?
    /// Most enemies on the field at once. Beyond it, a new enemy joins the
    /// rearmost one of its kind, which becomes an elite with their combined
    /// health, damage and coins.
    public var maxEnemiesOnField: Int?
    /// An enemy whose blow is at least this many times a troop's full health
    /// is not stopped by that troop: it strikes it down in passing and walks
    /// on. Nil turns trampling off.
    public var trampleRatio: Double?
}

public struct AbilityDef: Codable, Sendable {
    public var kind: AbilityKind
    public var cooldown: Double
    public var duration: Double
    public var magnitude: Double
    public var radius: Double?
    public var enabled: Bool
}

public struct CostCurve: Codable, Sendable {
    public var base: Double
    public var growth: Double
}

public struct InRunUpgradeDef: Codable, Sendable {
    public var kind: InRunUpgradeKind
    public var effectPerLevel: Double
    public var maxLevel: Int?
    /// Levels needed per effect step (field cap: +1 troop every 2 levels).
    public var levelsPerStep: Int?
}

public struct WorkshopDef: Codable, Sendable {
    public var kind: WorkshopKind
    public var group: WorkshopGroup
    public var effectPerLevel: Double
    public var baseCost: Double
    public var growth: Double
    public var maxLevel: Int
    public var capBonusApplies: Bool
}

public struct Requirement: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable { case none, runs, research, bestWave, workshopAtCap }
    public var type: Kind
    public var value: Int?
    public var research: ResearchKind?

    public init(type: Kind, value: Int? = nil, research: ResearchKind? = nil) {
        self.type = type
        self.value = value
        self.research = research
    }
}

public struct ResearchDef: Codable, Sendable {
    public var kind: ResearchKind
    public var cost: Double
    /// Seconds.
    public var time: Double
    public var costGrowth: Double?
    public var timeGrowth: Double?
    /// Present for repeatable projects. `nil` with growth values means unlimited.
    public var maxLevel: Int?
    public var requirement: Requirement

    public var isRepeatable: Bool { costGrowth != nil || timeGrowth != nil }
}

public struct EconomyConfig: Codable, Sendable {
    public var scrapCoefficient: Double
    public var scrapExponent: Double
    public var battlefieldEnemyMultiplier: Double
    public var battlefieldScrapMultiplier: Double
    public var gemsPerBossKill: Int
    public var bossGemsDailyCap: Int
    public var milestoneEvery: Int
    public var milestoneGemsPerBattlefield: Int
    public var workshopCapBonusPerLevel: Int
}

public struct OfflineConfig: Codable, Sendable {
    public var rateFraction: Double
    public var baseCapHours: Double
    public var capHoursPerLevel: Double
    public var minAwaySeconds: Double
    public var recentRuns: Int
    public var charterMultiplier: Double
}

public struct GemPrices: Codable, Sendable {
    public var secondsPerGem: Double
    public var freeUnderSeconds: Double
    public var secondSlot: Int
    public var thirdSlot: Int
    public var revive: Int
    public var reviveHPFraction: Double
    public var doubleOffline: Int
    public var overclock: Int
    /// Workshop upgrades can be paid with gems: this many gems buy the Scrap
    /// of one run at the player's best wave (default 10).
    public var workshopGemsPerRun: Double?
    /// Gem prices assume at least this best wave, so they don't spike for
    /// brand-new players (default 10).
    public var workshopReferenceWave: Int?
    /// Most gems one workshop level can cost (default 30,000). Prices climb
    /// towards it with the level and reach it at the item's last level.
    public var workshopLevelGemCap: Int?
}

public struct MissionTemplate: Codable, Sendable, Equatable {
    public var id: String
    public var type: MissionType
    public var tier: Int
    public var base: Double
    public var perBestWave: Double?
    public var roundTo: Double?
    public var requires: ResearchKind?
}

public struct MissionConfig: Codable, Sendable {
    public var perDay: Int
    public var rewards: [Int]
    public var allDoneBonus: Int
    public var pool: [MissionTemplate]
}

public struct CalendarReward: Codable, Sendable, Equatable {
    public var scrap: Double
    public var gems: Int
}

public struct SkinDef: Codable, Sendable, Identifiable {
    public var id: String
    public var price: Int
    public var exclusive: String?
    /// Fill colours for pikeman/archer/shield (then reused for later troops), as #RRGGBB.
    public var palette: [String]
    public var outline: Bool
    public var trail: Bool
    public var bastion: Int
}

public struct ProductDef: Codable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable { case consumable, nonConsumable }
    public var id: String
    public var type: Kind
    public var gems: Int?
    public var scrap: Double?
    public var skin: String?
    public var charter: Bool?
}

public struct BattlefieldDef: Codable, Sendable, Identifiable {
    public var number: Int
    public var id: String
    public var unlockWave: Int
    public var extraEnemy: EnemyKind?
    public var enabled: Bool
}

public struct OfferConfig: Codable, Sendable {
    public var starterPackAfterRuns: Int
}

/// Permanent upgrades bought with Aether, which only Ascension gives.
public enum AetherKind: String, Codable, CaseIterable, Sendable, Hashable {
    /// More Essence from every run.
    case essence
    /// Troops deal more damage and have more health.
    case army
    /// More Citadel health and crystal damage.
    case citadel
    /// Arcanum research finishes faster.
    case research
}

public struct AetherUpgradeDef: Codable, Sendable {
    public var kind: AetherKind
    public var effectPerLevel: Double
    public var baseCost: Double
    public var growth: Double
}

/// Ascension: from `unlockWave` on, the player may start over (waves, Forge,
/// Essence and research) for Aether, which buys permanent upgrades.
public struct AscensionConfig: Codable, Sendable {
    public var unlockWave: Int
    /// Aether for reaching the unlock wave; it grows with
    /// (wave / unlockWave) ^ exponent.
    public var aetherBase: Double
    public var aetherExponent: Double
    public var upgrades: [AetherUpgradeDef]
}

// MARK: - Balance

/// Every tunable number in the game. Loaded from the bundled `balance.json`,
/// optionally replaced by a validated remote copy (see `BalanceLoader`).
public struct Balance: Codable, Sendable {
    public static let supportedSchema = 1

    public var schema: Int
    public var version: Int
    public var lane: LaneConfig
    public var bastion: BastionConfig
    public var troops: [TroopDef]
    public var enemies: [EnemyDef]
    public var waves: WaveConfig
    public var abilities: [AbilityDef]
    public var inRunCost: CostCurve
    public var inRunUpgrades: [InRunUpgradeDef]
    public var workshop: [WorkshopDef]
    public var research: [ResearchDef]
    public var economy: EconomyConfig
    public var offline: OfflineConfig
    public var gemPrices: GemPrices
    public var missions: MissionConfig
    public var loginCalendar: [CalendarReward]
    public var skins: [SkinDef]
    public var products: [ProductDef]
    public var battlefields: [BattlefieldDef]
    public var offers: OfferConfig
    /// Optional so balance files from before Ascension still load.
    public var ascension: AscensionConfig?

    public func troopDef(_ kind: TroopKind) -> TroopDef {
        troops.first { $0.kind == kind }!
    }

    public func enemyDef(_ kind: EnemyKind) -> EnemyDef {
        enemies.first { $0.kind == kind }!
    }

    public func abilityDef(_ kind: AbilityKind) -> AbilityDef {
        abilities.first { $0.kind == kind }!
    }

    public func inRunDef(_ kind: InRunUpgradeKind) -> InRunUpgradeDef {
        inRunUpgrades.first { $0.kind == kind }!
    }

    public func workshopDef(_ kind: WorkshopKind) -> WorkshopDef {
        workshop.first { $0.kind == kind }!
    }

    public func researchDef(_ kind: ResearchKind) -> ResearchDef {
        research.first { $0.kind == kind }!
    }

    public func productDef(_ id: String) -> ProductDef? {
        products.first { $0.id == id }
    }

    public func skinDef(_ id: String) -> SkinDef? {
        skins.first { $0.id == id }
    }

    public func battlefieldDef(_ number: Int) -> BattlefieldDef? {
        battlefields.first { $0.number == number }
    }

    /// Checks that every identifier the game relies on is present and that the
    /// numbers are in sane ranges. A remote file that fails this is ignored.
    public func validate() throws {
        func require(_ condition: Bool, _ message: String) throws {
            if !condition { throw BalanceError.invalid(message) }
        }
        try require(schema == Balance.supportedSchema, "unsupported schema \(schema)")
        for kind in TroopKind.allCases {
            try require(troops.contains { $0.kind == kind }, "missing troop \(kind)")
        }
        for kind in EnemyKind.allCases {
            try require(enemies.contains { $0.kind == kind }, "missing enemy \(kind)")
        }
        for kind in AbilityKind.allCases {
            try require(abilities.contains { $0.kind == kind }, "missing ability \(kind)")
        }
        for kind in InRunUpgradeKind.allCases {
            try require(inRunUpgrades.contains { $0.kind == kind }, "missing in-run upgrade \(kind)")
        }
        for kind in WorkshopKind.allCases {
            try require(workshop.contains { $0.kind == kind }, "missing workshop upgrade \(kind)")
        }
        for kind in ResearchKind.allCases {
            try require(research.contains { $0.kind == kind }, "missing research \(kind)")
        }
        try require(lane.ticksPerSecond >= 10 && lane.ticksPerSecond <= 120, "ticksPerSecond out of range")
        try require(lane.length > 100, "lane too short")
        try require(waves.duration > 1, "wave duration too short")
        try require(troops.allSatisfy { $0.hp > 0 && $0.attackInterval > 0 && $0.spawnInterval > 0 }, "troop stats must be positive")
        try require(enemies.allSatisfy { $0.hp > 0 && $0.attackInterval > 0 }, "enemy stats must be positive")
        try require(missions.rewards.count >= missions.perDay, "mission rewards missing")
        try require(missions.perDay >= 1 && missions.perDay <= 5, "missions per day out of range")
        try require(!loginCalendar.isEmpty, "login calendar empty")
        try require(skins.contains { $0.id == SkinDef.defaultID }, "default skin missing")
        try require(battlefieldDef(1) != nil, "battlefield 1 missing")
        if let ascension {
            try require(ascension.unlockWave >= 10 && ascension.aetherBase > 0, "ascension values out of range")
            for kind in AetherKind.allCases {
                try require(ascension.upgrades.contains { $0.kind == kind && $0.growth > 1 && $0.baseCost > 0 },
                            "missing aether upgrade \(kind)")
            }
        }
    }

    public func aetherDef(_ kind: AetherKind) -> AetherUpgradeDef? {
        ascension?.upgrades.first { $0.kind == kind }
    }
}

public extension SkinDef {
    static let defaultID = "standard"
}

public enum BalanceError: Error, CustomStringConvertible {
    case invalid(String)
    case missingResource

    public var description: String {
        switch self {
        case .invalid(let message): return "Invalid balance: \(message)"
        case .missingResource: return "balance.json not found in bundle"
        }
    }
}

public enum BalanceLoader {
    /// The balance file that ships inside the app.
    public static func bundled() -> Balance {
        guard let url = Bundle.module.url(forResource: "balance", withExtension: "json"),
              let data = try? Data(contentsOf: url) else {
            fatalError(BalanceError.missingResource.description)
        }
        do {
            return try decode(data)
        } catch {
            fatalError("Bundled balance.json is invalid: \(error)")
        }
    }

    public static func decode(_ data: Data) throws -> Balance {
        let balance = try JSONDecoder().decode(Balance.self, from: data)
        try balance.validate()
        return balance
    }

    /// Returns the remote balance only when it parses, validates and is at
    /// least as new as the bundled one. Anything else falls back to `bundled`.
    public static func choose(bundled: Balance, remoteData: Data?) -> Balance {
        guard let remoteData, let remote = try? decode(remoteData) else { return bundled }
        return remote.version >= bundled.version ? remote : bundled
    }
}
