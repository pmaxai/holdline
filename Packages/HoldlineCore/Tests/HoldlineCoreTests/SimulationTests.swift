import XCTest
@testable import HoldlineCore

final class SimulationTests: XCTestCase {
    let balance = BalanceLoader.bundled()

    private func play(_ setup: RunSetup, maxSeconds: Double = 3600, balance: Balance? = nil) -> BattleSimulation {
        let balance = balance ?? self.balance
        let sim = BattleSimulation(balance: balance, setup: setup)
        sim.emitsDetailedEvents = false
        let maxTicks = Int(maxSeconds * Double(balance.lane.ticksPerSecond))
        var ticks = 0
        while sim.state == .running && ticks < maxTicks {
            sim.step()
            sim.discardEvents()
            ticks += 1
            for kind in InRunUpgradeKind.allCases where sim.canBuy(kind) { sim.buy(kind) }
        }
        return sim
    }

    func testSameSeedSameResult() {
        let setup = RunSetup(seed: 42, troops: [.pikeman, .archer], workshop: WorkshopBonuses())
        let first = play(setup)
        let second = play(setup)
        XCTAssertEqual(first.result, second.result)
        XCTAssertEqual(first.bastionHP, second.bastionHP)
    }

    func testFreshRunEventuallyFalls() {
        let sim = play(RunSetup(seed: 1))
        XCTAssertEqual(sim.state, .defeated)
        XCTAssertGreaterThanOrEqual(sim.wave, 3, "a fresh army should hold a few waves")
        XCTAssertLessThan(sim.wave, 30, "a fresh army should not hold forever")
        XCTAssertGreaterThan(sim.stats.kills, 0)
    }

    func testTroopsSpawnUpToFieldCap() {
        let sim = BattleSimulation(balance: balance, setup: RunSetup(seed: 3))
        // Pikemen every 3 s; no enemies reach them in the first seconds.
        for _ in 0..<(30 * 4) { sim.step() }
        XCTAssertGreaterThanOrEqual(sim.aliveTroops, 1)
        XCTAssertLessThanOrEqual(sim.aliveTroops, sim.fieldCap)
    }

    func testFieldCapUpgradeEveryTwoLevels() {
        let sim = BattleSimulation(balance: balance, setup: RunSetup(seed: 3, workshop: {
            var bonuses = WorkshopBonuses()
            bonuses.startingCoins = 1_000
            return bonuses
        }()))
        XCTAssertEqual(sim.fieldCap, 12)
        sim.buy(.fieldCap)
        XCTAssertEqual(sim.fieldCap, 12)
        sim.buy(.fieldCap)
        XCTAssertEqual(sim.fieldCap, 13)
    }

    func testFieldCapHasNoLimit() {
        XCTAssertNil(balance.inRunDef(.fieldCap).maxLevel)
        var bonuses = WorkshopBonuses()
        bonuses.fieldCap = 25
        bonuses.startingCoins = 1_000_000_000
        let sim = BattleSimulation(balance: balance, setup: RunSetup(seed: 3, workshop: bonuses))
        for _ in 0..<60 { sim.buy(.fieldCap) }
        // 12 on the lane + 25 from the Forge + 30 bought in the battle.
        XCTAssertEqual(sim.fieldCap, 67)
    }

    func testTroopsSpreadTheirFire() {
        var bonuses = WorkshopBonuses()
        bonuses.fieldCap = 10
        let sim = BattleSimulation(balance: balance, setup: RunSetup(seed: 5, troops: [.pikeman, .archer], workshop: bonuses, startWave: 8))
        sim.emitsDetailedEvents = false
        var mostTargets = 0
        for _ in 0..<(30 * 90) where sim.state == .running {
            sim.step()
            sim.discardEvents()
            let targets = Set(sim.units.filter { $0.alive && $0.side == .player && $0.attacking }.map(\.targetID))
            XCTAssertFalse(targets.contains(-1), "an attacking troop always knows its target")
            mostTargets = max(mostTargets, targets.count)
        }
        XCTAssertGreaterThanOrEqual(mostTargets, 3, "troops should not all shoot the same enemy")
    }

