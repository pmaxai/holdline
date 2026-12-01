import XCTest
@testable import HoldlineCore

final class FormulaTests: XCTestCase {
    let balance = BalanceLoader.bundled()

    func testBundledBalanceIsValid() throws {
        XCTAssertNoThrow(try balance.validate())
        XCTAssertEqual(balance.lane.ticksPerSecond, 30)
    }

    func testScrapPerRunMatchesDesignDocument() {
        // "a run that reaches wave 10 pays 75 Scrap, wave 20 pays 198, wave 40 pays 524 and wave 50 pays 717"
        XCTAssertEqual(Formulas.scrapForRun(wave: 10, battlefield: 1, scrapBonus: 0, balance: balance), 75)
        XCTAssertEqual(Formulas.scrapForRun(wave: 20, battlefield: 1, scrapBonus: 0, balance: balance), 198)
        XCTAssertEqual(Formulas.scrapForRun(wave: 40, battlefield: 1, scrapBonus: 0, balance: balance), 524)
        XCTAssertEqual(Formulas.scrapForRun(wave: 50, battlefield: 1, scrapBonus: 0, balance: balance), 717)
        XCTAssertEqual(Formulas.scrapForRun(wave: 10, battlefield: 2, scrapBonus: 0, balance: balance), 225)
        XCTAssertEqual(Formulas.scrapForRun(wave: 0, battlefield: 1, scrapBonus: 0, balance: balance), 0)
    }

    func testInRunCostCurve() {
        XCTAssertEqual(Formulas.inRunCost(level: 0, balance: balance), 10)
        XCTAssertEqual(Formulas.inRunCost(level: 1, balance: balance), 12)
        XCTAssertEqual(Formulas.inRunCost(level: 10, balance: balance), (10 * pow(1.25, 10)).rounded(.down))
    }

    func testWorkshopCostCurve() {
        let damage = balance.workshopDef(.troopDamage)
        XCTAssertEqual(Formulas.workshopCost(damage, level: 0), damage.baseCost)
        XCTAssertEqual(Formulas.workshopCost(damage, level: 1), (damage.baseCost * damage.growth).rounded(.down))
        let cap = balance.workshopDef(.fieldCap)
        XCTAssertEqual(cap.maxLevel, 25)
        XCTAssertEqual(Formulas.workshopCost(cap, level: 2), (cap.baseCost * cap.growth * cap.growth).rounded(.down))
    }

    func testBossesUseTheirOwnGrowthWhenSet() {
        var tuned = balance
        tuned.waves.bossHpGrowth = 1.03
        let boss = tuned.enemyDef(.monolith)
        XCTAssertEqual(Formulas.enemyHP(boss, wave: 11, battlefield: 1, balance: tuned), boss.hp * pow(1.03, 10), accuracy: 0.001)
        let drone = tuned.enemyDef(.drone)
        XCTAssertEqual(Formulas.enemyHP(drone, wave: 11, battlefield: 1, balance: tuned), drone.hp * pow(tuned.waves.hpGrowth, 10), accuracy: 0.001)
    }

    func testEnemyScaling() {
        let drone = balance.enemyDef(.drone)
        XCTAssertEqual(drone.hp, 75)
        XCTAssertEqual(Formulas.enemyHP(drone, wave: 1, battlefield: 1, balance: balance), 75, accuracy: 0.0001)
        XCTAssertEqual(Formulas.enemyHP(drone, wave: 11, battlefield: 1, balance: balance), 75 * pow(balance.waves.hpGrowth, 10), accuracy: 0.0001)
        XCTAssertEqual(Formulas.enemyHP(drone, wave: 1, battlefield: 2, balance: balance), 300, accuracy: 0.0001)
        XCTAssertEqual(Formulas.enemyDamage(drone, wave: 3, battlefield: 1, balance: balance), 6 * pow(balance.waves.damageGrowth, 2), accuracy: 0.0001)
        XCTAssertEqual(Formulas.enemyCoins(drone, wave: 2, balance: balance), 1.04, accuracy: 0.0001)
    }

