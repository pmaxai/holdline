import Foundation
import HoldlineCore

// Display names and descriptions for everything defined in balance.json.
// The strings live in Localizable.xcstrings (English and German).

extension TroopKind {
    var name: LocalizedStringResource {
        switch self {
        case .pikeman: return "Spearwarden"
        case .archer: return "Archer"
        case .shield: return "Shieldbearer"
        case .lancer: return "Lancer"
        case .sapper: return "Runecaster"
        }
    }

    var role: LocalizedStringResource {
        switch self {
        case .pikeman: return "Cheap melee"
        case .archer: return "Ranged support"
        case .shield: return "Tank that holds the line"
        case .lancer: return "Fast charger, double damage on its first hit"
        case .sapper: return "Area damage"
        }
    }

    var unlockHint: LocalizedStringResource {
        switch self {
        case .pikeman: return "Available from the start"
        case .archer: return "Research Unlock Archers in the Arcanum"
        case .shield: return "Research Unlock Shieldbearers in the Arcanum (needs wave 10)"
        case .lancer: return "Coming in a later update"
        case .sapper: return "Coming in a later update"
        }
    }
}

extension EnemyKind {
    var name: LocalizedStringResource {
        switch self {
        case .drone: return "Wisp"
        case .brute: return "Golem"
        case .shooter: return "Hexer"
        case .monolith: return "Colossus"
        case .swarm: return "Shades"
        case .breaker: return "Ravager"
        }
    }
}

extension AbilityKind {
    var name: LocalizedStringResource {
        switch self {
        case .rally: return "Rally"
        case .barrage: return "Starfall"
        case .holdFast: return "Hold Fast"
        }
    }

    var symbol: String {
        switch self {
        case .rally: return "flag.fill"
        case .barrage: return "sparkles"
        case .holdFast: return "shield.lefthalf.filled"
        }
    }
}

extension InRunUpgradeKind {
    var name: LocalizedStringResource {
        switch self {
        case .troopDamage: return "Troop damage"
        case .troopHP: return "Troop HP"
        case .spawnSpeed: return "Spawn speed"
        case .fieldCap: return "Field cap"
        case .bastionHP: return "Citadel HP"
        case .bastionRegen: return "Regeneration"
        case .turretDamage: return "Crystal damage"
        case .coinBonus: return "Coin bonus"
        }
    }

    var symbol: String {
        switch self {
        case .troopDamage: return "bolt.fill"
        case .troopHP: return "heart.fill"
        case .spawnSpeed: return "hare.fill"
        case .fieldCap: return "person.3.fill"
        case .bastionHP: return "building.columns.fill"
        case .bastionRegen: return "cross.case.fill"
        case .turretDamage: return "sparkle"
        case .coinBonus: return "circle.circle.fill"
        }
    }

    func effectText(perLevel: Double) -> String {
        switch self {
        case .fieldCap: return String(localized: "+1 troop every 2 levels")
        case .bastionRegen: return String(localized: "+\(formatDecimal(perLevel)) HP/s")
        default: return "+\(formatPercent(perLevel))"
        }
    }
}

extension WorkshopKind {
    var name: LocalizedStringResource {
        switch self {
        case .troopDamage: return "Troop damage"
        case .attackSpeed: return "Troop attack speed"
        case .archerRange: return "Archer range"
        case .critChance: return "Critical chance"
        case .turretDamage: return "Crystal damage"
        case .troopHP: return "Troop HP"
        case .bastionHP: return "Citadel HP"
        case .bastionRegen: return "Citadel regeneration"
        case .shieldBlock: return "Shieldbearer block chance"
        case .fieldCap: return "Field cap"
        case .coinsPerKill: return "Coins per kill"
        case .scrapPerRun: return "Essence per run"
        case .startingCoins: return "Starting coins"
        case .offlineRate: return "Offline Essence rate"
        case .bossBounty: return "Boss bounty"
        }
    }

    var symbol: String {
        switch self {
        case .troopDamage: return "bolt.fill"
        case .attackSpeed: return "speedometer"
        case .archerRange: return "scope"
        case .critChance: return "sparkles"
        case .turretDamage: return "sparkle"
        case .troopHP: return "heart.fill"
        case .bastionHP: return "building.columns.fill"
        case .bastionRegen: return "cross.case.fill"
        case .shieldBlock: return "shield.fill"
        case .fieldCap: return "person.3.fill"
        case .coinsPerKill: return "circle.circle.fill"
        case .scrapPerRun: return "drop.fill"
        case .startingCoins: return "banknote.fill"
        case .offlineRate: return "moon.zzz.fill"
        case .bossBounty: return "crown.fill"
        }
    }

    /// "+3%" or "+0.3 HP/s" or "+10 coins" for one level.
    func effectText(_ value: Double) -> String {
        switch self {
        case .bastionRegen: return String(localized: "+\(formatDecimal(value)) HP/s")
        case .fieldCap: return String(localized: "+\(Int(value)) troops")
        case .startingCoins: return String(localized: "+\(Int(value)) coins")
        case .critChance: return String(localized: "+\(formatPercent(value)) (2× damage)")
        case .bossBounty: return String(localized: "+\(formatPercent(value)) coins from bosses")
        default: return "+\(formatPercent(value))"
        }
    }
}