    func testEnemiesSpreadTheirAttacks() {
        // Sturdy troops and an unbreakable Citadel keep the fight going.
        var bonuses = WorkshopBonuses()
        bonuses.fieldCap = 20
        bonuses.troopHP = 20
        var tuned = balance
        tuned.bastion.hp = 1e15
        let sim = BattleSimulation(balance: tuned, setup: RunSetup(seed: 9, troops: [.pikeman, .shield], workshop: bonuses, startWave: 20))
        sim.emitsDetailedEvents = false
        var mostTargets = 0
        for _ in 0..<(30 * 120) where sim.state == .running {
            sim.step()
            sim.discardEvents()
            let targets = Set(sim.units.filter { $0.alive && $0.side == .enemy && $0.attacking && $0.targetID >= 0 }.map(\.targetID))
            mostTargets = max(mostTargets, targets.count)
        }
        XCTAssertGreaterThanOrEqual(mostTargets, 3, "a crowd should attack several troops, not one")
    }

    func testFieldLimitMergesEnemiesIntoElites() throws {
        let limit = try XCTUnwrap(balance.waves.maxEnemiesOnField)
        // An unbreakable Citadel and a lone pikeman at wave 90: enemies pile
        // up far beyond the limit.
        var tuned = balance
        tuned.bastion.hp = 1e15
        let sim = BattleSimulation(balance: tuned, setup: RunSetup(seed: 4, troops: [.pikeman], startWave: 90))
        sim.emitsDetailedEvents = false
        var peak = 0
        var elites = 0
        for _ in 0..<(30 * 600) where sim.state == .running {
            sim.step()
            sim.discardEvents()
            peak = max(peak, sim.aliveEnemies)
            elites = max(elites, sim.units.filter { $0.alive && $0.merges > 0 }.count)
        }
        XCTAssertLessThanOrEqual(peak, limit + 10)
        XCTAssertGreaterThan(elites, 0)
    }

    func testOverwhelmingEnemiesTrampleTroops() throws {
        _ = try XCTUnwrap(balance.waves.trampleRatio)
        // At wave 400 every enemy's blow dwarfs a fresh troop's health, so
        // the line cannot hold and the Citadel falls quickly.
        let sim = BattleSimulation(balance: balance, setup: RunSetup(seed: 2, troops: [.pikeman, .shield], startWave: 400))
        sim.emitsDetailedEvents = false
        for _ in 0..<(30 * 300) where sim.state == .running {
            sim.step()
            sim.discardEvents()
        }
        XCTAssertEqual(sim.state, .defeated)
    }

    func testEnemiesGrowFasterAfterTheLateWave() throws {
        let lateWave = try XCTUnwrap(balance.waves.lateWave)
        let late = try XCTUnwrap(balance.waves.lateHpGrowth)
        let drone = balance.enemyDef(.drone)
        let atLate = Formulas.enemyHP(drone, wave: lateWave, battlefield: 1, balance: balance)
        let after = Formulas.enemyHP(drone, wave: lateWave + 10, battlefield: 1, balance: balance)
        XCTAssertEqual(after / atLate, pow(late, 10), accuracy: 1e-6)
        let before = Formulas.enemyHP(drone, wave: lateWave - 10, battlefield: 1, balance: balance)
        XCTAssertEqual(atLate / before, pow(balance.waves.hpGrowth, 10), accuracy: 1e-6)
    }

    func testCitadelWardBuysTime() {
        var plain = balance
        plain.bastion.wardRangeValue = nil
        plain.bastion.turretTargetsValue = nil
        plain.bastion.damageTakenValue = nil
        plain.bastion.wardSpawnSpeedValue = nil
        XCTAssertGreaterThan(balance.bastion.wardRange, 0)
        XCTAssertGreaterThan(balance.bastion.turretTargets, 1)
        XCTAssertLessThan(balance.bastion.damageTaken, 1)
        var warded: [Double] = []
        var unwarded: [Double] = []
        for seed in UInt64(1)...4 {
            let setup = RunSetup(seed: seed, troops: [.pikeman, .archer])
            warded.append(play(setup, balance: balance).time)
            unwarded.append(play(setup, balance: plain).time)
        }
        XCTAssertGreaterThan(warded.reduce(0, +), unwarded.reduce(0, +), "the ward should keep the Citadel standing longer")
    }

