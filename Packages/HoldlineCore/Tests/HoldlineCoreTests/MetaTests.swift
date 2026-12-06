import XCTest
@testable import HoldlineCore

final class MetaTests: XCTestCase {
    let balance = BalanceLoader.bundled()
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeMeta() -> MetaGame {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Vienna")!
        return MetaGame(save: SaveData(now: start), balance: balance, calendar: calendar)
    }

    private func result(wave: Int, bosses: Int = 0, kills: Int = 50, seconds: Double = 240) -> RunResult {
        var stats = RunStats()
        stats.kills = kills
        stats.bossKills = bosses
        return RunResult(wave: wave, battlefield: 1, simSeconds: seconds, realSeconds: seconds, retreated: false, stats: stats)
    }

    func testFinishRunPaysScrapAndRecords() {
        var meta = makeMeta()
        let rewards = meta.finishRun(result(wave: 10, bosses: 1), now: start)
        XCTAssertEqual(rewards.scrap, 75)
        XCTAssertEqual(meta.save.scrap, 75)
        XCTAssertEqual(meta.save.bestWave[1], 10)
        XCTAssertTrue(rewards.isNewRecord)
        XCTAssertEqual(rewards.milestoneGems, 10, "first time reaching wave 10 on battlefield 1")
        XCTAssertEqual(rewards.bossGems, 1)
        XCTAssertEqual(meta.save.gems, 11)

        let again = meta.finishRun(result(wave: 10), now: start)
        XCTAssertEqual(again.milestoneGems, 0, "milestones pay once")
        XCTAssertFalse(again.isNewRecord)
    }

    func testBossGemsCappedPerDay() {
        var meta = makeMeta()
        let first = meta.finishRun(result(wave: 5, bosses: 8), now: start)
        let second = meta.finishRun(result(wave: 5, bosses: 8), now: start.addingTimeInterval(60))
        XCTAssertEqual(first.bossGems + second.bossGems, 10)
        let nextDay = meta.finishRun(result(wave: 5, bosses: 3), now: start.addingTimeInterval(86_400))
        XCTAssertEqual(nextDay.bossGems, 3)
    }

    func testOverclockDoublesNextRunOnly() {
        var meta = makeMeta()
        meta.addGems(40)
        XCTAssertTrue(meta.buyOverclock())
        XCTAssertEqual(meta.finishRun(result(wave: 10), now: start).scrap, 150)
        XCTAssertEqual(meta.finishRun(result(wave: 10), now: start).scrap, 75)
    }

    func testWorkshopBuyOneTenAndMax() {
        var meta = makeMeta()
        meta.addScrap(1_000)
        XCTAssertEqual(meta.buyWorkshop(.troopDamage, amount: .one), 1)
        XCTAssertEqual(meta.save.scrap, 1_000 - balance.workshopDef(.troopDamage).baseCost)
        let ten = meta.workshopPurchase(.troopDamage, amount: .ten)
        XCTAssertEqual(ten.levels, 10)
        XCTAssertEqual(meta.buyWorkshop(.troopDamage, amount: .ten), 10)
        XCTAssertEqual(meta.workshopLevel(.troopDamage), 11)
        let bought = meta.buyWorkshop(.troopHP, amount: .max)
        XCTAssertGreaterThan(bought, 0)
        XCTAssertLessThan(meta.save.scrap, Formulas.workshopCost(balance.workshopDef(.troopHP), level: bought))
        XCTAssertEqual(meta.workshopBonuses.troopDamage, 0.33, accuracy: 0.0001)
    }

    func testWorkshopRespectsMaxLevel() {
        var meta = makeMeta()
        meta.addScrap(1e12)
        meta.buyWorkshop(.fieldCap, amount: .max)
        XCTAssertEqual(meta.workshopLevel(.fieldCap), 25)
        XCTAssertFalse(meta.canBuyWorkshop(.fieldCap, amount: .one))
        XCTAssertEqual(meta.workshopBonuses.fieldCap, 25)
    }

