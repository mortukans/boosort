import XCTest

/// Save file, days, economy, remote values, levels and the rating rule.
@MainActor
final class CoreTests: XCTestCase {

    private func makeFolder() -> URL {
        return FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    private func makeEconomy(_ save: SaveStore) -> Economy {
        return Economy(save: save, config: RemoteConfig(hostedURL: nil), analytics: ConsoleAnalytics())
    }

    func testOldSaveWithMissingKeysStillLoads() throws {
        let old = Data("{\"coins\": 77, \"highestLevelFinished\": 12}".utf8)
        let save = try JSONDecoder().decode(SaveData.self, from: old)
        XCTAssertEqual(save.coins, 77)
        XCTAssertEqual(save.highestLevelFinished, 12)
        XCTAssertEqual(save.settings, GameSettings())
    }

    func testSaveSurvivesARestart() {
        let folder = makeFolder()
        let first = SaveStore(folder: folder)
        first.update { data in
            data.coins = 250
            data.stars = [1: 3, 2: 2]
        }
        XCTAssertTrue(first.flush())
        let second = SaveStore(folder: folder)
        XCTAssertEqual(second.data.coins, 250)
        XCTAssertEqual(second.data.stars[1], 3)
    }

    func testMergeKeepsTheBestOfTwoDevices() {
        var phone = SaveData()
        phone.updatedAt = Date(timeIntervalSince1970: 200)
        phone.coins = 10
        phone.stars = [1: 3]
        var tablet = SaveData()
        tablet.updatedAt = Date(timeIntervalSince1970: 100)
        tablet.coins = 500
        tablet.stars = [1: 1, 2: 2]
        tablet.highestLevelFinished = 2
        let result = SaveData.merged(phone, tablet)
        XCTAssertEqual(result.coins, 500)
        XCTAssertEqual(result.stars, [1: 3, 2: 2])
        XCTAssertEqual(result.highestLevelFinished, 2)
    }

    func testCoinPackIsPaidOnce() {
        let save = SaveStore(folder: makeFolder())
        let economy = makeEconomy(save)
        let before = economy.coins
        XCTAssertTrue(economy.grantPurchasedCoins(1_000, transactionID: "t1"))
        XCTAssertTrue(economy.grantPurchasedCoins(1_000, transactionID: "t1"))
        XCTAssertEqual(economy.coins, before + 1_000)
    }

    /// Boo Sort pays wins with BooPayouts.coinsForWin (BooPayoutsTests), not with the kit's formula.
    /// Here only what a win saves: the best stars and the highest level finished.
    func testJourneyWinKeepsBestStarsAndHighestLevel() {
        let save = SaveStore(folder: makeFolder())
        let economy = makeEconomy(save)
        economy.recordJourneyWin(level: 2, stars: 3)
        economy.recordJourneyWin(level: 2, stars: 1)
        economy.recordJourneyWin(level: 1, stars: 2)
        XCTAssertEqual(save.data.stars[2], 3)
        XCTAssertEqual(save.data.stars[1], 2)
        XCTAssertEqual(save.data.highestLevelFinished, 2)
    }

    /// Pass hints come first, then the player's own hints. useHint never spends coins on its own (spec M4).
    func testPassHintsComeFirstAndNeverSpendCoins() {
        let save = SaveStore(folder: makeFolder())
        let economy = makeEconomy(save)
        for _ in 0..<3 {
            XCTAssertEqual(economy.useHint(level: 1, isPass: true), .passFree)
        }
        XCTAssertEqual(economy.freeHintsLeft(isPass: true), 0)
        economy.addBooster(Economy.hintKey, count: 1)
        XCTAssertEqual(economy.useHint(level: 1, isPass: true), .inventory)
        let coins = economy.coins
        XCTAssertNotEqual(economy.useHint(level: 1, isPass: true), .coins)
        XCTAssertEqual(economy.coins, coins)
    }

    func testDailyStreak() {
        let save = SaveStore(folder: makeFolder())
        let economy = makeEconomy(save)
        let today = Date()
        let calendar = DayClock.calendar
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let muchLater = calendar.date(byAdding: .day, value: 5, to: today) ?? today
        XCTAssertEqual(economy.recordDailyWin(now: today), 1)
        XCTAssertEqual(economy.recordDailyWin(now: today), 1)
        XCTAssertEqual(economy.recordDailyWin(now: tomorrow), 2)
        XCTAssertEqual(economy.currentStreak(now: muchLater), 0)
        XCTAssertEqual(economy.recordDailyWin(now: muchLater), 1)
    }

    /// R01-03: a clock set back pays neither the gift nor the free coins again.
    func testClockSetBackPaysNothing() {
        let save = SaveStore(folder: makeFolder())
        let economy = makeEconomy(save)
        let today = Date()
        let yesterday = DayClock.calendar.date(byAdding: .day, value: -1, to: today) ?? today
        XCTAssertEqual(economy.claimDailyGift(amount: 30, now: today), 30)
        XCTAssertEqual(economy.claimDailyGift(amount: 30, now: yesterday), 0)
        XCTAssertEqual(economy.claimFreeCoins(40, perDay: 1, now: today), 40)
        XCTAssertEqual(economy.claimFreeCoins(40, perDay: 1, now: yesterday), 0)
    }

    /// R03-02: a clock that was far ahead once must not lock the gifts for months.
    func testClockOnceFarAheadIsRepaired() {
        let save = SaveStore(folder: makeFolder())
        let economy = makeEconomy(save)
        let today = Date()
        let far = DayClock.calendar.date(byAdding: .day, value: 90, to: today) ?? today
        let tomorrow = DayClock.calendar.date(byAdding: .day, value: 1, to: today) ?? today
        XCTAssertEqual(economy.claimDailyGift(amount: 30, now: far), 30)
        XCTAssertEqual(economy.claimFreeCoins(40, perDay: 1, now: far), 40)
        economy.recordDailyWin(now: far)
        economy.repairFutureDays(now: today)
        XCTAssertEqual(economy.claimDailyGift(amount: 30, now: today), 0)
        XCTAssertEqual(economy.claimDailyGift(amount: 30, now: tomorrow), 30)
        XCTAssertEqual(economy.claimFreeCoins(40, perDay: 1, now: tomorrow), 40)
        XCTAssertFalse(economy.isNightInThePast(now: today))
        XCTAssertEqual(economy.recordDailyWin(now: today), 1)
    }

    /// R03-04: an old night, solved with the clock set back, leaves the streak alone.
    func testOldNightKeepsTheStreak() {
        let economy = makeEconomy(SaveStore(folder: makeFolder()))
        let today = Date()
        func day(_ back: Int) -> Date { return DayClock.calendar.date(byAdding: .day, value: -back, to: today) ?? today }
        for back in [3, 2, 1, 0] { economy.recordDailyWin(now: day(back)) }
        XCTAssertEqual(economy.currentStreak(now: today), 4)
        XCTAssertTrue(economy.isNightInThePast(now: day(20)))
        economy.recordDailyWin(now: day(20))
        XCTAssertEqual(economy.currentStreak(now: today), 4)
        XCTAssertEqual(economy.recordDailyWin(now: day(-1)), 5)
    }

    /// The phone's date was wrong (days or years back) at one start: the solved nights and the streak come back with it.
    func testClockFarBackLosesNoNights() {
        let save = SaveStore(folder: makeFolder())
        let economy = makeEconomy(save)
        let today = Date()
        func day(_ back: Int) -> Date { return DayClock.calendar.date(byAdding: .day, value: -back, to: today) ?? today }
        for back in [4, 3, 2, 1, 0] { economy.recordDailyWin(now: day(back)) }
        let nights = Set(save.data.dailyDoneKeys)
        economy.repairFutureDays(now: day(3))
        economy.repairFutureDays(now: day(400))
        economy.recordDailyWin(now: day(400))
        economy.repairFutureDays(now: today)
        XCTAssertTrue(nights.isSubset(of: save.data.dailyDoneKeys))
        XCTAssertTrue(economy.isDailyDone(now: today))
        XCTAssertEqual(economy.currentStreak(now: today), 5)
        XCTAssertEqual(economy.recordDailyWin(now: day(-1)), 6)
    }

    /// The date set back a few days at one start and then right again: nothing of a day is paid a second time.
    func testClockFarBackPaysNoDayTwice() {
        let economy = makeEconomy(SaveStore(folder: makeFolder()))
        let today = Date()
        func day(_ back: Int) -> Date { return DayClock.calendar.date(byAdding: .day, value: -back, to: today) ?? today }
        XCTAssertEqual(economy.claimDailyGift(amount: 30, now: today), 30)
        XCTAssertGreaterThan(economy.claimPassGift(isPass: true, now: today), 0)
        for _ in 0..<2 { XCTAssertEqual(economy.claimFreeCoins(40, perDay: 5, now: today), 40) }
        XCTAssertEqual(economy.useHint(level: 1, isPass: true, now: today), .passFree)
        let hints = economy.freeHintsLeft(isPass: true, now: today)
        for back in [4, 9] {
            economy.repairFutureDays(now: day(back))
            XCTAssertEqual(economy.claimDailyGift(amount: 30, now: day(back)), 0)
            economy.repairFutureDays(now: today)
            XCTAssertEqual(economy.claimDailyGift(amount: 30, now: today), 0)
            XCTAssertEqual(economy.claimPassGift(isPass: true, now: today), 0)
            XCTAssertEqual(economy.freeCoinsLeft(perDay: 5, now: today), 3)
            XCTAssertEqual(economy.freeHintsLeft(isPass: true, now: today), hints)
        }
        economy.repairFutureDays(now: day(-1))
        XCTAssertEqual(economy.claimDailyGift(amount: 30, now: day(-1)), 30)
        XCTAssertEqual(economy.freeCoinsLeft(perDay: 5, now: day(-1)), 5)
    }

    /// B-040: "Need more?" shows the price that is taken, also when a config changes it.
    func testPackPriceComesFromTheConfig() throws {
        let folder = makeFolder()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = RemoteConfigValues()
        values.economy.hintCost = 90
        try JSONEncoder().encode(values).write(to: folder.appendingPathComponent("remote_config.json"))
        let config = RemoteConfig(bundle: try XCTUnwrap(Bundle(url: folder)), hostedURL: nil)
        let economy = Economy(save: SaveStore(folder: makeFolder()), config: config, analytics: ConsoleAnalytics())
        let coins = economy.coins
        XCTAssertEqual(economy.hintPackPrice, 90)
        XCTAssertTrue(economy.buyHintPack())
        XCTAssertEqual(coins - economy.coins, 90)
    }

    func testDayNumbers() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Riga"))
        let late = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 23, minute: 50)))
        let next = late.addingTimeInterval(1_200)
        XCTAssertEqual(DayClock.dayNumber(of: late, installedAt: late, calendar: calendar), 1)
        XCTAssertEqual(DayClock.dayNumber(of: next, installedAt: late, calendar: calendar), 2)
        XCTAssertEqual(DayClock.key(for: next, calendar: calendar), "2026-12-23")
        XCTAssertEqual(DayClock.seed(for: late, calendar: calendar), 20261222)
    }

    func testHostedConfigMayHoldOnlyAFewKeys() throws {
        let base = try XCTUnwrap(RemoteConfig.dictionary(from: JSONEncoder().encode(RemoteConfigValues())))
        let merged = RemoteConfig.merge(base, with: ["ads": ["minGapSeconds": 75]])
        let values = try XCTUnwrap(RemoteConfig.decode(merged))
        XCTAssertEqual(values.ads.minGapSeconds, 75)
        XCTAssertEqual(values.ads.firstAdLevel, 4)
    }

    private struct TinyLevel: Decodable, Equatable {
        let id: Int
    }

    func testLevelFileShapes() throws {
        let list = try LevelStore<TinyLevel>(data: Data("[{\"id\": 1}, {\"id\": 2}]".utf8))
        let object = try LevelStore<TinyLevel>(data: Data("{\"version\": 1, \"levels\": [{\"id\": 1}]}".utf8))
        XCTAssertEqual(list.count, 2)
        XCTAssertEqual(object.level(number: 1), TinyLevel(id: 1))
        XCTAssertNil(object.level(number: 2))
        XCTAssertThrowsError(try LevelStore<TinyLevel>(data: Data("[]".utf8)))
    }

    func testReviewOnlyAfterAGoodWin() {
        var facts = ReviewPrompt.Facts(
            didWin: true, stars: 3, level: 10, dayNumber: 3, adWasJustShown: false,
            lastAskedAt: nil, lastAskedVersion: "", currentVersion: "1.0", now: Date())
        let rules = ReviewRules()
        XCTAssertTrue(ReviewPrompt.shouldAsk(facts, rules: rules))
        facts.adWasJustShown = true
        XCTAssertFalse(ReviewPrompt.shouldAsk(facts, rules: rules))
        facts.adWasJustShown = false
        facts.didWin = false
        XCTAssertFalse(ReviewPrompt.shouldAsk(facts, rules: rules))
    }
}
