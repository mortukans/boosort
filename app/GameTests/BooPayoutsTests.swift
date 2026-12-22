import XCTest

/// The design's coin and room numbers (GAME-DESIGN.md section 5 and 8, main.js). tools/verify-rules.mjs checks the same table.
final class BooPayoutsTests: XCTestCase {
    func testCoinsForWin() {
        // (stars, hard, replay, coins)
        let table: [(Int, Bool, Bool, Int)] = [
            (1, false, false, 15), (2, false, false, 20), (3, false, false, 25),
            (1, true, false, 30), (3, true, false, 40),
            (1, false, true, 5), (2, false, true, 7), (3, false, true, 8),
            (1, true, true, 10), (2, true, true, 12), (3, true, true, 13)
        ]
        for (stars, hard, replay, coins) in table {
            XCTAssertEqual(BooPayouts.coinsForWin(stars: stars, isReplay: replay, isHard: hard), coins,
                           "stars \(stars) hard \(hard) replay \(replay)")
        }
    }

    func testDailyCoins() {
        let table: [(Int, Int)] = [(0, 50), (1, 60), (5, 100), (6, 110), (7, 110), (30, 110), (-1, 50)]
        for (streak, coins) in table {
            XCTAssertEqual(BooPayouts.dailyCoins(streakBefore: streak), coins, "streak \(streak)")
        }
    }

    func testGiftIsAlwaysThirty() {
        XCTAssertEqual(BooPayouts.giftCoins, 30)
        XCTAssertEqual(BooPayouts.giftCoins * BooPayouts.giftAdMultiplier, 60)
    }

    func testRoomsLightUp() {
        XCTAssertEqual(BooPayouts.roomLevels, [3, 15, 35, 70, 120, 200])
        let table: [(Int, Int)] = [(0, 0), (2, 0), (3, 1), (14, 1), (15, 2), (199, 5), (200, 6), (300, 6)]
        for (won, lit) in table {
            XCTAssertEqual(BooPayouts.litRoomCount(highestWon: won), lit, "won \(won)")
        }
        XCTAssertFalse(BooPayouts.isRoomLit(0, highestWon: 2))
        XCTAssertTrue(BooPayouts.isRoomLit(0, highestWon: 3))
        XCTAssertFalse(BooPayouts.isRoomLit(6, highestWon: 300))
        XCTAssertEqual(BooPayouts.roomLitBy(level: 35), 2)
        XCTAssertNil(BooPayouts.roomLitBy(level: 36))
        XCTAssertEqual(BooPayouts.nextDarkRoom(highestWon: 0), 0)
        XCTAssertEqual(BooPayouts.nextDarkRoom(highestWon: 3), 1)
        XCTAssertNil(BooPayouts.nextDarkRoom(highestWon: 200))
        XCTAssertEqual(BooPayouts.roomProgress(highestWon: 0), 0.06, accuracy: 1e-9)
        XCTAssertEqual(BooPayouts.roomProgress(highestWon: 9), 0.5, accuracy: 1e-9)   // (9 - 3) / (15 - 3)
        XCTAssertEqual(BooPayouts.roomProgress(highestWon: 250), 1, accuracy: 1e-9)
    }

    func testFamilyGifts() {
        XCTAssertEqual(BooPayouts.familyGiftSteps, [5, 25, 75, 150, 300])
        XCTAssertEqual((0..<5).map { BooPayouts.familyGiftCoins(index: $0) }, [40, 80, 120, 160, 200])
        XCTAssertFalse(BooPayouts.isFamilyGiftReady(freed: 4, claimed: 0))
        XCTAssertTrue(BooPayouts.isFamilyGiftReady(freed: 5, claimed: 0))
        XCTAssertFalse(BooPayouts.isFamilyGiftReady(freed: 24, claimed: 1))
        XCTAssertTrue(BooPayouts.isFamilyGiftReady(freed: 400, claimed: 4))
        XCTAssertFalse(BooPayouts.isFamilyGiftReady(freed: 400, claimed: 5))
        XCTAssertEqual(BooPayouts.nextFamilyGiftStep(claimed: 2), 75)
        XCTAssertNil(BooPayouts.nextFamilyGiftStep(claimed: 5))
    }

    /// The protocol gives any conforming type the same members (BooRules in the app).
    func testFormulasThroughTheProtocol() {
        XCTAssertEqual(FormulaHost.coinsForWin(level: 10, stars: 3, isReplay: false, isHard: true), 40)
        XCTAssertEqual(FormulaHost.coinsForWin(level: 10, stars: 3, isReplay: true, isHard: true), 13)
        XCTAssertEqual(FormulaHost.dailyCoins(streakBefore: 3), 80)
        XCTAssertEqual(FormulaHost.giftCoins, 30)
        XCTAssertEqual(FormulaHost.litRoomCount(highestWon: 70), 4)
        XCTAssertEqual(FormulaHost.familyGiftCoins(index: 4), 200)
    }
}

private enum FormulaHost: BooEconomyFormulas {}