    func testWorkshopWithGemsCostsGemsOnly() {
        var meta = makeMeta()
        // A new player is priced as if at wave 10: one run pays 75 Scrap.
        XCTAssertEqual(meta.scrapPerTypicalRun, 75)
        // Troop damage level 1 costs 25 Scrap = 25/75 of a run × 10 gems = 3.3,
        // but the first of 100 levels may cost at most 30,000 × (1/100)² = 3 gems.
        XCTAssertEqual(meta.workshopGemPurchase(.troopDamage, amount: .one).gems, 3)
        XCTAssertFalse(meta.canBuyWorkshopWithGems(.troopDamage, amount: .one))
        XCTAssertEqual(meta.buyWorkshopWithGems(.troopDamage, amount: .one), 0)

        meta.addGems(100)
        meta.addScrap(5)
        XCTAssertEqual(meta.buyWorkshopWithGems(.troopDamage, amount: .one), 1)
        XCTAssertEqual(meta.workshopLevel(.troopDamage), 1)
        XCTAssertEqual(meta.save.gems, 97)
        XCTAssertEqual(meta.save.scrap, 5, "gem purchases never touch Scrap")
    }

    func testWorkshopGemPricesFallAsScrapIncomeGrows() {
        var meta = makeMeta()
        let early = meta.gemsForScrap(1_000)
        _ = meta.finishRun(result(wave: 40), now: start)
        let later = meta.gemsForScrap(1_000)
        XCTAssertLessThan(later, early)
        XCTAssertEqual(meta.gemsForScrap(0), 0)
        XCTAssertEqual(meta.gemsForScrap(0.001), 1, "anything costs at least one gem")
    }

    func testWorkshopWithGemsMaxAndCap() {
        var meta = makeMeta()
        meta.addGems(200)
        let max = meta.workshopGemPurchase(.troopHP, amount: .max)
        XCTAssertGreaterThan(max.levels, 1)
        XCTAssertLessThanOrEqual(max.gems, 200)
        XCTAssertEqual(meta.buyWorkshopWithGems(.troopHP, amount: .max), max.levels)
        XCTAssertEqual(meta.save.gems, 200 - max.gems)

        meta.addGems(1_000_000)
        meta.buyWorkshopWithGems(.fieldCap, amount: .max)
        XCTAssertEqual(meta.workshopLevel(.fieldCap), 25)
        XCTAssertFalse(meta.canBuyWorkshopWithGems(.fieldCap, amount: .one))
    }

    func testNoWorkshopLevelCostsMoreThan30kGems() {
        var meta = makeMeta()
        for kind in WorkshopKind.allCases {
            let last = balance.workshopDef(kind).maxLevel
            meta.save.workshop[kind] = last - 1
            let price = meta.workshopGemPurchase(kind, amount: .one)
            XCTAssertEqual(price.levels, 1, "\(kind)")
            XCTAssertLessThanOrEqual(price.gems, 30_000, "\(kind)")
            XCTAssertLessThanOrEqual(meta.workshopLevelGemCeiling(kind, level: last + 50), 30_000, "\(kind)")
        }
        // Earlier levels sit well below the cap.
        XCTAssertLessThanOrEqual(meta.workshopLevelGemCeiling(.troopDamage, level: 49), 7_500)
    }

    func testResearchRunsOnWallClockAndUnlocks() {
        var meta = makeMeta()
        XCTAssertEqual(meta.researchStatus(.unlockArchers), .locked)
        meta.finishRun(result(wave: 3), now: start)
        meta.addScrap(100)
        XCTAssertEqual(meta.researchStatus(.unlockArchers), .available)
        XCTAssertTrue(meta.startResearch(.unlockArchers, now: start))
        XCTAssertFalse(meta.startResearch(.rally, now: start), "one slot, and Rally needs Archers")
        XCTAssertEqual(meta.completeFinishedResearch(now: start.addingTimeInterval(299)), [])
        XCTAssertEqual(meta.completeFinishedResearch(now: start.addingTimeInterval(300)), [.unlockArchers])
        XCTAssertTrue(meta.unlockedTroops.contains(.archer))
        XCTAssertEqual(meta.researchStatus(.rally), .available)
    }

