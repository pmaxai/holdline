import Foundation

public enum Side: UInt8, Sendable {
    case player, enemy
}

public enum UnitType: Hashable, Sendable {
    case troop(TroopKind)
    case enemy(EnemyKind)
}

/// Permanent bonuses from the workshop, as fractions or flat amounts.
public struct WorkshopBonuses: Codable, Sendable, Equatable {
    public var troopDamage = 0.0
    public var attackSpeed = 0.0
    public var archerRange = 0.0
    public var critChance = 0.0
    public var turretDamage = 0.0
    public var troopHP = 0.0
    public var bastionHP = 0.0
    public var bastionRegen = 0.0
    public var shieldBlock = 0.0
    public var fieldCap = 0
    public var coinsPerKill = 0.0
    public var scrapPerRun = 0.0
    public var startingCoins = 0.0
    public var offlineRate = 0.0
    public var bossBounty = 0.0
    /// Ascension bonuses: troop damage and health, Citadel health and crystal
    /// damage, each multiplied by (1 + value).
    public var armyPower = 0.0
    public var citadelPower = 0.0

    public init() {}
}

/// Everything a run needs from permanent progress.
public struct RunSetup: Sendable {
    public var seed: UInt64
    public var battlefield: Int
    public var troops: Set<TroopKind>
    public var abilities: Set<AbilityKind>
    public var autoCast: Bool
    public var workshop: WorkshopBonuses
    public var startWave: Int

    public init(
        seed: UInt64 = 1,
        battlefield: Int = 1,
        troops: Set<TroopKind> = [.pikeman],
        abilities: Set<AbilityKind> = [],
        autoCast: Bool = false,
        workshop: WorkshopBonuses = WorkshopBonuses(),
        startWave: Int = 1
    ) {
        self.seed = seed
        self.battlefield = battlefield
        self.troops = troops
        self.abilities = abilities
        self.autoCast = autoCast
        self.workshop = workshop
        self.startWave = max(1, startWave)
    }
}

public enum RunState: Sendable, Equatable {
    /// Battle in progress.
    case running
    /// Bastion reached 0 HP. The player may revive once, or end the run.
    case defeated
    /// Run is over; read `result`.
    case finished
}

public struct RunStats: Codable, Sendable, Equatable {
    public var kills = 0
    public var bossKills = 0
    public var coinsEarned = 0.0
    public var troopsSpawned = 0
    public var troopsLost = 0
    public var rallyUses = 0
    public var barrageUses = 0
    public var holdFastUses = 0
    public var upgradesBought = 0
    public var turretKills = 0
    public var damageDealt = 0.0

    public var abilityUses: Int { rallyUses + barrageUses + holdFastUses }

    public init() {}
}

public struct RunResult: Codable, Sendable, Equatable {
    public var wave: Int
    public var battlefield: Int
    public var simSeconds: Double
    public var realSeconds: Double
    public var retreated: Bool
    public var stats: RunStats

    public init(wave: Int, battlefield: Int, simSeconds: Double, realSeconds: Double, retreated: Bool, stats: RunStats) {
        self.wave = wave
        self.battlefield = battlefield
        self.simSeconds = simSeconds
        self.realSeconds = realSeconds
        self.retreated = retreated
        self.stats = stats
    }
}

/// Things that happened during a tick, for effects, sound and haptics.
public enum SimEvent: Sendable {
    case spawned(id: Int, type: UnitType)
    case attack(from: Int, to: Int, ranged: Bool)
    case damaged(id: Int, amount: Double, crit: Bool)
    case blocked(id: Int)
    case died(id: Int, type: UnitType, pos: Double, lateral: Double, coins: Double)
    case turretShot(target: Int)
    case bastionHit(amount: Double)
    case waveStarted(wave: Int, boss: Bool)
    case bossSpawned(id: Int)
    case abilityCast(AbilityKind, pos: Double?)
    case barrageHit(pos: Double, radius: Double)
    case upgradeBought(InRunUpgradeKind)
    case defeated
    case revived
}

public struct SimUnit: Sendable {
    public internal(set) var id: Int
    public internal(set) var type: UnitType
    public internal(set) var side: Side
    public internal(set) var pos: Double
    /// −1…1 sideways offset, for drawing only.
    public internal(set) var lateral: Double
    public internal(set) var hp: Double
    public internal(set) var maxHP: Double
    public internal(set) var range: Double
    public internal(set) var alive: Bool
    public internal(set) var isBoss: Bool
    public internal(set) var attacking: Bool
    public internal(set) var lastHitTick: Int

    var damage: Double
    var attackInterval: Double
    var speed: Double
    var cooldown: Double
    var firstHitPending: Bool
    var firstHitMultiplier: Double
    var splashRadius: Double
    var coins: Double
    var ignoresTroops: Bool
    /// The unit this one is attacking right now (−1 when none), for drawing.
    public internal(set) var targetID: Int = -1
    /// How many enemies joined this one because the field was full.
    public internal(set) var merges: Int = 0
}
