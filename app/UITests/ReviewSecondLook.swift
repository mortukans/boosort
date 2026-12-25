import StoreKitTest
import XCTest

/// 25 December 2026, second look: a real full-screen page as the ad, and purchases with Apple's local test shop.
extension ReviewVideos {
    private func check(_ id: String, _ isRight: Bool, _ what: String) {
        note("\(isRight ? "PASS" : "FAIL") \(id): \(what)")
        if !isRight { keep("FAIL-\(id)") }
        XCTAssertTrue(isRight, "\(id): \(what)")
    }

    private func count(_ text: String, from index: Int = 0) -> Int {
        return events(from: index).filter { $0.contains(text) }.count
    }

    private func button(_ part: String) -> XCUIElement {
        return app.buttons.matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    private func hit(_ part: String) {
        let frame = button(part).frame
        guard button(part).exists, frame.width > 0 else { return note("BUTTON NOT FOUND: \(part)") }
        tap(CGPoint(x: frame.midX, y: frame.midY))
    }

    private func wait(_ seconds: Double, _ isTrue: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end { if isTrue() { return true }; pause(0.3) }
        return isTrue()
    }

    private func leaveAndComeBack() {
        XCUIDevice.shared.press(.home); pause(2); app.activate(); pause(1)
    }

    /// The revive video covers the lost board, and the player even leaves the app during it.
    func testS1_ReviveUnderAPage() {
        launch(["-testSave", "-fresh", "-atLevel", "60", "-shot", "level-60", "-adPage"], keepsLog: false)
        guard waitForBoard(level: 60) else { return XCTFail("no board") }
        pause(1.5); pourOnBoard([[6, 9], [6, 8]])
        check("S1", waitForPanel("fail", seconds: 20), "stuck"); pause(1.5)
        let before = events(from: 0).count
        pressOnPanel("Extra jar"); pause(2.5); keep("S1-the-page")
        leaveAndComeBack()
        check("S1", wait(20) { count("panel none", from: before) == 1 }, "revived once after the page"); pause(3)
        keep("S1-revived")
        let started = count("level_started")
        // Out and in again: board.json is only written after a change on the board.
        press("Paused"); pause(1); press("Home"); pause(2); press("Play level 60"); pause(4)
        let jars = (json("board.json")?["jars"] as? [[Double]] ?? []).count
        check("S1", jars == 11, "one extra jar: \(jars) jars")
        check("S1", count("app_opened") == 1 && started == 1
              && count("kind=app_open", from: before) == 0, "nothing started again: \(events(from: before))")
        lastPlan = 0; _ = waitForPlan(); playToTheEnd()
        check("S1", waitForPanel("win", seconds: 40), "the board still takes touches and is won")
    }

    /// The ad after a win, and the ad after an absence on the board.
    func testS1_WinAndAbsenceUnderAPage() {
        let clock = folder.appendingPathComponent("clock")
        func at(_ seconds: Double) { try? "\(seconds)".write(to: clock, atomically: true, encoding: .utf8); pause(1.5) }
        at(0)
        launch(["-testSave", "-fresh", "-atLevel", "8", "-shot", "level-8", "-adPage"], keepsLog: false)
        guard waitForBoard(level: 8) else { return XCTFail("no board") }
        pause(1.5); playToTheEnd()
        check("S1", waitForPanel("win", seconds: 40), "won"); pause(2.5); keep("S1-win-after-the-page")
        check("S1", count("ad_shown kind=interstitial") == 1 && count("level_won") == 1 && count("coins_earned") == 1,
              "one ad, one win, paid once")
        pressNext()
        guard waitForBoard(level: 9) else { return XCTFail("no level 9") }
        pause(1.5); play("win", first: 1); at(2 * 86_400)
        let before = events(from: 0).count
        XCUIDevice.shared.press(.home); pause(2); at(2 * 86_400 + 3 * 3_600)
        app.activate(); pause(11); keep("S1-after-absence")
        check("S1", count("ad_shown kind=app_open", from: before) == 1, "the ad after an absence")
        check("S1", count("app_opened") == 1 && count("level_started") == 2 && count(" route ", from: before) == 0,
              "nothing started again: \(events(from: before))")
        at(0)
    }

    /// A tried-out style survives the page of its own video.
    func testS1_TryOutUnderAPage() {
        launch(["-testSave", "-fresh", "-atLevel", "60", "-shot", "shop", "-adPage"], keepsLog: false)
        pause(3)
        for _ in 0..<2 { _ = ReviewTouch.drag(from: CGPoint(x: 195, y: 620), to: CGPoint(x: 195, y: 230), seconds: 0.5); pause(1) }
        press("600"); pause(1.5); press("Try it once")
        check("S1", waitForBoard(level: 60), "the level opens after the video"); pause(2); keep("S1-honey-jars")
    }

    // MARK: Purchases

    private func testShop() throws -> SKTestSession {
        let shop = try SKTestSession(configurationFileNamed: "Products")
        shop.resetToDefaultState()
        shop.disableDialogs = true
        shop.clearTransactions()
        pause(1.5)
        return shop
    }

    func testS2_Purchases() throws {
        let shop = try testShop()
        launch(["-testSave", "-fresh", "-atLevel", "8", "-shot", "shop"], keepsLog: false)
        check("S2", wait(15) { button("1.99").exists }, "prices")
        hit("1.99")
        check("S2", wait(15) { count("amount=500") == 1 }, "500 coins"); pause(1)
        app.terminate(); pause(1)
        launch(["-testSave", "-shot", "shop"], keepsLog: true)
        _ = wait(15) { button("1.99").exists }; pause(3)
        check("S2", count("amount=500") == 1, "closed and opened again: not paid twice")
        // A parent has to say yes.
        shop.askToBuyEnabled = true
        hit("4.99"); pause(4); keep("S2-waiting")
        check("S2", count("amount=1500") == 0, "waiting for approval: nothing paid yet")
        if let waiting = shop.allTransactions().first(where: { $0.pendingAskToBuyConfirmation }) {
            try shop.approveAskToBuyTransaction(identifier: waiting.identifier)
            check("S2", wait(15) { count("amount=1500") == 1 }, "approved later: 1500 coins, once")
        } else {
            check("S2", false, "no waiting purchase in the test shop")
        }
        shop.askToBuyEnabled = false
        // Remove Ads, then the money back.
        hit("7.99")
        check("S2", wait(15) { !button("7.99").exists }, "Remove Ads bought")
        if let bought = shop.allTransactions().first(where: { $0.productIdentifier.hasSuffix("removeads.forever") }) {
            try shop.refundTransaction(identifier: bought.identifier)
            check("S2", wait(15) { button("7.99").exists }, "refunded: offered again")
        }
        app.terminate(); shop.clearTransactions(); pause(1)
    }

    /// iOS never answers a purchase: the player can leave, and buy again a minute later.
    func testS2_PurchaseWithoutAnswer() throws {
        let shop = try testShop()
        launch(["-testSave", "-fresh", "-atLevel", "8", "-shot", "pass", "-purchaseHangs"], keepsLog: false)
        check("S2", wait(15) { button("Start 7 days free").exists }, "prices"); pause(1)
        hit("Start 7 days free"); pause(2)
        press("Close"); pause(1.5); keep("S2-pass-closed")
        check("S2", count("purchase_started") == 1 && count("sheet none") == 1, "the pass screen closes while the purchase hangs")
        let before = events(from: 0).count
        press("Home"); pause(2); keep("S2-home")
        check("S2", count("route home", from: before) == 1, "the tabs work"); press("Shop"); pause(62)
        hit("1.99")
        check("S2", wait(15) { count("amount=500") == 1 }, "a minute later the next purchase works")
        app.terminate(); shop.clearTransactions(); pause(1)
    }
}