    func testSpeedUpCostsGems() {
        var meta = makeMeta()
        meta.finishRun(result(wave: 3), now: start)
        meta.addScrap(100)
        meta.startResearch(.unlockArchers, now: start)
        XCTAssertEqual(meta.speedUpCost(.unlockArchers, now: start), 2) // 300 s left
        XCTAssertFalse(meta.speedUp(.unlockArchers, now: start), "no gems yet")
        meta.addGems(5)
        XCTAssertTrue(meta.speedUp(.unlockArchers, now: start))
        XCTAssertEqual(meta.save.gems, 3)
        XCTAssertTrue(meta.save.researchDone.contains(.unlockArchers))
        XCTAssertEqual(meta.speedUpCost(.unlockArchers, now: start), nil)
    }

    func testResearchSlotsAndCharter() {
        var meta = makeMeta()
        XCTAssertEqual(meta.researchSlotCount, 1)
        XCTAssertEqual(meta.nextSlotPrice, 300)
        meta.applyEntitlements(["holdline.charter"])
        XCTAssertEqual(meta.researchSlotCount, 2)
        XCTAssertEqual(meta.maxGameSpeed, 3)
        XCTAssertEqual(meta.nextSlotPrice, 800)
        meta.addGems(800)
        XCTAssertTrue(meta.buyResearchSlot())
        XCTAssertEqual(meta.researchSlotCount, 3)
        XCTAssertNil(meta.nextSlotPrice)
    }

    func testRepeatableResearchScales() {
        var meta = makeMeta()
        XCTAssertEqual(meta.researchCost(.offlinePatrol), 400)
        XCTAssertEqual(meta.researchDuration(.offlinePatrol), 7200)
        meta.save.researchLevels[.offlinePatrol] = 2
        XCTAssertEqual(meta.researchCost(.offlinePatrol), (400 * 1.4 * 1.4).rounded(.down))
        XCTAssertEqual(meta.offlineCapSeconds, 6 * 3600)
        meta.save.researchLevels[.offlinePatrol] = 4
        XCTAssertEqual(meta.researchStatus(.offlinePatrol), .maxed)
        XCTAssertEqual(meta.offlineCapSeconds, 8 * 3600)
    }

    func testOfflinePatrolEarnsAndCaps() {
        var meta = makeMeta()
        meta.finishRun(result(wave: 20, seconds: 600), now: start) // 198 Scrap in 10 min = 19.8/min
        meta.markActive(now: start)
        let oneHour = meta.pendingOffline(now: start.addingTimeInterval(3600))
        XCTAssertEqual(oneHour.scrap, (60 * 19.8 * 0.1).rounded(.down))
        let tenHours = meta.pendingOffline(now: start.addingTimeInterval(36_000))
        XCTAssertEqual(tenHours.seconds, 4 * 3600)
        XCTAssertTrue(tenHours.isFull)

        meta.applyEntitlements(["holdline.charter"])
        XCTAssertEqual(meta.pendingOffline(now: start.addingTimeInterval(3600)).scrap, (60 * 19.8 * 0.1 * 2).rounded(.down))

        let collected = meta.collectOffline(now: start.addingTimeInterval(3600), doubled: false)
        XCTAssertGreaterThan(collected, 0)
        XCTAssertEqual(meta.pendingOffline(now: start.addingTimeInterval(3600)).scrap, 0)
    }

