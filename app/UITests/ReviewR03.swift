import StoreKitTest
import XCTest

/// Review round R03: a random player, and the clock. Every check writes PASS or FAIL lines to notes.txt.
extension ReviewVideos {
    private func check(_ id: String, _ isRight: Bool, _ what: String) {
        note("\(isRight ? "PASS" : "FAIL") \(id): \(what)")
        if !isRight { keep("FAIL-\(id)") }
        XCTAssertTrue(isRight, "\(id): \(what)")
    }

    private func found(_ text: String, from index: Int = 0) -> [String] {
        return events(from: index).filter { $0.contains(text) }
    }

    /// Moves the game's clock. Zero is the real time.
    private func clock(_ seconds: TimeInterval) {
        try? "\(seconds)".write(to: folder.appendingPathComponent("clock"), atomically: true, encoding: .utf8)
    }

    // MARK: Random play

    /// Fast random touches on the jars and boosters of one board after the other. Then a rest, and the game compares
    /// every ghost on the screen with the rules' state (BooBoardScene.mismatch).
    func testR03_MonkeyBoards() {
        monkey(levels: [2, 12, 40, 60, 110], seconds: 35)
    }

    func testR03_MonkeyLateBoards() {
        monkey(levels: [130, 160, 230, 270, 290], seconds: 35)
    }

    private func monkey(levels: [Int], seconds: Double) {
        for level in levels {
            launch(["-testSave", "-fresh", "-atLevel", "\(level)", "-shot", "level-\(level)", "-noPlan", "-coins", "5000"], keepsLog: false)
            pause(4)
            for name in ["Got it"] where app.buttons[name].exists { press(name); pause(1) }
            let end = Date().addingTimeInterval(seconds)
            var touches = 0
            while Date() < end {
                let jars = (json("board.json")?["jars"] as? [[Double]] ?? []).map { CGPoint(x: $0[0], y: $0[1]) }
                guard !jars.isEmpty else { pause(1); continue }
                var points: [CGPoint] = []
                for _ in 0..<12 {
                    switch Int.random(in: 0..<100) {
                    case 0..<82: points.append(jars.randomElement() ?? .zero)
                    case 82..<92: points.append(CGPoint(x: 81, y: 700))   // undo
                    case 92..<95: points.append(CGPoint(x: 195, y: 700))  // hint
                    case 95..<97: points.append(CGPoint(x: 309, y: 700))  // extra jar
                    default: points.append(CGPoint(x: Double.random(in: 60...330), y: Double.random(in: 170...640)))
                    }
                }
                taps(points, every: [0.05, 0.09, 0.16, 0.3].randomElement() ?? 0.1)
                touches += points.count
                // A panel in the way (stuck, won, need more): tap its middle and its X.
                if touches % 60 == 0 { taps([CGPoint(x: 356, y: 200), CGPoint(x: 195, y: 520), CGPoint(x: 195, y: 578)], every: 0.4); pause(0.6) }
            }
            // Put a ghost that is still picked up back, so the whole board can be compared.
            tap(CGPoint(x: 195, y: 640)); pause(5)
            keep("monkey-\(level)")
            let faults = found("MISMATCH")
            check("MONKEY", app.state == .runningForeground && faults.isEmpty,
                  "level \(level): \(touches) random touches, \(faults.count) wrong boards. \(faults.first ?? "")")
        }
    }

