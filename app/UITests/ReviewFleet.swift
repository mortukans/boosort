import XCTest

/// 25 December 2026, after R03: the hint search that ends too late, and a player who only plays the Daily Haunt.
extension ReviewVideos {
    private func check(_ id: String, _ isRight: Bool, _ what: String) {
        note("\(isRight ? "PASS" : "FAIL") \(id): \(what)")
        if !isRight { keep("FAIL-\(id)") }
        XCTAssertTrue(isRight, "\(id): \(what)")
    }

    private var offer: String? {
        return ["Take them back", "Take it back"].first { app.buttons[$0].exists }
    }

    private func open(_ level: Int) {
        launch(["-testSave", "-fresh", "-atLevel", "\(level)", "-shot", "level-\(level)", "-noPlan"], keepsLog: false)
        pause(5)
    }

    /// Hint on a large board that was lost many moves ago, and Restart while it still searches: nothing may open over
    /// the new board. The search is slow there: it goes back move by move.
    func testF1_HintThenRestart() {
        var late: [String] = [], searched = 0
        for (level, wait) in [(230, 0.12), (270, 0.12), (290, 0.12), (290, 0.4)] {
            launch(["-testSave", "-fresh", "-atLevel", "\(level)", "-shot", "level-\(level)", "-stuckPlan"], keepsLog: false)
            guard waitForBoard(level: level), let count = plan()?.stuck.count, count > 4 else { note("no way to get stuck"); continue }
            pause(1.5)
            play("stuck", first: count - 2)
            pause(1)
            let before = board().moves
            taps([CGPoint(x: 195, y: 700), CGPoint(x: 352, y: 90)], every: wait)
            pause(1.5)
            // No restart: the offer was there before the second tap.
            let restarted = events(from: 0).contains { $0.contains("restart") }
            if restarted { searched += 1 }
            pause(12)
            note("level \(level), \(before) moves, restart after \(wait) s: restarted \(restarted), offer \(offer ?? "none")")
            keep("F1-\(level)-\(wait)")
            if restarted, offer != nil { late.append("level \(level)") }
        }
        check("F1", searched > 0 && late.isEmpty, "\(searched) restarts during the search, offers over a fresh board: \(late)")
    }

    /// Hint on a jammed board just before the fail panel comes: after the X of both no offer with an old number.
    func testF2_HintOnJammedBoard() {
        open(60)
        pourOnBoard([[6, 9], [6, 8]])
        tap(CGPoint(x: 195, y: 700))
        pause(4)
        if offer != nil { note("the offer came first"); press("Close") }
        check("F2", waitForPanel("fail", seconds: 20), "the fail panel comes")
        pause(5)
        press("Close"); pause(2.5); keep("F2-after-the-x")
        check("F2", offer == nil, "one move taken back with the X, then: \(offer ?? "no offer")")
    }

    /// R01-18, B-070: a new install that only plays the Daily Haunt is asked after the third night, then sees the banner.
    func testF3_OnlyDailyHaunts() {
        let clock = folder.appendingPathComponent("clock")
        func night(_ n: Int) {
            try? "\(Double(n) * 86_400)".write(to: clock, atomically: true, encoding: .utf8)
            pause(2)
        }
        night(0)
        launch(["-shot", "daily"], keepsLog: false)
        pause(5)
        for n in 0..<3 {
            night(n)
            press("Play tonight's puzzle")
            guard waitForPlan() else { return XCTFail("no board in night \(n + 1)") }
            pause(1.5); playToTheEnd()
            if n == 2, waitForPanel("reminder", seconds: 12) { pause(1); press("Not now") }
            guard waitForPanel("win", seconds: 40) else { return XCTFail("no win in night \(n + 1)") }
            pause(2.5)
            press("Home")
            if n < 2 {
                pause(4)
                check("R01-18", !events(from: 0).contains { $0.contains("consent_finished") }, "night \(n + 1): nothing asked")
            } else {
                answerAll(seconds: 40)
                check("R01-18", events(from: 0).contains { $0.contains("consent_finished") }, "asked after the third night")
            }
            press("Daily Haunt", orContains: "Daily Haunt"); pause(2)
        }
        night(3); pause(4)
        press("Play tonight's puzzle"); _ = waitForPlan(); pause(8)
        keep("B-070-daily-with-banner")
        night(0)
    }

    private func answerAll(seconds: Double) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let end = Date().addingTimeInterval(seconds)
        while Date() < end, !events(from: 0).contains(where: { $0.contains("consent_finished") }) {
            answerQuestions(from: events(from: 0).count, seconds: 3)
            let refuse = springboard.alerts.buttons["Ask App Not to Track"]
            if refuse.exists { refuse.tap() }
        }
        pause(3)
    }
}