    func testClockMovedBackPausesTimers() {
        var meta = makeMeta()
        meta.finishRun(result(wave: 3), now: start)
        meta.addScrap(100)
        let later = start.addingTimeInterval(3600)
        meta.observe(later)
        meta.startResearch(.unlockArchers, now: later)
        // Clock moved back two hours: nothing finishes, nothing resets.
        let back = start.addingTimeInterval(-3600)
        XCTAssertTrue(meta.clockMovedBack(back))
        XCTAssertEqual(meta.completeFinishedResearch(now: back), [])
        XCTAssertEqual(meta.save.researchJobs.count, 1)
        // Once real time passes the end, it finishes.
        XCTAssertEqual(meta.completeFinishedResearch(now: later.addingTimeInterval(301)), [.unlockArchers])
    }

    func testMissionsAreDailyAndDeterministic() {
        var meta = makeMeta()
        XCTAssertTrue(meta.refreshDaily(now: start))
        XCTAssertEqual(meta.save.missions.missions.count, 3)
        XCTAssertEqual(meta.save.missions.missions.map(\.reward), [5, 8, 12])
        let first = meta.save.missions.missions
        XCTAssertFalse(meta.refreshDaily(now: start.addingTimeInterval(60)))
        XCTAssertEqual(meta.drawMissions(for: meta.dayKey(start)), first)
        XCTAssertTrue(meta.refreshDaily(now: start.addingTimeInterval(86_400)))
        // Missions that need a locked ability never show up.
        XCTAssertFalse(meta.save.missions.missions.contains { $0.type == .useRally })
    }

    func testMissionProgressAndClaims() {
        var meta = makeMeta()
        meta.refreshDaily(now: start)
        for index in meta.save.missions.missions.indices {
            meta.save.missions.missions[index].progress = meta.save.missions.missions[index].target
        }
        XCTAssertFalse(meta.canClaimMissionBonus)
        var total = 0
        for index in meta.save.missions.missions.indices { total += meta.claimMission(at: index) }
        XCTAssertEqual(total, 25)
        XCTAssertEqual(meta.claimMission(at: 0), 0, "claims once")
        XCTAssertTrue(meta.canClaimMissionBonus)
        XCTAssertEqual(meta.claimMissionBonus(), 10)
        XCTAssertEqual(meta.save.gems, 35)
    }

    func testReachWaveMissionUsesBest() {
        var meta = makeMeta()
        meta.save.missions.missions = [Mission(templateID: "w", type: .reachWave, target: 10, progress: 0, reward: 8, claimed: false)]
        meta.record(.reachWave, 7)
        meta.record(.reachWave, 4)
        XCTAssertEqual(meta.save.missions.missions[0].progress, 7)
    }

    func testLoginCalendarPausesInsteadOfResetting() {
        var meta = makeMeta()
        XCTAssertEqual(meta.claimLoginReward(now: start)?.scrap, 50)
        XCTAssertNil(meta.claimLoginReward(now: start.addingTimeInterval(60)))
        // Skip three days: the calendar continues with day 2.
        XCTAssertEqual(meta.claimLoginReward(now: start.addingTimeInterval(4 * 86_400))?.gems, 5)
        XCTAssertEqual(meta.save.loginCalendar.nextIndex, 2)
    }

    func testConsumablesCreditedOncePerTransaction() {
        var meta = makeMeta()
        XCTAssertTrue(meta.applyConsumable(productID: "holdline.gems.bag", transactionID: 1001))
        XCTAssertFalse(meta.applyConsumable(productID: "holdline.gems.bag", transactionID: 1001))
        XCTAssertEqual(meta.save.gems, 5_500)
        XCTAssertFalse(meta.applyConsumable(productID: "holdline.charter", transactionID: 1002))
        XCTAssertFalse(meta.applyConsumable(productID: "unknown", transactionID: 1003))
    }

    func testStarterPackGrantedOnce() {
        var meta = makeMeta()
        meta.applyEntitlements(["holdline.starterpack"])
        meta.applyEntitlements(["holdline.starterpack"])
        XCTAssertEqual(meta.save.gems, 6_000)
        XCTAssertEqual(meta.save.scrap, 20_000)
        XCTAssertTrue(meta.save.skinsOwned.contains("vanguard"))
        XCTAssertFalse(meta.save.ownsCharter)
    }

