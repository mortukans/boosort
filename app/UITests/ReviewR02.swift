import StoreKitTest
import XCTest

/// The checks of RETEST.md, part A, with real touches. Every check writes PASS or FAIL lines to notes.txt.
extension ReviewVideos {
    private func check(_ id: String, _ isRight: Bool, _ what: String) {
        note("\(isRight ? "PASS" : "FAIL") \(id): \(what)")
        if !isRight { keep("FAIL-\(id)") }
        XCTAssertTrue(isRight, "\(id): \(what)")
    }

    /// A test save that starts at this level, on Home.
    private func home(at level: Int, _ more: [String] = []) {
        launch(["-testSave", "-fresh", "-atLevel", "\(level)"] + more, keepsLog: false)
        pause(2.5); tap(CGPoint(x: 195, y: 633)); pause(1.8)
    }

    /// The same save again, straight into a level or screen.
    private func reopen(_ shot: String, _ more: [String] = []) {
        launch(["-testSave", "-shot", shot] + more, keepsLog: true)
    }

    private func hasEvent(_ text: String, from index: Int = 0) -> Bool {
        return events(from: index).contains { $0.contains(text) }
    }

    private func waitForEvent(_ text: String, from index: Int = 0, seconds: Double) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if hasEvent(text, from: index) { return true }
            pause(0.05)
        }
        return false
    }

    // MARK: A2

    func testR02_A2_WinAndTapPauseOrArrow() {
        home(at: 5)
        press("Play level 5")
        guard waitForBoard(level: 5) else { return XCTFail("no board") }
        let pauseButton = place(of: "Paused") ?? CGPoint(x: 38, y: 90)
        let arrow = place(of: "Restart") ?? CGPoint(x: 352, y: 90)
        record("A2-win-and-pause-or-arrow")
        for level in 5...14 {
            if level > 5 { guard waitForBoard(level: level) else { return XCTFail("no board \(level)") } }
            pause(1.2)
            if hasEvent(" panel twist", from: max(0, events(from: 0).count - 6)) { press("Got it"); pause(1) }
            let before = events(from: 0).count
            playToTheEnd()
            taps(level % 2 == 0 ? [arrow, arrow, arrow] : [pauseButton, pauseButton, pauseButton], every: 0.15)
            let isWon = waitForPanel("win", seconds: 25)
            let started = events(from: before).filter { $0.contains("level_started") }.count
            check("B-002 B-003", isWon && started == 0 && hasEvent("level_won level=\(level)", from: before),
                  "level \(level), \(level % 2 == 0 ? "arrow" : "Pause") right after the last move: won")
            pause(3.2)
            if hasEvent("sheet pass-auto", from: before) { press("Close"); pause(1.5) }
            pressNext()
            pause(0.5)
        }
        stopRecording()
    }

    func testR02_A2_WinAndKill() {
        home(at: 6)
        record("A2-win-and-kill")
        for level in 6...8 {
            press("Play level \(level)")
            guard waitForBoard(level: level) else { return XCTFail("no board \(level)") }
            pause(1.2)
            playToTheEnd()
            pause(0.5)
            app.terminate()
            launch(["-testSave"], keepsLog: true)
            pause(2.5); tap(CGPoint(x: 195, y: 633)); pause(2)
            check("B-002", place(of: "Play level \(level + 1)") != nil, "level \(level), app killed 0.5 s after the last move: won")
        }
        stopRecording()
    }

    // MARK: A3

    func testR02_A3_EndlessRun() {
        launch(["-testSave", "-fresh", "-atLevel", "30", "-shot", "endless"], keepsLog: false)
        pause(3)
        record("A3-endless-run")
        press("Light the candle")
        guard waitForPlan() else { return XCTFail("no board") }
        pause(1)
        play("win", first: 2)
        if let undo = place(of: "Undo") { tap(undo); pause(1); tap(undo); pause(1) }
        lastPlan = 0
        playToTheEnd()
        pause(5)
        let first = json("board.json")
        keep("A3-1-second-board")
        app.terminate(); pause(1)
        reopen("endless"); pause(3)
        keep("A3-2-start-screen-after-kill")
        let best = first?["score"] as? Int ?? -1
        check("B-005", app.descendants(matching: .any)["Best run: \(best)"].exists, "the start screen shows the new best \(best)")
        press("Light the candle")
        guard waitForPlan() else { return XCTFail("the run did not come back") }
        pause(1.5)
        keep("A3-3-run-is-back")
        let second = json("board.json")
        check("B-005 B-013", first?["jars"] as? [[Double]] != nil && first?["score"] as? Int == second?["score"] as? Int
              && first?["wax"] as? Int == second?["wax"] as? Int && (second?["score"] as? Int ?? 0) > 0,
              "score \(second?["score"] ?? "-"), wax \(second?["wax"] ?? "-") after the kill, was \(first?["score"] ?? "-"), \(first?["wax"] ?? "-")")
        check("B-010", second?["undos"] as? Int == 1, "undos on board 2: \(second?["undos"] ?? "-"), 2 of 3 were used on board 1")
        // Burn the candle: a ghost to and fro between two free jars.
        burn()
        check("B-005", waitForPanel("over", seconds: 20), "the candle is out: panel")
        pause(1.5); keep("A3-4-candle-out")
        app.terminate(); pause(1)
        reopen("endless"); pause(3)
        press("Light the candle")
        check("B-005", waitForPanel("over", seconds: 30), "killed at the panel: the same panel comes back")
        pause(1.5); keep("A3-5-panel-is-back")
        let before = events(from: 0).count
        press("Play again")
        pause(4)
        let counted = events(from: before).filter { $0.contains("endless_finished") }.count
        check("B-005", counted == 1, "Play again: the run was counted \(counted) time(s)")
        keep("A3-6-new-run")
        stopRecording()
    }

    /// Moves the top ghosts of one jar to and fro between two empty jars until the run ends.
    private func burn() {
        guard let now = json("board.json"), let heights = now["heights"] as? [Int] else { return note("no heights") }
        let empty = heights.indices.filter { heights[$0] == 0 }
        guard empty.count >= 2, let source = heights.indices.first(where: { heights[$0] > 0 }) else { return note("no empty jars") }
        pourOnBoard([[source, empty[0]]])
        for turn in 0..<75 where !events(from: eventsRead).contains(where: { $0.contains(" panel over") }) {
            pourOnBoard([turn % 2 == 0 ? [empty[0], empty[1]] : [empty[1], empty[0]]])
            if (json("board.json")?["wax"] as? Int ?? 99) <= 2 { pause(1.3) }
        }
    }

    // MARK: A4

    func testR02_A4_StuckKillRevive() {
        launch(["-testSave", "-fresh", "-atLevel", "60", "-shot", "level-60"], keepsLog: false)
        guard waitForBoard(level: 60) else { return XCTFail("no board") }
        record("A4-stuck-kill-revive")
        pause(1.5)
        pourOnBoard([[6, 9], [6, 8]])
        _ = waitForPanel("fail", seconds: 20); pause(1.5)
        app.terminate(); pause(1)
        reopen("level-60")
        check("B-009", waitForPanel("fail", seconds: 30), "stuck, killed, opened again: the panel is back")
        pause(1.5); keep("A4-1-panel-is-back")
        check("B-009", app.buttons["Extra jar for 150"].exists, "with both extra jar buttons")
        pressOnPanel("Extra jar")
        _ = waitForPanel("none", seconds: 20); pause(3)
        keep("A4-2-revived")
        press("Paused"); pause(1); press("Home"); pause(2)
        press("Play level 60")
        pause(4)
        keep("A4-3-back-on-the-board")
        let jars = (json("board.json")?["jars"] as? [[Double]] ?? []).count
        check("B-011 B-014", jars == 11, "the extra jar of the revive is still there: \(jars) jars")
        pourOnBoard([[6, 10]])
        check("B-014", waitForPanel("fail", seconds: 20), "stuck again")
        pause(1.5); keep("A4-4-second-fail")
        check("B-014", !app.buttons["Extra jar for 150"].exists, "no second revive after leaving and coming back")
        let before = events(from: 0).count
        press("Try again"); pause(3)
        check("R01-15", !hasEvent(" ad_", from: before), "Try again after a revive: no ad decision in the log")
        stopRecording()
    }

    // MARK: A6

    func testR02_A6_ThreeHalfPlayedLevels() {
        launch(["-testSave", "-fresh", "-atLevel", "70"], keepsLog: false)
        pause(2)
        record("A6-half-played-levels")
        func open(_ level: Int) -> Int {
            reopen("level-\(level)")
            guard waitForBoard(level: level) else { XCTFail("no board \(level)"); return -1 }
            pause(1.2)
            return board().moves
        }
        for level in [20, 12, 45] {
            _ = open(level)
            play("win", first: 2)
            pause(1)
        }
        check("B-012", open(9) == 0, "level 9 only looked at")
        check("B-012", open(20) == 2, "level 20 still has its 2 moves")
        check("B-012", open(12) == 2, "level 12 still has its 2 moves")
        check("B-012", open(45) == 2, "level 45 still has its 2 moves")
        // A fourth one: level 20 was saved first.
        _ = open(33); play("win", first: 2); pause(1)
        check("B-012", open(20) == 0, "after a fourth level the oldest (20) is gone")
        check("B-012", open(33) == 2 && open(12) == 2, "the others are there")
        stopRecording()
    }

    func testR02_A6_DailyComesBack() {
        launch(["-testSave", "-fresh", "-atLevel", "8", "-shot", "daily"], keepsLog: false)
        pause(3); record("A6-daily-comes-back")
        press("Play tonight's puzzle")
        guard waitForPlan() else { return XCTFail("no board") }
        pause(1); play("win", first: 5); pause(1)
        app.terminate(); pause(1)
        reopen("daily"); pause(3); press("Play tonight's puzzle")
        guard waitForPlan() else { return XCTFail("no board") }
        pause(1)
        check("B-013", board().moves == 5, "Daily Haunt after a kill: \(board().moves) of 5 moves")
        lastPlan = 0
        playToTheEnd(); _ = waitForPanel("win", seconds: 30); pause(2); keep("state-daily-won")
        check("B-046", app.descendants(matching: .any)["1 day in a row"].exists, "1 day in a row")
        stopRecording()
    }

    // MARK: A7

    func testR02_A7_FastTaps() {
        home(at: 13)
        press("Play level 13")
        guard waitForBoard(level: 13) else { return XCTFail("no board") }
        pause(1.2)
        record("A7-fast-taps")
        if let hint = place(of: "Hint") { taps(Array(repeating: hint, count: 4), every: 0.12) }
        pause(3); keep("A7-1-four-taps-on-hint")
        let used = events(from: 0).filter { $0.contains("hint_used") }.count
        check("B-021", used == 1 && !hasEvent("sheet need-hints"), "4 fast taps on Hint used \(used)")
        stopRecording()
        launch(["-preview", "-shot", "need-more", "-coins", "1000"], keepsLog: false)
        pause(4)
        if let buy = place(of: "3 for 100") { taps([buy, buy, buy], every: 0.12) }
        pause(2.5)
        let paid = events(from: 0).filter { $0.contains("coins_spent") }
        check("R01-09", paid.count == 1, "fast taps on 3 for 100 paid \(paid.count) time(s)")
        keep("A7-2-after-buying")
    }

    // MARK: A8 and others

    /// Google does not answer (debug switch): no win may wait long.
    func testR02_A8_NoAnswerFromGoogle() {
        app.terminate()
        launch(["-consentSilent"], keepsLog: false)
        pause(3); record("A8-google-does-not-answer")
        tap(CGPoint(x: 195, y: 633))
        guard waitForBoard(level: 1), let jars = plan()?.jars else { return XCTFail("no board") }
        pause(2)
        for jar in [0, 2, 1, 0, 2, 1] { tap(jars[jar]); pause(1.2) }
        for level in 1...5 {
            if level > 1 {
                guard waitForBoard(level: level) else { return XCTFail("no board \(level)") }
                pause(1.2); playToTheEnd()
            }
            let won = Date()
            let isShown = waitForPanel("win", seconds: 30)
            check("B-006", isShown && Date().timeIntervalSince(won) < 6, String(format: "level %d: win panel after %.1f s", level, Date().timeIntervalSince(won)))
            pause(1.5)
            let before = events(from: 0).count
            let start = Date()
            press("Next")
            let isAway = waitForEvent(" route ", from: before, seconds: 30)
            check("B-006", isAway && Date().timeIntervalSince(start) < 13, String(format: "level %d: next screen %.1f s after Next", level, Date().timeIntervalSince(start)))
            if level == 3 { pause(3); keep("A8-home-after-level-3"); press("Play level 4") }
        }
        stopRecording()
    }

    func testR02_RoomLightsUp() {
        home(at: 3)
        press("Play level 3")
        guard waitForBoard(level: 3) else { return XCTFail("no board") }
        pause(1.5); record("B-017-room-lights-up")
        playToTheEnd()
        _ = waitForPanel("win", seconds: 30); pause(2)
        press("Next"); pause(0.9); keep("B-017-1"); pause(0.4); keep("B-017-2"); pause(3); keep("B-017-3")
        press("Map"); pause(1.5); press("Home"); pause(1); keep("B-017-4-second-time"); pause(2)
        stopRecording()
    }

    func testR02_NoWayOut() {
        home(at: 70)
        press("Play level 70")
        guard waitForBoard(level: 70) else { return XCTFail("no board") }
        record("B-032-no-way-out")
        pause(1.2)
        pourOnBoard([[4, 7], [4, 6], [5, 8]])
        pause(2)
        let pauseButton = CGPoint(x: 38, y: 90)
        press("Hint"); pause(4)
        keep("no-way-out")
        let before = events(from: 0).count
        tap(CGPoint(x: 352, y: 90)); pause(1)
        check("B-032", !hasEvent("level_started", from: before), "Restart does not answer under the offer")
        _ = pauseButton
        if place(of: "Take it back") == nil, place(of: "Take them back") == nil { press("Hint"); pause(4) }
        press(place(of: "Take it back") != nil ? "Take it back" : "Take them back"); pause(2)
        check("B-032", board().moves < 3, "moves after taking back: \(board().moves)")
        stopRecording()
    }

    func testR02_After300() {
        home(at: 300)
        press("Play level 300")
        guard waitForBoard(level: 300) else { return XCTFail("no board") }
        pause(2); playToTheEnd()
        _ = waitForPanel("win", seconds: 60)
        record("B-019-after-300")
        pause(1.5); press("Next"); pause(3); keep("B-019-1-all-night-long")
        let before = events(from: 0).count
        press("Back"); pause(2.5); keep("B-019-2-back")
        check("B-019", !hasEvent("level_started", from: before), "Back from All Night Long does not open level 300")
        press("Map"); pause(3); keep("B-020-map-300")
        stopRecording()
    }

    func testR02_ExtraJarBeforeFirstMove() {
        home(at: 13)
        press("Play level 13")
        guard waitForBoard(level: 13) else { return XCTFail("no board") }
        record("B-011-extra-jar")
        pause(1.2); press("Extra jar"); pause(2)
        press("Paused"); pause(1); press("Home"); pause(2); press("Play level 13"); pause(4)
        let jars = (json("board.json")?["jars"] as? [[Double]] ?? []).count
        check("B-011", jars == 8, "level 13 has 7 jars and the extra one: \(jars)")
        keep("B-011-back")
        stopRecording()
    }

    func testR02_MenusFilm() {
        home(at: 84)
        record("B-073-home-and-house")
        pause(15); mark("Home for 15 s")
        press("House"); pause(15); mark("House for 15 s")
        press("Map"); pause(2)
        for _ in 0..<8 { _ = ReviewTouch.drag(from: CGPoint(x: 195, y: 620), to: CGPoint(x: 195, y: 200), seconds: 0.35); pause(0.5) }
        mark("Map scrolled down: the picture follows the chapter"); pause(1.5); keep("B-062-map-scrolled")
        for _ in 0..<12 { _ = ReviewTouch.drag(from: CGPoint(x: 195, y: 250), to: CGPoint(x: 195, y: 720), seconds: 0.12); pause(0.35) }
        pause(1); keep("B-018-scrolled-up-fast")
        for _ in 0..<9 { _ = ReviewTouch.drag(from: CGPoint(x: 195, y: 700), to: CGPoint(x: 195, y: 220), seconds: 0.12); pause(0.35) }
        pause(1); keep("B-018-scrolled-down-fast")
        stopRecording()
        home(at: 84)
        press("House"); pause(2)
        record("B-057-buy-an-item")
        tap(CGPoint(x: 150, y: 315)); pause(2); keep("B-057-0-room")
        press("80", orContains: "80"); pause(0.7); keep("B-057-1"); pause(3); keep("B-057-2")
        stopRecording()
        launch(["-preview", "-noAds", "-shot", "gift"], keepsLog: false)
        pause(3); press("Get double"); pause(1); keep("B-030-1-waiting"); pause(6); keep("B-030-2-no-video")
        press("Collect"); pause(0.8); keep("B-056-coins-message")
    }

    // MARK: Google's form is asked once

    /// Real first start, the form is answered after level 3, then the app is started again four times.
    func testR02_ConsentOnce() {
        test01_FirstStart()
        for round in 1...4 { relaunch("same install, start \(round)") }
    }

    /// A second test run installs the app again over the old one, like an update.
    func testR02_ConsentAfterUpdate() { relaunch("after an update") }

    private func relaunch(_ what: String) {
        app.terminate(); pause(1)
        launch([], keepsLog: true); pause(9)
        let states = events(from: 0).filter { $0.contains("consent state") }.suffix(2)
        let isKept = states.last?.contains("asked=true") == true && states.last?.contains("status=2") == false
            && states.last?.contains("status=1") == false
        check("CONSENT", isKept, "\(what): " + states.joined(separator: " / "))
    }

    // MARK: Points without a film of their own

    func testR02_AdPauseAfterKill() {
        home(at: 10); press("Play level 10")
        guard waitForBoard(level: 10) else { return XCTFail("no board") }
        pause(1.2); playToTheEnd(); _ = waitForPanel("win", seconds: 25)
        let first = events(from: 0).last { $0.contains("ad_shown") } ?? "no ad"
        app.terminate()
        launch(["-testSave"], keepsLog: true)
        pause(2.5); tap(CGPoint(x: 195, y: 633)); pause(1.5); press("Play level 11")
        guard waitForBoard(level: 11) else { return XCTFail("no board 11") }
        pause(1); if place(of: "Got it") != nil { press("Got it"); pause(1) }
        let before = events(from: 0).count
        playToTheEnd(); _ = waitForPanel("win", seconds: 25)
        let second = events(from: before).last { $0.contains(" ad_") } ?? "no decision"
        check("B-067", first.contains("ad_shown") && second.contains("tooSoon"), "before the kill: \(first), after it: \(second)")
    }

    func testR02_FamilyCountsAtOnce() {
        home(at: 5); press("Play level 5")
        guard waitForBoard(level: 5), let plan = plan() else { return XCTFail("no board") }
        pause(1.2)
        func ghosts() -> Int { return (json("board.json")?["heights"] as? [Int] ?? []).reduce(0, +) }
        let all = ghosts()
        for move in plan.win {
            taps([plan.jars[move[0]], plan.jars[move[1]]], every: 0.32)
            pause(0.45)
            if ghosts() < all { break }
        }
        app.terminate(); pause(1)
        reopen("families"); pause(3); keep("R01-08-families")
        let counted = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '1 freed'")).count
        check("R01-08", counted > 0, "a family was freed, the app killed at once: \(counted) label(s) with 1 freed")
    }

    func testR02_EndlessStuck() {
        launch(["-testSave", "-fresh", "-atLevel", "60", "-shot", "endless", "-stuckPlan"], keepsLog: false)
        pause(3); press("Light the candle")
        guard waitForPlan() else { return XCTFail("no board") }
        pause(1.2); play("stuck")
        let isOpen = waitForPanel("over", seconds: 25); pause(1.5); keep("R01-14-stuck-with-wax")
        check("R01-14", isOpen && app.descendants(matching: .any)["All jammed up"].exists,
              "stuck with wax \(json("board.json")?["wax"] ?? "-"): the title says All jammed up")
    }

    func testR02_LessMotion() {
        home(at: 84); press("Settings"); pause(1.5)
        let row = app.switches.matching(NSPredicate(format: "label CONTAINS 'Less motion'")).firstMatch
        guard row.exists else { keep("not-found-less-motion"); return XCTFail("no switch") }
        tap(CGPoint(x: row.frame.maxX - 30, y: row.frame.midY)); pause(1); keep("B-033-switch")
        press("Back"); pause(2)
        for name in ["Home", "House", "Map"] {
            press(name); pause(3)
            let one = XCUIScreen.main.screenshot().pngRepresentation; keep("B-033-\(name)-1"); pause(2.5)
            let two = XCUIScreen.main.screenshot().pngRepresentation; keep("B-033-\(name)-2")
            check("B-033", one == two, "\(name) stands still for 2.5 s")
        }
    }

    func testR02_ShopAndEvents() {
        launch(["-testSave", "-fresh", "-atLevel", "60", "-shot", "shop"], keepsLog: false)
        pause(3)
        for part in 1...3 {
            _ = ReviewTouch.drag(from: CGPoint(x: 195, y: 620), to: CGPoint(x: 195, y: 230), seconds: 0.5)
            pause(1); keep("B-026-shop-\(part)")
        }
        reopen("level-60")
        guard waitForBoard(level: 60) else { return XCTFail("no board") }
        pause(1.5)
        play("win", first: 1); pause(0.8)
        press("Undo"); pause(0.8)
        press("Restart"); pause(2.5)
        pourOnBoard([[6, 9], [6, 8]])
        _ = waitForPanel("fail", seconds: 20)
        for name in ["undo", "restart", "level_stuck"] {
            let count = events(from: 0).filter { $0.contains("analytics \(name)") }.count
            check("B-076", count == 1, "\(name) sent \(count) time(s)")
        }
    }

    // MARK: Prices and purchases, with Apple's local test shop. No account, no money.

    func testR02_Prices() throws {
        let shop = try SKTestSession(configurationFileNamed: "Products")
        shop.resetToDefaultState()
        shop.disableDialogs = true
        shop.clearTransactions()
        launch(["-testSave", "-fresh", "-atLevel", "8", "-shot", "pass"], keepsLog: false)
        pause(5); keep("B-049-pass-with-prices")
        let privacy = app.buttons["Privacy"].firstMatch
        let height = app.frame.height
        check("B-049", privacy.exists && privacy.frame.maxY <= height, "links end at \(Int(privacy.frame.maxY)) of \(Int(height))")
        reopen("shop"); pause(4); keep("B-039-shop-with-prices")
        func button(_ part: String) -> XCUIElement {
            return app.buttons.matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
        }
        check("B-039", button("1.99").exists, "the shop shows prices")
        guard button("1.99").exists else { return }
        let coins = events(from: 0).count
        tap(CGPoint(x: button("1.99").frame.midX, y: button("1.99").frame.midY)); pause(5); keep("SHOP-after-500-coins")
        note("coins: " + events(from: coins).joined(separator: " // "))
        check("SHOP", hasEvent("coins_earned amount=500", from: coins), "500 coins bought once: "
              + "\(events(from: coins).filter { $0.contains("amount=500") }.count)")
        tap(CGPoint(x: button("7.99").frame.midX, y: button("7.99").frame.midY)); pause(5); keep("SHOP-after-remove-ads")
        check("SHOP", !button("7.99").exists, "Remove ads bought: no price any more")
        reopen("level-8")
        guard waitForBoard(level: 8) else { return XCTFail("no board") }
        pause(1.5); let before = events(from: 0).count
        playToTheEnd(); _ = waitForPanel("win", seconds: 25); pause(1); keep("SHOP-win-without-ads")
        check("SHOP", !hasEvent("ad_shown", from: before), "no ad after a win with Remove ads")
        reopen("pass"); pause(4)
        press("Start 7 days free", orContains: "7 days free"); pause(5); keep("SHOP-after-pass")
        reopen("shop"); pause(4); keep("SHOP-with-pass")
        note("events: " + events(from: 0).suffix(8).joined(separator: " // "))
        launch(["-testSave"], keepsLog: true)
        pause(2.5); tap(CGPoint(x: 195, y: 633)); pause(1); keep("B-061-pass-coins")
        app.terminate()
        // The next test must not start with a pass.
        shop.clearTransactions()
        pause(1)
    }

    /// The pass opens by itself after the third ad and is closed: is Next where iOS says it is?
    func testR02_PassNextPlace() {
        home(at: 5); press("Play level 5")
        for level in 5...13 {
            guard waitForBoard(level: level) else { return }
            pause(1.2)
            if hasEvent(" panel twist", from: max(0, events(from: 0).count - 6)) { press("Got it"); pause(1) }
            let before = events(from: 0).count
            playToTheEnd(); _ = waitForPanel("win", seconds: 25); pause(3.2)
            if hasEvent("sheet pass-auto", from: before) {
                press("Close"); pause(1.5)
                note("frames: " + app.buttons.allElementsBoundByIndex.map { "\($0.label) \($0.frame.integral)" }.joined(separator: " | "))
                let next = place(of: "Next") ?? .zero, double = place(of: "Double coins") ?? .zero
                check("NEXT", abs(double.y - next.y - 78) < 6, "iOS says Next is at \(Int(next.y)), Double coins at \(Int(double.y))")
                press("Next")
                check("NEXT", waitForEvent(" route play", from: before + 1, seconds: 8), "Next goes on")
                return
            }
            pressNext()
        }
    }
}