    /// Random touches everywhere, starting on Home.
    func testR03_MonkeyEverywhere() {
        launch(["-testSave", "-fresh", "-atLevel", "84", "-noPlan", "-coins", "5000"], keepsLog: false)
        pause(3); tap(CGPoint(x: 195, y: 633)); pause(2)
        let end = Date().addingTimeInterval(240)
        var touches = 0
        while Date() < end {
            if app.state != .runningForeground {
                // A link opened Safari or Mail: come back like a player.
                note("left the game after \(touches) touches: \(found("route").last ?? "") \(found("sheet").last ?? "")")
                guard app.state != .notRunning else { break }
                app.activate(); pause(1.5)
            }
            var points = (0..<8).map { _ in CGPoint(x: Double.random(in: 10...380), y: Double.random(in: 60...830)) }
            // The way back, so it does not stay in one corner.
            points.append(CGPoint(x: 38, y: 75))
            points.append(CGPoint(x: Double(39 + 78 * Int.random(in: 0..<5)), y: 780))
            taps(points, every: [0.08, 0.15, 0.3].randomElement() ?? 0.15)
            touches += points.count
            if Int.random(in: 0..<4) == 0 {
                _ = ReviewTouch.drag(from: CGPoint(x: 195, y: 600), to: CGPoint(x: 195, y: Double.random(in: 150...800)), seconds: 0.2)
            }
        }
        if app.state != .runningForeground, app.state != .notRunning { app.activate() }
        pause(4); keep("monkey-everywhere")
        let places = Set(found(" route ").map { $0.components(separatedBy: "route ").last?.prefix(8) ?? "" })
        check("MONKEY", app.state == .runningForeground && found("MISMATCH").isEmpty && places.count > 5,
              "\(touches) random touches, screens \(places.sorted()), wrong boards \(found("MISMATCH").count)")
    }

    // MARK: Midnight

    private func openHaunt() -> Bool {
        press("Play tonight's puzzle")
        return waitForPlan()
    }

    /// B-028, B-029, T63, T64, T65, B-036
    func testR03_Midnight() {
        clock(0)
        launch(["-testSave", "-fresh", "-atLevel", "20"], keepsLog: false)
        pause(2.5); tap(CGPoint(x: 195, y: 633)); pause(2)
        let calendar = Calendar.current
        let midnight = calendar.startOfDay(for: Date()).addingTimeInterval(86_400)
        func at(_ day: Int, _ secondsAfterMidnight: Double) {
            let wanted = calendar.date(byAdding: .day, value: day, to: midnight)!.addingTimeInterval(secondsAfterMidnight)
            clock(wanted.timeIntervalSince(Date())); pause(1.2)
        }
        func seen(_ text: String) -> Bool {
            return app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.exists
        }
        // Night 1, solved before midnight.
        at(0, -7200)
        press("Daily Haunt", orContains: "Daily Haunt"); pause(2)
        guard openHaunt() else { return XCTFail("no board") }
        pause(1); playToTheEnd(); _ = waitForPanel("win", seconds: 30); pause(1.5)
        check("T63", seen("1 day in a row"), "first night: 1 day in a row")
        press("Home"); pause(2)
        press("Daily Haunt", orContains: "Daily Haunt"); pause(2); keep("midnight-1-solved")
        let solved = !app.buttons["Play tonight's puzzle"].exists
        // The screen stays open over midnight.
        at(0, 60); pause(1); keep("midnight-2-after")
        check("B-028", solved && app.buttons["Play tonight's puzzle"].exists, "after midnight the new night can be played")
        // Night 2: started before the next midnight, won after it.
        at(1, -60)
        guard openHaunt() else { return XCTFail("no board 2") }
        pause(1); play("win", first: 3); at(1, 120); lastPlan = 0
        playToTheEnd()
        // From day 3 on the game asks once whether it may remind: before the win panel.
        if waitForPanel("reminder", seconds: 12) { pause(1); keep("midnight-3-reminder"); press("Not now") }
        _ = waitForPanel("win", seconds: 30); pause(1.5); keep("midnight-3-won-after")
        check("B-029", seen("2 days in a row"), "won two minutes after midnight: 2 days in a row")
        press("Home"); pause(2)
        press("Daily Haunt", orContains: "Daily Haunt"); pause(2); keep("midnight-4-next-haunt")
        check("B-029", app.buttons["Play tonight's puzzle"].exists, "tonight's Haunt is still open")
        press("Back"); pause(1.5)
        // The gift: once a day, also with the clock set back.
        press("Gift", orContains: "Gift"); pause(1.5); press("Collect"); pause(2)
        let coins = found("coins_earned").count
        press("Gift", orContains: "Gift"); pause(1.5); keep("midnight-5-second-gift")
        check("T64", !app.buttons["Collect"].exists, "second gift on one day")
        press("Close"); pause(1)
        at(0, -3600); press("Gift", orContains: "Gift"); pause(1.5); keep("midnight-6-clock-back")
        check("T65", !app.buttons["Collect"].exists, "clock set back: no gift")
        press("Close"); pause(1)
        check("T64", found("coins_earned").count == coins, "nothing paid twice")
        clock(0)
    }

