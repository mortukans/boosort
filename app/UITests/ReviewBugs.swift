import XCTest

/// One short recording per bug in BUGS.md that a touch script can show. Same driver as ReviewVideos.
extension ReviewVideos {
    private func open(_ level: Int, _ more: [String] = []) -> Bool {
        launch(["-testSave", "-fresh", "-atLevel", "\(level)"] + more, keepsLog: false)
        pause(3)
        tap(CGPoint(x: 195, y: 633))
        pause(2)
        press("Play level \(level)")
        return waitForBoard(level: level)
    }

    /// Win, then Pause > Home before the win panel: the win is lost and the level comes back empty.
    func testBug01_LeaveDuringCelebration() {
        guard open(4) else { return XCTFail("no board") }
        let pauseButton = place(of: "Paused") ?? CGPoint(x: 38, y: 90)
        record("bug-leave-during-celebration")
        playToTheEnd()
        tap(pauseButton)
        pause(1.2)
        keep("bug-leave-1-pause")
        press("Home"); pause(2.5)
        keep("bug-leave-2-home")
        if place(of: "Play level 4") != nil { press("Play level 4") }
        pause(4)
        keep("bug-leave-3-reopened")
        stopRecording()
    }

    /// Restart right after the win: what the old win flow still does over the new board.
    func testBug02_RestartDuringCelebration() {
        guard open(5) else { return XCTFail("no board") }
        let restart = place(of: "Restart") ?? CGPoint(x: 352, y: 90)
        record("bug-restart-during-celebration")
        playToTheEnd()
        pause(1.6)
        tap(restart)
        pause(6)
        keep("bug-restart-after")
        stopRecording()
        note("events: " + events(from: 0).suffix(12).joined(separator: " // "))
    }

    /// Level 1: a tap beside the jars at step 2 puts the ghosts down, then the guided jar does nothing.
    func testBug03_TutorialJam() {
        launch(["-testSave", "-fresh"], keepsLog: false)
        pause(3)
        tap(CGPoint(x: 195, y: 633))
        guard waitForBoard(level: 1), let jars = plan()?.jars else { return XCTFail("no board") }
        record("bug-tutorial-jam")
        pause(1.5)
        tap(jars[0]); pause(1.2)
        tap(CGPoint(x: 195, y: 170)); pause(1.2)
        for _ in 0..<4 { tap(jars[2]); pause(1) }
        tap(jars[0]); pause(1); tap(jars[1]); pause(1.5)
        keep("bug-tutorial-jam")
        stopRecording()
    }

    /// All Night Long: score, force quit, best score is still the old one.
    func testBug04_EndlessBestLost() {
        launch(["-testSave", "-fresh", "-atLevel", "30", "-shot", "endless"], keepsLog: false)
        pause(4)
        keep("bug-endless-1-before")
        press("Light the candle")
        guard waitForPlan() else { return XCTFail("no board") }
        record("bug-endless-best-lost")
        pause(1)
        playToTheEnd()
        pause(4)
        keep("bug-endless-2-score")
        app.terminate(); pause(1.5)
        launch(["-testSave", "-shot", "endless"], keepsLog: true)
        pause(4)
        keep("bug-endless-3-after")
        stopRecording()
    }

    /// Stuck, force quit on the fail panel, reopen: the jammed board without any panel.
    func testBug05_StuckBoardWithoutPanel() {
        guard open(30, ["-stuckPlan"]) else { return XCTFail("no board") }
        record("bug-stuck-board-returns")
        play("stuck")
        _ = waitForPanel("fail", seconds: 25)
        pause(2)
        app.terminate(); pause(1)
        launch(["-testSave"], keepsLog: true); pause(3)
        tap(CGPoint(x: 195, y: 633)); pause(2)
        press("Play level 30"); pause(6)
        keep("bug-stuck-board-returns")
        stopRecording()
    }

    /// All Night Long: undos are full again on every board.
    func testBug06_EndlessUndosRefill() {
        launch(["-preview", "-shot", "endless"], keepsLog: false)
        pause(3)
        press("Light the candle")
        guard waitForPlan() else { return XCTFail("no board") }
        let undo = place(of: "Undo") ?? CGPoint(x: 84, y: 700)
        record("bug-endless-undos")
        pause(1)
        play("win", first: 3)
        for _ in 0..<3 { tap(undo); pause(0.9) }
        keep("bug-endless-undos-1-used")
        lastPlan = 0
        playToTheEnd()
        pause(5)
        keep("bug-endless-undos-2-next-board")
        stopRecording()
    }

    /// Extra jar used before the first move, leave, come back: jar and booster are gone.
    func testBug07_ExtraJarLost() {
        guard open(13) else { return XCTFail("no board") }
        record("bug-extra-jar-lost")
        pause(1); keep("bug-extra-jar-1-before")
        press("Extra jar"); pause(2)
        keep("bug-extra-jar-2-used")
        press("Paused"); pause(1); press("Home"); pause(2); press("Play level 13"); pause(4)
        keep("bug-extra-jar-3-back")
        stopRecording()
    }

    /// Hint on a board that cannot be won any more: only the board area gets dark.
    func testBug08_NoWayOutOffer() {
        guard open(70) else { return XCTFail("no board") }
        record("bug-no-way-out-offer")
        pause(1)
        // After these moves level 70 cannot be won any more, but ghosts can still move (found with engine.js).
        pourOnBoard([[4, 7], [4, 6], [5, 8]])
        pause(2)
        press("Hint"); pause(6)
        keep("bug-no-way-out-offer")
        stopRecording()
    }