    func testGemPacksMatchTheStore() {
        let gems = ["holdline.gems.pouch", "holdline.gems.bag", "holdline.gems.chest", "holdline.gems.crate", "holdline.gems.trove", "holdline.gems.vault"].map { balance.productDef($0)?.gems }
        XCTAssertEqual(gems, [1_000, 5_500, 12_000, 26_000, 70_000, 150_000])
    }

    func testForgeCapsRaiseFieldCapWithoutLimit() {
        var meta = makeMeta()
        XCTAssertEqual(meta.workshopMaxLevel(.fieldCap), 25)
        meta.save.researchLevels[.workshopCaps] = 3
        XCTAssertEqual(meta.workshopMaxLevel(.fieldCap), 55)
        meta.save.researchLevels[.workshopCaps] = 40
        XCTAssertEqual(meta.workshopMaxLevel(.fieldCap), 425)
        XCTAssertNil(balance.researchDef(.workshopCaps).maxLevel)
    }

    func testAscensionNeedsTheUnlockWave() throws {
        var meta = makeMeta()
        let unlock = try XCTUnwrap(meta.ascensionUnlockWave)
        meta.save.bestWave = [1: unlock - 1]
        XCTAssertFalse(meta.canAscend)
        XCTAssertEqual(meta.ascend(now: Date()), 0)
        meta.save.bestWave = [1: unlock]
        XCTAssertEqual(meta.aetherForAscension, Int(try XCTUnwrap(balance.ascension).aetherBase))
        meta.save.bestWave = [1: unlock * 2]
        XCTAssertEqual(meta.aetherForAscension, Int(balance.ascension!.aetherBase * pow(2, balance.ascension!.aetherExponent)))
    }

    func testAscensionResetsProgressAndKeepsPurchases() {
        var meta = makeMeta()
        meta.save.bestWave = [1: 120]
        meta.save.scrap = 50_000
        meta.save.gems = 1_234
        meta.save.workshop[.troopDamage] = 40
        meta.save.researchDone = [.unlockArchers, .gameSpeed2x]
        meta.save.researchLevels[.workshopCaps] = 3
        meta.save.ownsCharter = true
        meta.save.skinsOwned.insert("vanguard")
        meta.save.milestonesClaimed[1] = 120
        let gained = meta.ascend(now: Date())
        XCTAssertGreaterThan(gained, 0)
        XCTAssertEqual(meta.save.aether, gained)
        XCTAssertEqual(meta.save.ascensions, 1)
        XCTAssertEqual(meta.save.allTimeBestWave, 120)
        XCTAssertEqual(meta.bestWaveAnywhere, 0)
        XCTAssertEqual(meta.save.scrap, 0)
        XCTAssertTrue(meta.save.workshop.isEmpty)
        XCTAssertTrue(meta.save.researchDone.isEmpty)
        XCTAssertEqual(meta.researchLevel(.workshopCaps), 0)
        XCTAssertEqual(meta.save.gems, 1_234)
        XCTAssertTrue(meta.save.ownsCharter)
        XCTAssertTrue(meta.save.skinsOwned.contains("vanguard"))
        XCTAssertEqual(meta.save.milestonesClaimed[1], 120)
        XCTAssertFalse(meta.canAscend)
    }

    func testAetherUpgradesApply() throws {
        var meta = makeMeta()
        meta.save.aether = 1_000
        let baseDuration = meta.researchDuration(.unlockArchers)
        let basePreview = meta.scrapPreview(wave: 50)
        XCTAssertEqual(meta.aetherCost(.army), 1)
        XCTAssertTrue(meta.buyAether(.army))
        XCTAssertTrue(meta.buyAether(.essence))
        XCTAssertTrue(meta.buyAether(.citadel))
        XCTAssertTrue(meta.buyAether(.research))
        let army = try XCTUnwrap(balance.aetherDef(.army)).effectPerLevel
        XCTAssertEqual(meta.workshopBonuses.armyPower, army, accuracy: 1e-9)
        XCTAssertEqual(meta.workshopBonuses.citadelPower, balance.aetherDef(.citadel)!.effectPerLevel, accuracy: 1e-9)
        XCTAssertLessThan(meta.researchDuration(.unlockArchers), baseDuration)
        XCTAssertGreaterThan(meta.scrapPreview(wave: 50), basePreview)
        let spent = 1_000 - meta.save.aether
        XCTAssertEqual(spent, 1 + 1 + 1 + 2)
    }

