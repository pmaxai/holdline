import Foundation

/// The scaling formulas from the design document, in one place.
///
///     Enemy HP        = HP0 × 1.07^(w−1) × 4^(t−1)
///     Enemy damage    = D0  × 1.05^(w−1) × 4^(t−1)
///     Coins per kill  = C0  × 1.04^(w−1) × (1 + coin bonus)
///     Scrap per run   = ⌊3 × w_max^1.4⌋ × 3^(t−1) × (1 + Scrap bonus)
///     In-run cost     = 10 × 1.25^n
///     Workshop cost   = base × growth^L
///     Repeatable time = T0 × 1.35^L
public enum Formulas {
    /// Rounds down, ignoring floating-point noise (400 × 1.4² is 784, not 783.999…).
    static func floorSafe(_ value: Double) -> Double {
        (value * (1 + 1e-12) + 1e-9).rounded(.down)
    }

    public static func enemyHP(_ def: EnemyDef, wave: Int, battlefield: Int, balance: Balance) -> Double {
        let growth = (def.isBoss == true ? balance.waves.bossHpGrowth : nil) ?? balance.waves.hpGrowth
        return def.hp * grown(growth, late: balance.waves.lateHpGrowth, wave: wave, balance: balance)
            * pow(balance.economy.battlefieldEnemyMultiplier, Double(battlefield - 1))
    }

    public static func enemyDamage(_ def: EnemyDef, wave: Int, battlefield: Int, balance: Balance) -> Double {
        let growth = (def.isBoss == true ? balance.waves.bossDamageGrowth : nil) ?? balance.waves.damageGrowth
        return def.damage * grown(growth, late: balance.waves.lateDamageGrowth, wave: wave, balance: balance)
            * pow(balance.economy.battlefieldEnemyMultiplier, Double(battlefield - 1))
    }

    /// Growth from wave 1 to `wave`: the normal rate up to the late wave, the
    /// late rate after it.
    static func grown(_ growth: Double, late: Double?, wave: Int, balance: Balance) -> Double {
        guard let late, let lateWave = balance.waves.lateWave, wave > lateWave else {
            return pow(growth, Double(wave - 1))
        }
        return pow(growth, Double(lateWave - 1)) * pow(max(growth, late), Double(wave - lateWave))
    }

    /// Coins before the player's coin bonuses.
    public static func enemyCoins(_ def: EnemyDef, wave: Int, balance: Balance) -> Double {
        def.coins * pow(balance.waves.coinGrowth, Double(wave - 1))
    }

    /// Scrap paid at the end of a run that reached `wave`.
    public static func scrapForRun(wave: Int, battlefield: Int, scrapBonus: Double, balance: Balance) -> Double {
        guard wave > 0 else { return 0 }
        let base = floorSafe(balance.economy.scrapCoefficient * pow(Double(wave), balance.economy.scrapExponent))
        let field = pow(balance.economy.battlefieldScrapMultiplier, Double(battlefield - 1))
        return floorSafe(base * field * (1 + scrapBonus))
    }

    /// Aether for ascending after reaching `wave`.
    public static func aether(forWave wave: Int, config: AscensionConfig) -> Int {
        guard wave >= config.unlockWave else { return 0 }
        let ratio = Double(wave) / Double(config.unlockWave)
        return Int((config.aetherBase * pow(ratio, config.aetherExponent)).rounded(.down))
    }

    /// Coins for in-run upgrade level `level` (0-based: the first purchase is level 0).
    public static func inRunCost(level: Int, balance: Balance) -> Double {
        floorSafe(balance.inRunCost.base * pow(balance.inRunCost.growth, Double(level)))
    }

    /// Scrap for workshop level `level` (0-based).
    public static func workshopCost(_ def: WorkshopDef, level: Int) -> Double {
        floorSafe(def.baseCost * pow(def.growth, Double(level)))
    }

    public static func researchCost(_ def: ResearchDef, level: Int) -> Double {
        floorSafe(def.cost * pow(def.costGrowth ?? 1, Double(level)))
    }

    public static func researchTime(_ def: ResearchDef, level: Int) -> Double {
        floorSafe(def.time * pow(def.timeGrowth ?? 1, Double(level)))
    }

    public static func enemiesInWave(_ wave: Int, balance: Balance) -> Int {
        Int((balance.waves.baseCount + balance.waves.countPerWave * Double(wave)).rounded(.down))
    }

    public static func isBossWave(_ wave: Int, balance: Balance) -> Bool {
        balance.waves.bossEvery > 0 && wave % balance.waves.bossEvery == 0
    }

    /// The order enemies arrive in during `wave` (boss excluded).
    public static func waveComposition(_ wave: Int, battlefield: Int, balance: Balance) -> [EnemyKind] {
        var count = enemiesInWave(wave, balance: balance)
        if isBossWave(wave, balance: balance) {
            count = Int((Double(count) * balance.waves.bossWaveStreamFactor).rounded(.down))
        }
        let config = balance.waves
        let extra = balance.battlefieldDef(battlefield)?.extraEnemy
        var kinds: [EnemyKind] = []
        guard count > 0 else { return kinds }
        kinds.reserveCapacity(count)
        for slot in 1...count {
            if config.shooterFromWave > 0, wave >= config.shooterFromWave, slot % config.shooterEvery == 0 {
                kinds.append(.shooter)
            } else if config.bruteFromWave > 0, wave >= config.bruteFromWave, slot % config.bruteEvery == 0 {
                kinds.append(.brute)
            } else if let extra, wave >= balance.enemyDef(extra).firstWave, slot % 5 == 0 {
                kinds.append(extra)
            } else {
                kinds.append(.drone)
            }
        }
        return kinds
    }

    /// Coins to call the next wave while `wave` is still running: what the
    /// wave's enemies are worth before bonuses, times the cost factor.
    public static func nextWaveCost(wave: Int, battlefield: Int, balance: Balance) -> Double {
        let worth = waveComposition(wave, battlefield: battlefield, balance: balance)
            .reduce(0) { $0 + enemyCoins(balance.enemyDef($1), wave: wave, balance: balance) }
        let factor = balance.waves.nextWaveCostFactor ?? 1
        return max(1, (worth * factor).rounded(.up))
    }

    /// Gems to finish a research job now: 1 gem per 3 minutes left, free under 1 minute.
    public static func speedUpGems(secondsLeft: Double, balance: Balance) -> Int {
        if secondsLeft <= balance.gemPrices.freeUnderSeconds { return 0 }
        return Int((secondsLeft / balance.gemPrices.secondsPerGem).rounded(.up))
    }
}