    /// A normal save at level 84 (not the preview): where does the map open? Then: Back from All Night Long.
    func testBug09_MapPosition() {
        launch(["-testSave", "-fresh", "-atLevel", "84"], keepsLog: false)
        pause(3)
        tap(CGPoint(x: 195, y: 633)); pause(2)
        record("bug-map-position")
        press("Map"); pause(3)
        keep("bug-map-position-1")
        press("Home"); pause(2); press("Map"); pause(3)
        keep("bug-map-position-2")
        stopRecording()
    }

    /// Winning level 3: Next leads Home, the new room should light up with a fade and sparks.
    func testBug10_RoomLightsWithoutEffect() {
        guard open(3) else { return XCTFail("no board") }
        record("bug-room-light-up")
        playToTheEnd()
        _ = waitForPanel("win", seconds: 40)
        pause(2)
        press("Next"); pause(5)
        keep("bug-room-light-up")
        stopRecording()
    }

    /// After level 300: Next opens All Night Long, Back opens level 300 again.
    func testBug11_BackAfterLevel300() {
        guard open(300) else { return XCTFail("no board") }
        pause(2)
        playToTheEnd()
        _ = waitForPanel("win", seconds: 90)
        record("bug-back-after-300")
        pause(1.5)
        press("Next"); pause(3)
        keep("bug-back-after-300-1-endless")
        press("Back"); pause(4)
        keep("bug-back-after-300-2-back")
        press("Paused"); pause(1); press("Home"); pause(2); press("Map"); pause(3)
        keep("bug-map-300-not-done")
        stopRecording()
    }

    /// No video available: Get double on the gift.
    func testBug12_GiftDoubleSilent() {
        launch(["-preview", "-noAds", "-shot", "gift"], keepsLog: false)
        pause(3)
        record("bug-gift-double-no-video")
        press("Get double"); pause(3)
        keep("bug-gift-double-no-video")
        stopRecording()
        launch(["-preview", "-noAds", "-shot", "level-30", "-panel", "fail"], keepsLog: false)
        pause(4); keep("state-fail-before-tap"); pressOnPanel("Extra jar"); pause(2)
        keep("state-no-video-fail")
        launch(["-preview", "-noAds", "-shot", "need-more"], keepsLog: false)
        pause(4); press("Watch for one"); pause(2)
        keep("state-no-video-need-more")
    }

    /// States that the example save cannot show, from a real save: solved Daily, a new player's families, win of 300.
    func testExtra_RealStates() {
        launch(["-testSave", "-fresh", "-atLevel", "8"], keepsLog: false)
        pause(3); tap(CGPoint(x: 195, y: 633)); pause(2)
        press("Family"); pause(2); keep("state-families-new-player"); press("Home"); pause(1.5)
        press("Daily Haunt"); pause(1.5); press("Play tonight's puzzle")
        if waitForPlan() {
            pause(1); playToTheEnd(); _ = waitForPanel("win", seconds: 40); pause(2.5); keep("state-daily-won")
            press("Home"); pause(2.5)
            press("Daily Haunt"); pause(2.5)
            keep("state-daily-solved")
        }
        launch(["-testSave", "-fresh", "-atLevel", "300"], keepsLog: false)
        pause(3); tap(CGPoint(x: 195, y: 633)); pause(2); press("Play level 300")
        guard waitForBoard(level: 300) else { return }
        pause(1); playToTheEnd(); _ = waitForPanel("win", seconds: 60); pause(2.5); keep("state-win-last-level")
    }

    /// Restart in the 1.75 s between the win sound and the win panel: the ad of the finished level comes over the new one.
    func testExtra_RestartThenAd() {
        guard open(5) else { return XCTFail("no board") }
        let restart = place(of: "Restart") ?? CGPoint(x: 352, y: 90)
        record("bug-restart-then-ad")
        playToTheEnd()
        let end = Date().addingTimeInterval(20)
        while Date() < end, !events(from: 0).contains(where: { $0.contains("level_won") }) { pause(0.05) }
        pause(0.4)
        tap(restart)
        pause(1)
        lastPlan = 0
        play("win", first: 4)
        pause(3)
        keep("bug-restart-then-ad")
        stopRecording()
        note("events: " + events(from: 0).suffix(8).joined(separator: " // "))
    }

    /// Ad decision when level 2 is played again by someone who has finished level 20 (test save, stand-in ads).
    func testExtra_ReplayLevel2() {
        launch(["-testSave", "-fresh", "-atLevel", "21"], keepsLog: false)
        pause(3); tap(CGPoint(x: 195, y: 633)); pause(2)
        press("Map"); pause(2)
        let button = app.buttons["Level 2"].firstMatch
        for _ in 0..<16 where !(button.exists && button.frame.midY > 130 && button.frame.midY < 720) {
            _ = ReviewTouch.drag(from: CGPoint(x: 195, y: 600), to: CGPoint(x: 195, y: 250), seconds: 0.4)
            pause(1)
        }
        keep("map-at-level-2")
        press("Level 2")
        if waitForBoard(level: 2) {
            pause(1.5); playToTheEnd(); _ = waitForPanel("win", seconds: 40); pause(2); keep("replay-level-2-won")
        }
        let log = events(from: 0).joined(separator: "\n")
        try? log.write(toFile: "/tmp/boosort-review/replay-events.log", atomically: true, encoding: .utf8)
    }
}