    func testAscensionSurvivesSaveRoundTrip() throws {
        var meta = makeMeta()
        meta.save.bestWave = [1: 100]
        meta.ascend(now: Date())
        meta.buyAether(.army)
        let decoded = try SaveCoding.decode(SaveCoding.encode(meta.save))
        XCTAssertEqual(decoded.ascensions, 1)
        XCTAssertEqual(decoded.aether, meta.save.aether)
        XCTAssertEqual(decoded.aetherUpgrades[.army], 1)
        XCTAssertEqual(decoded.allTimeBestWave, 100)
    }

    func testCharterRevokedWhenEntitlementDisappears() {
        var meta = makeMeta()
        meta.applyEntitlements(["holdline.charter"])
        XCTAssertTrue(meta.save.ownsCharter)
        meta.applyEntitlements([])
        XCTAssertFalse(meta.save.ownsCharter)
    }

    func testSkins() {
        var meta = makeMeta()
        XCTAssertFalse(meta.buySkin("glacier"))
        meta.addGems(200)
        XCTAssertTrue(meta.buySkin("glacier"))
        XCTAssertFalse(meta.buySkin("vanguard"), "exclusive skins can't be bought with gems")
        meta.equipSkin("glacier")
        XCTAssertEqual(meta.equippedSkin.id, "glacier")
        meta.equipSkin("royal")
        XCTAssertEqual(meta.equippedSkin.id, "glacier", "can't equip what you don't own")
    }

    func testStarterPackOfferAfterThirdRun() {
        var meta = makeMeta()
        for _ in 0..<2 { meta.finishRun(result(wave: 3), now: start) }
        XCTAssertFalse(meta.shouldOfferStarterPack)
        meta.finishRun(result(wave: 3), now: start)
        XCTAssertTrue(meta.shouldOfferStarterPack)
    }

    func testSaveRoundTripAndConflictRule() throws {
        var meta = makeMeta()
        meta.addScrap(123)
        meta.addGems(7)
        meta.save.workshop[.troopDamage] = 4
        meta.save.researchDone = [.unlockArchers]
        meta.save.bestWave[1] = 17
        meta.save.processedTransactions = [5, 9]
        let data = try SaveCoding.encode(meta.save)
        let decoded = try SaveCoding.decode(data)
        XCTAssertEqual(decoded, meta.save)

        var richer = meta.save
        richer.lifetimeScrap += 1
        XCTAssertEqual(SaveCoding.resolve(local: meta.save, remote: richer), richer)
        XCTAssertEqual(SaveCoding.resolve(local: richer, remote: meta.save), richer)
        XCTAssertEqual(SaveCoding.resolve(local: nil, remote: richer), richer)
    }

    func testOldSavesWithUnknownFieldsStillLoad() throws {
        let json = """
        {"scrap": 50, "gems": 3, "lifetimeScrap": 50, "workshop": {"troopDamage": 2, "laserBeams": 4},
         "researchDone": ["unlockArchers", "timeTravel"], "createdAt": 1800000000, "lastActiveAt": 1800000000}
        """
        let save = try SaveCoding.decode(Data(json.utf8))
        XCTAssertEqual(save.scrap, 50)
        XCTAssertEqual(save.workshop[.troopDamage], 2)
        XCTAssertEqual(save.researchDone, [.unlockArchers])
        XCTAssertEqual(save.equippedSkin, SkinDef.defaultID)
    }
}