extension WorkshopGroup {
    var name: LocalizedStringResource {
        switch self {
        case .attack: return "Attack"
        case .defense: return "Defense"
        case .economy: return "Economy"
        }
    }
}

extension ResearchKind {
    var name: LocalizedStringResource {
        switch self {
        case .unlockArchers: return "Unlock Archers"
        case .rally: return "Rally ability"
        case .unlockShields: return "Unlock Shieldbearers"
        case .barrage: return "Starfall ability"
        case .gameSpeed2x: return "Game speed 2×"
        case .autoCast: return "Auto-cast abilities"
        case .offlinePatrol: return "Longer offline patrol"
        case .workshopCaps: return "Forge caps +10"
        }
    }

    var detail: LocalizedStringResource {
        switch self {
        case .unlockArchers: return "Ranged troops that shoot over your line."
        case .rally: return "All troops attack 50% faster for 8 seconds."
        case .unlockShields: return "Sturdy tanks that hold the line."
        case .barrage: return "100 damage where you tap. Scales with troop damage."
        case .gameSpeed2x: return "Play battles at double speed."
        case .autoCast: return "Abilities fire on their own while you idle."
        case .offlinePatrol: return "Your army earns Essence 1 hour longer while you're away."
        case .workshopCaps: return "Raises the level cap of forge upgrades by 10."
        }
    }

    var symbol: String {
        switch self {
        case .unlockArchers: return "figure.archery"
        case .rally: return "flag.fill"
        case .unlockShields: return "shield.fill"
        case .barrage: return "sparkles"
        case .gameSpeed2x: return "forward.fill"
        case .autoCast: return "wand.and.stars"
        case .offlinePatrol: return "moon.stars.fill"
        case .workshopCaps: return "arrow.up.to.line"
        }
    }
}

extension MissionType {
    func title(target: Double) -> String {
        let n = Int(target)
        switch self {
        case .playRuns: return String(localized: "Play \(n) runs")
        case .defeatEnemies: return String(localized: "Defeat \(n) enemies")
        case .buyInRunUpgrades: return String(localized: "Buy \(n) in-run upgrades")
        case .earnCoins: return String(localized: "Earn \(n) coins")
        case .spawnTroops: return String(localized: "Field \(n) troops")
        case .collectOffline: return String(localized: "Collect offline Essence")
        case .startResearch: return String(localized: "Start a research project")
        case .reachWave: return String(localized: "Reach wave \(n)")
        case .useRally: return String(localized: "Use Rally \(n) times")
        case .useBarrage: return String(localized: "Use Starfall \(n) times")
        case .spendScrap: return String(localized: "Spend \(n) Essence in the forge")
        case .buyWorkshopLevels: return String(localized: "Buy \(n) forge levels")
        case .battleMinutes: return String(localized: "Battle for \(n) minutes")
        case .defeatBosses: return String(localized: "Defeat \(n) bosses")
        case .useAbilities: return String(localized: "Use abilities \(n) times")
        case .earnScrap: return String(localized: "Earn \(n) Essence from runs")
        }
    }
}

enum SkinNames {
    static func name(_ id: String) -> String {
        switch id {
        case "standard": return String(localized: "Standard")
        case "vanguard": return String(localized: "Vanguard")
        case "glacier": return String(localized: "Glacier")
        case "verdant": return String(localized: "Verdant")
        case "royal": return String(localized: "Royal")
        case "wireframe": return String(localized: "Wireframe")
        case "comet": return String(localized: "Comet")
        default: return id.capitalized
        }
    }
}

func formatPercent(_ fraction: Double) -> String {
    let percent = fraction * 100
    if abs(percent - percent.rounded()) < 0.001 { return "\(Int(percent.rounded()))%" }
    return "\(formatDecimal(percent))%"
}

func formatDecimal(_ value: Double) -> String {
    let rounded = (value * 10).rounded() / 10
    if abs(rounded - rounded.rounded()) < 0.001 { return String(Int(rounded.rounded())) }
    return String(format: "%.1f", rounded)
}

extension AetherKind {
    var name: LocalizedStringResource {
        switch self {
        case .essence: return "Essence flow"
        case .army: return "Army might"
        case .citadel: return "Citadel strength"
        case .research: return "Arcane study"
        }
    }

    var symbol: String {
        switch self {
        case .essence: return "drop.fill"
        case .army: return "flame.fill"
        case .citadel: return "building.columns.fill"
        case .research: return "book.closed.fill"
        }
    }

    /// What an effect of this size does, e.g. "+15% Essence".
    func effect(_ value: Double) -> String {
        switch self {
        case .essence: return String(localized: "+\(formatPercent(value)) Essence")
        case .army: return String(localized: "+\(formatPercent(value)) troop damage and health")
        case .citadel: return String(localized: "+\(formatPercent(value)) Citadel health and crystal damage")
        case .research: return String(localized: "+\(formatPercent(value)) research speed")
        }
    }
}