    /// B-036, T38 to T40: the ad after a longer absence, from day 2, and never two without playing.
    func testR03_AppOpenAd() {
        // Ten in the morning of the first day, whatever the real time is: three hours later it is still day 1.
        let morning = Calendar.current.startOfDay(for: Date()).addingTimeInterval(36_000).timeIntervalSince(Date())
        clock(morning)
        launch(["-testSave", "-fresh", "-atLevel", "20"], keepsLog: false)
        pause(2.5); tap(CGPoint(x: 195, y: 633)); pause(2)
        func leave(from start: Double, for seconds: Double) -> String {
            clock(morning + start); pause(1.5)
            let before = events(from: 0).count
            XCUIDevice.shared.press(.home); pause(2)
            clock(morning + start + seconds); pause(0.5)
            app.activate(); pause(4)
            return found(" ad_", from: before).last ?? "nothing"
        }
        let day = 86_400.0
        let first = leave(from: 0, for: 3 * 3600)
        check("T38", first.contains("tooEarlyInLife"),
              "day 1, three hours away: \(first)")
        let short = leave(from: 2 * day, for: 1800)
        check("T38", short == "nothing", "day 3, half an hour away: \(short)")
        let long = leave(from: 2 * day + 3600, for: 3 * 3600)
        check("B-036", long.contains("ad_shown kind=app_open"), "day 3, three hours away: \(long)")
        let again = leave(from: 2 * day + 5 * 3600, for: 3 * 3600)
        check("T40", again.contains("twoInARow"), "again without playing: \(again)")
        press("Play level 20")
        guard waitForBoard(level: 20) else { return XCTFail("no board") }
        pause(1); play("win", first: 1); pause(1)
        let played = leave(from: 2 * day + 9 * 3600, for: 3 * 3600)
        check("B-036", played.contains("ad_shown kind=app_open"), "after a move: \(played)")
        keep("app-open-back-on-the-board")
        clock(0)
    }

    // MARK: Points that needed a hand

    /// B-037: the very first video, on a new install, before level 3.
    func testR03_FirstVideo() {
        clock(0)
        launch([], keepsLog: false)
        pause(4); tap(CGPoint(x: 195, y: 633)); pause(2)
        guard waitForBoard(level: 1) else { return XCTFail("no board 1") }
        note("events: \(events(from: 0).suffix(4))")
        playTutorialLevel1(); _ = waitForPanel("win", seconds: 30); pause(2)
        let before = events(from: 0).count
        press("Double coins"); pause(1)
        answerQuestions(from: before, seconds: 12)
        pause(12); keep("first-video")
        note("after Double coins: " + events(from: before).joined(separator: " // "))
        check("B-037", !found("ad_shown kind=rewarded", from: before).isEmpty || !found("ad_paid", from: before).isEmpty,
              "the first video plays right after the questions")
    }

    /// B-069: a tried-out jar style stays after a fail.
    func testR03_TryOut() {
        launch(["-testSave", "-fresh", "-atLevel", "60", "-shot", "shop"], keepsLog: false)
        pause(3)
        for _ in 0..<2 { _ = ReviewTouch.drag(from: CGPoint(x: 195, y: 620), to: CGPoint(x: 195, y: 230), seconds: 0.5); pause(1) }
        keep("try-1-shop")
        note("shop buttons: " + app.buttons.allElementsBoundByIndex.map { $0.label }.joined(separator: " | "))
        press("600"); pause(1.5); keep("try-2-offer")
        press("Try it once")
        guard waitForBoard(level: 60) else { return XCTFail("no board after the video") }
        pause(1.5); keep("try-3-honey")
        pourOnBoard([[6, 9], [6, 8]])
        check("B-069", waitForPanel("fail", seconds: 20), "stuck with the tried jars"); pause(1.5)
        press("Try again"); pause(4); keep("try-4-after-try-again")
        press("Paused"); pause(1); press("Home"); pause(1.5); press("Shop"); pause(1.5)
        for _ in 0..<2 { _ = ReviewTouch.drag(from: CGPoint(x: 195, y: 620), to: CGPoint(x: 195, y: 230), seconds: 0.5); pause(1) }
        keep("try-5-shop-again")
    }