    func testUpgradeCostsCoins() {
        var bonuses = WorkshopBonuses()
        bonuses.startingCoins = 25
        let sim = BattleSimulation(balance: balance, setup: RunSetup(seed: 1, workshop: bonuses))
        XCTAssertTrue(sim.buy(.troopDamage))
        XCTAssertEqual(sim.coins, 15, accuracy: 0.0001)
        XCTAssertTrue(sim.buy(.troopDamage))
        XCTAssertEqual(sim.coins, 3, accuracy: 0.0001)
        XCTAssertFalse(sim.buy(.troopDamage))
        XCTAssertEqual(sim.level(.troopDamage), 2)
    }

    func testBastionHPUpgradeRaisesCurrentHP() {
        var bonuses = WorkshopBonuses()
        bonuses.startingCoins = 10
        let sim = BattleSimulation(balance: balance, setup: RunSetup(seed: 1, workshop: bonuses))
        XCTAssertEqual(sim.bastionMaxHP, 500, accuracy: 0.001)
        sim.buy(.bastionHP)
        XCTAssertEqual(sim.bastionMaxHP, 525, accuracy: 0.001)
        XCTAssertEqual(sim.bastionHP, 525, accuracy: 0.001)
    }

    func testAbilitiesRespectUnlocksAndCooldowns() {
        let locked = BattleSimulation(balance: balance, setup: RunSetup(seed: 1))
        XCTAssertFalse(locked.cast(.rally))

        let sim = BattleSimulation(balance: balance, setup: RunSetup(seed: 1, abilities: [.rally, .barrage]))
        XCTAssertTrue(sim.cast(.rally))
        XCTAssertTrue(sim.isActive(.rally))
        XCTAssertFalse(sim.cast(.rally))
        XCTAssertEqual(sim.cooldownRemaining(.rally), 60, accuracy: 0.001)
        sim.advance(seconds: 9)
        XCTAssertFalse(sim.isActive(.rally))
        XCTAssertTrue(sim.cast(.barrage, at: 900))
    }

    func testBarrageDamagesEnemiesInRadius() {
        let sim = BattleSimulation(balance: balance, setup: RunSetup(seed: 5, abilities: [.barrage]))
        sim.advance(seconds: 1.5) // first drone spawned at the top
        guard let drone = sim.units.first(where: { $0.alive && $0.side == .enemy }) else {
            return XCTFail("expected a drone")
        }
        sim.cast(.barrage, at: drone.pos)
        XCTAssertEqual(sim.stats.kills, 1, "100 damage kills a 30 HP drone")
        XCTAssertGreaterThan(sim.coins, 0)
    }

    func testReviveRestoresHalfHP() {
        let sim = play(RunSetup(seed: 9))
        XCTAssertEqual(sim.state, .defeated)
        XCTAssertTrue(sim.revive())
        XCTAssertEqual(sim.state, .running)
        XCTAssertEqual(sim.bastionHP, sim.bastionMaxHP * 0.5, accuracy: 0.001)
        XCTAssertFalse(sim.revive())
    }

    func testRetreatKeepsWave() {
        let sim = BattleSimulation(balance: balance, setup: RunSetup(seed: 2))
        sim.advance(seconds: 60)
        let wave = sim.wave
        sim.retreat()
        XCTAssertEqual(sim.state, .finished)
        XCTAssertTrue(sim.result.retreated)
        XCTAssertEqual(sim.result.wave, wave)
    }

    func testWavesAdvanceEvery25Seconds() {
        var bonuses = WorkshopBonuses()
        bonuses.bastionHP = 100
        bonuses.troopHP = 10
        bonuses.troopDamage = 10
        let sim = BattleSimulation(balance: balance, setup: RunSetup(seed: 4, workshop: bonuses))
        sim.advance(seconds: 24.9)
        XCTAssertEqual(sim.wave, 1)
        sim.advance(seconds: 0.2)
        XCTAssertEqual(sim.wave, 2)
        sim.advance(seconds: 250)
        XCTAssertEqual(sim.wave, 12)
    }