    func testWaveCountsAndComposition() {
        XCTAssertEqual(Formulas.enemiesInWave(1, balance: balance), 6)
        XCTAssertEqual(Formulas.enemiesInWave(5, balance: balance), 9)
        XCTAssertEqual(Formulas.enemiesInWave(10, balance: balance), 12)

        let wave4 = Formulas.waveComposition(4, battlefield: 1, balance: balance)
        XCTAssertTrue(wave4.allSatisfy { $0 == .drone })

        let wave5 = Formulas.waveComposition(5, battlefield: 1, balance: balance)
        XCTAssertEqual(wave5.filter { $0 == .brute }.count, 2) // slots 4 and 8 of 9

        let wave8 = Formulas.waveComposition(8, battlefield: 1, balance: balance)
        XCTAssertEqual(wave8.count, 10)
        XCTAssertEqual(wave8[2], .shooter)
        XCTAssertEqual(wave8[3], .brute)

        // Boss waves halve the normal stream.
        XCTAssertTrue(Formulas.isBossWave(10, balance: balance))
        XCTAssertEqual(Formulas.waveComposition(10, battlefield: 1, balance: balance).count, 6)
    }

    func testSpeedUpPricing() {
        XCTAssertEqual(Formulas.speedUpGems(secondsLeft: 59, balance: balance), 0)
        XCTAssertEqual(Formulas.speedUpGems(secondsLeft: 180, balance: balance), 1)
        XCTAssertEqual(Formulas.speedUpGems(secondsLeft: 181, balance: balance), 2)
        XCTAssertEqual(Formulas.speedUpGems(secondsLeft: 3600, balance: balance), 20)
    }

    func testBigNumbers() {
        XCTAssertEqual(BigNumber.format(0), "0")
        XCTAssertEqual(BigNumber.format(999.9), "999")
        XCTAssertEqual(BigNumber.format(1_000), "1K")
        XCTAssertEqual(BigNumber.format(1_234), "1.2K")
        XCTAssertEqual(BigNumber.format(34_560), "34.5K")
        XCTAssertEqual(BigNumber.format(456_000), "456K")
        XCTAssertEqual(BigNumber.format(3_400_000), "3.4M")
        XCTAssertEqual(BigNumber.format(5_600_000_000), "5.6B")
        XCTAssertEqual(BigNumber.format(7.8e12), "7.8T")
        XCTAssertEqual(BigNumber.format(1e15), "1aa")
        XCTAssertEqual(BigNumber.format(2.5e18), "2.5ab")
    }

    func testDurations() {
        XCTAssertEqual(DurationText.format(45), "45s")
        XCTAssertEqual(DurationText.format(300), "5m 00s")
        XCTAssertEqual(DurationText.format(4 * 3600 + 5 * 60), "4h 05m")
    }

    func testRemoteBalanceRules() throws {
        let data = try SaveCoding.encoder().encode(balance)
        // Valid and at least as new: used.
        XCTAssertEqual(BalanceLoader.choose(bundled: balance, remoteData: data).version, balance.version)
        // Older remote: ignored.
        var older = balance
        older.version = balance.version - 1
        var newer = balance
        newer.version = balance.version + 1
        let olderData = try JSONEncoder().encode(older)
        let newerData = try JSONEncoder().encode(newer)
        XCTAssertEqual(BalanceLoader.choose(bundled: balance, remoteData: olderData).version, balance.version)
        XCTAssertEqual(BalanceLoader.choose(bundled: balance, remoteData: newerData).version, balance.version + 1)
        // Garbage or wrong schema: ignored.
        XCTAssertEqual(BalanceLoader.choose(bundled: balance, remoteData: Data("{}".utf8)).version, balance.version)
        var wrongSchema = newer
        wrongSchema.schema = 99
        XCTAssertEqual(BalanceLoader.choose(bundled: balance, remoteData: try JSONEncoder().encode(wrongSchema)).version, balance.version)
        XCTAssertEqual(BalanceLoader.choose(bundled: balance, remoteData: nil).version, balance.version)
    }
}