    /// R03-01: the pass coins arrive while Home stays open over midnight. R03-06, R03-35: the room lights up.
    func testR03_PassCoinsAndNewRoom() throws {
        clock(0)
        let shop = try SKTestSession(configurationFileNamed: "Products")
        shop.resetToDefaultState()
        shop.disableDialogs = true
        shop.clearTransactions()
        launch(["-testSave", "-fresh", "-atLevel", "8"], keepsLog: false)
        pause(3); tap(CGPoint(x: 195, y: 633)); pause(2)
        press("No Ads", orContains: "No Ads"); pause(4)
        let start = events(from: 0).count
        press("Start 7 days free", orContains: "7 days free"); pause(4); keep("pass-1-bought-on-home")
        check("R03-01", found("amount=100", from: start).count == 1, "bought on Home: 100 coins at once")
        let midnight = Calendar.current.startOfDay(for: Date()).addingTimeInterval(86_400 + 30)
        clock(midnight.timeIntervalSince(Date())); pause(2); keep("pass-2-over-midnight")
        check("R03-01", found("amount=100", from: start).count == 2, "Home open over midnight: the next 100 coins")
        clock(0)
        app.terminate()
        shop.clearTransactions()
        pause(1)
        // The attic after level 3, filmed.
        launch(["-testSave", "-fresh", "-atLevel", "3"], keepsLog: false)
        pause(2.5); tap(CGPoint(x: 195, y: 633)); pause(2); press("Play level 3")
        guard waitForBoard(level: 3) else { return XCTFail("no board 3") }
        record("R03-35-room-lights-up")
        pause(1.5); playToTheEnd(); _ = waitForPanel("win", seconds: 25); pause(2.5)
        pressNext()
        for i in 1...8 { pause(0.35); keep("room-\(i)") }
        pause(2)
        stopRecording()
    }

    /// The board after the candle is out, a fast Undo in the same moment (B-051).
    func testR03_UndoAtTheEnd() {
        launch(["-testSave", "-fresh", "-atLevel", "60", "-shot", "endless"], keepsLog: false)
        pause(3); press("Light the candle")
        guard waitForPlan() else { return XCTFail("no board") }
        pause(1.5)
        guard let heights = json("board.json")?["heights"] as? [Int], let jars = json("board.json")?["jars"] as? [[Double]] else { return }
        let empty = heights.indices.filter { heights[$0] == 0 }
        guard empty.count >= 2, let source = heights.indices.first(where: { heights[$0] > 0 }) else { return note("no empty jars") }
        func at(_ jar: Int) -> CGPoint { return CGPoint(x: jars[jar][0], y: jars[jar][1]) }
        pourOnBoard([[source, empty[0]]])
        for turn in 0..<80 {
            let wax = json("board.json")?["wax"] as? Int ?? 99
            if wax <= 1 { break }
            pourOnBoard([turn % 2 == 0 ? [empty[0], empty[1]] : [empty[1], empty[0]]])
        }
        note("wax \(json("board.json")?["wax"] ?? "-")")
        let full = (json("board.json")?["heights"] as? [Int] ?? [])
        let from = full.indices.contains(empty[0]) && full[empty[0]] > 0 ? empty[0] : empty[1]
        let to = from == empty[0] ? empty[1] : empty[0]
        // The last move, then Undo three times within half a second.
        taps([at(from), at(to), CGPoint(x: 81, y: 700), CGPoint(x: 81, y: 700), CGPoint(x: 81, y: 700)], every: 0.2)
        check("B-051", waitForPanel("over", seconds: 15), "candle out and Undo at once: the panel comes")
        pause(1); keep("B-051-candle-out")
    }
}