    func testCallingTheNextWaveCostsCoinsAndRestartsTheTimer() {
        var bonuses = WorkshopBonuses()
        bonuses.bastionHP = 100
        bonuses.troopHP = 10
        bonuses.startingCoins = 1000
        let sim = BattleSimulation(balance: balance, setup: RunSetup(seed: 4, workshop: bonuses))
        sim.advance(seconds: 5)
        let cost = sim.nextWaveCost
        XCTAssertEqual(cost, Formulas.nextWaveCost(wave: 1, battlefield: 1, balance: balance))
        XCTAssertGreaterThan(cost, 0)
        let coinsBefore = sim.coins
        XCTAssertTrue(sim.callNextWave())
        XCTAssertEqual(sim.wave, 2)
        XCTAssertEqual(sim.wavesCalled, 1)
        XCTAssertEqual(sim.coins, coinsBefore - cost, accuracy: 0.001)
        XCTAssertEqual(sim.waveProgress, 0, accuracy: 0.001)
        // The new wave runs its full length from the moment it was called.
        sim.advance(seconds: 24.9)
        XCTAssertEqual(sim.wave, 2)
        sim.advance(seconds: 0.2)
        XCTAssertEqual(sim.wave, 3)
    }

    func testNextWaveNeedsCoinsAndIsBlockedOnBossWaves() {
        let poor = BattleSimulation(balance: balance, setup: RunSetup(seed: 4))
        XCTAssertFalse(poor.canCallNextWave)
        XCTAssertFalse(poor.callNextWave())
        XCTAssertEqual(poor.wave, 1)

        var bonuses = WorkshopBonuses()
        bonuses.startingCoins = 100_000
        let boss = BattleSimulation(balance: balance, setup: RunSetup(seed: 4, workshop: bonuses, startWave: 10))
        XCTAssertTrue(boss.isBossWave)
        XCTAssertFalse(boss.callNextWave())
        XCTAssertEqual(boss.wave, 10)
    }

    func testTroopsHoldTheLine() {
        var bonuses = WorkshopBonuses()
        bonuses.troopDamage = 50
        bonuses.troopHP = 50
        bonuses.bastionHP = 100
        let sim = BattleSimulation(balance: balance, setup: RunSetup(seed: 3, troops: [.pikeman, .archer], workshop: bonuses))
        for _ in 0..<(30 * 60) {
            sim.step()
            sim.discardEvents()
            for unit in sim.units where unit.alive && unit.side == .player {
                XCTAssertLessThanOrEqual(unit.pos, sim.holdPosition(forRange: unit.range) + 0.001)
            }
        }
        XCTAssertGreaterThan(sim.stats.kills, 10, "a strong army still kills enemies from the line")
    }

    func testBossWaveSpawnsMonolith() {
        var bonuses = WorkshopBonuses()
        bonuses.bastionHP = 1000
        bonuses.troopHP = 50
        let sim = BattleSimulation(balance: balance, setup: RunSetup(seed: 4, workshop: bonuses, startWave: 10))
        var sawBoss = false
        for _ in 0..<(30 * 5) {
            sim.step()
            for event in sim.drainEvents() {
                if case .bossSpawned = event { sawBoss = true }
            }
        }
        XCTAssertTrue(sawBoss)
    }

    func testStrongArmyHoldsLonger() {
        let weak = play(RunSetup(seed: 11))
        var bonuses = WorkshopBonuses()
        bonuses.troopDamage = 1.0
        bonuses.troopHP = 1.0
        bonuses.bastionHP = 1.0
        let strong = play(RunSetup(seed: 11, troops: [.pikeman, .archer, .shield], workshop: bonuses))
        XCTAssertGreaterThan(strong.wave, weak.wave)
    }

    func testRunStaysWithinUnitBudget() {
        var bonuses = WorkshopBonuses()
        bonuses.troopDamage = 3
        bonuses.troopHP = 3
        bonuses.bastionHP = 5
        bonuses.fieldCap = 10
        let sim = BattleSimulation(balance: balance, setup: RunSetup(seed: 8, troops: [.pikeman, .archer, .shield], workshop: bonuses, startWave: 40))
        var peak = 0
        for _ in 0..<(30 * 120) where sim.state == .running {
            sim.step()
            sim.discardEvents()
            peak = max(peak, sim.aliveTroops + sim.aliveEnemies)
        }
        XCTAssertLessThanOrEqual(peak, 150)
    }
}
