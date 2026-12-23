import XCTest

/// Drives the app for the review recordings (branch review-r01, workflow review-capture.yml). Not a pass/fail test
/// of the game: it plays at a human pace while the Mac records the simulator screen.
/// The app writes board.json, plan.json and events.log to `folder` (BooReview, Debug builds only).
final class ReviewVideos: XCTestCase {
    private let folder = URL(fileURLWithPath: "/tmp/boosort-review")
    var app: XCUIApplication!
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    var lastPlan = 0
    var eventsRead = 0
    private var clip: (name: String, start: Date)?

    override func setUp() {
        super.setUp()
        continueAfterFailure = true
        app = XCUIApplication()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() {
        stopRecording()
        super.tearDown()
    }

    // MARK: The recordings

    func test01_FirstStart() {
        record("01-first-start")
        pause(1.5)
        launch([], keepsLog: false)
        mark("app opened for the first time after install")
        pause(3)
        tap(app.frameCenter(0.5, 0.75))
        mark("splash tapped")
        playTutorialLevel1()
        next("level 1 won")
        for level in 2...3 {
            XCTAssertTrue(waitForBoard(level: level))
            pause(2.5)
            mark("level \(level) starts")
            playToTheEnd()
            next("level \(level) won")
        }
        pause(4)
        mark("end, after level 3 the button leads Home")
        stopRecording()
    }

    /// Goes on with the save of test01, with Google's real test ads.
    func test02_AdsLevels4To20() {
        app.terminate()
        record("02-ads-levels-4-to-8")
        launch([], keepsLog: true)
        pause(3)
        tap(app.frameCenter(0.5, 0.75))
        pause(2)
        press("Play level 4")
        for level in 4...20 {
            guard waitForBoard(level: level) else {
                XCTFail("level \(level) did not open")
                break
            }
            pause(1.5)
            if events(from: 0).suffix(6).contains(where: { $0.contains(" panel twist") }) {
                mark("level \(level): rule card")
                press("Got it")
                pause(1)
            }
            mark("level \(level) starts")
            playToTheEnd()
            next("level \(level) won")
            if level == 8 { pause(3); stopRecording() }
            if level == 3 || level == 15 {
                pause(5)
                press("Play level \(level + 1)")
            }
        }
        note("REPLAY level 2 from the map, same session")
        pause(3)
        press("Paused")
        pause(1)
        press("Home")
        pause(2)
        press("Map")
        pause(2)
        for _ in 0..<14 where !mapLevel2.exists {
            _ = ReviewTouch.drag(from: CGPoint(x: 195, y: 600), to: CGPoint(x: 195, y: 200), seconds: 0.4)
            pause(0.8)
        }
        press(mapLevel2.label)
        if waitForBoard(level: 2) {
            playToTheEnd()
            _ = waitForPanel("win", seconds: 90)
            note("level 2 won again")
            pause(3)
        }
        let log = events(from: 0).joined(separator: "\n")
        try? log.write(to: folder.appendingPathComponent("ads-events.log"), atomically: true, encoding: .utf8)
    }

    func test03_NewRules() {
        record("03-new-rules")
        for level in [11, 31, 51, 101, 151, 201] {
            launch(["-preview", "-shot", "level-\(level)", "-panel", "new-twist"], keepsLog: true)
            pause(5)
            mark("level \(level): rule card")
            pause(1)
            press("Got it")
            guard waitForBoard(level: level) else { continue }
            mark("level \(level): board")
            pause(1)
            playToTheEnd()
            _ = waitForPanel("win", seconds: 30)
            mark("level \(level): won")
            pause(3)
        }
        stopRecording()
    }

    func test04_HardLevel() {
        launch(["-preview", "-shot", "level-240"], keepsLog: false)
        record("04-hard-level")
        guard waitForBoard(level: 240) else { return XCTFail("no board") }
        pause(2)
        mark("level 240 starts")
        playToTheEnd()
        _ = waitForPanel("win", seconds: 60)
        mark("level 240 won")
        pause(4)
        stopRecording()
    }

    /// Level 60 can be jammed in two moves, and again one move after the revive (found with engine.js).
    func test05_FailAndRevive() {
        launch(["-preview", "-shot", "level-60"], keepsLog: false)
        guard waitForBoard(level: 60) else { return XCTFail("no board") }
        record("05-fail-and-revive")
        pause(1.5)
        pourOnBoard([[6, 9], [6, 8]])
        XCTAssertTrue(waitForPanel("fail", seconds: 25))
        mark("stuck, fail panel")
        pause(3)
        keep("fail-real")
        pressOnPanel("Extra jar")
        mark("Extra jar with a video (stand-in ad, 1 second)")
        XCTAssertTrue(waitForPanel("none", seconds: 20))
        pause(3)
        mark("board after the revive")
        keep("board-after-revive")
        // The first jar of the lower shelf into the new, last one (places on a 390 point screen).
        taps([CGPoint(x: 42, y: 515), CGPoint(x: 343, y: 515)], every: 0.4)
        XCTAssertTrue(waitForPanel("fail", seconds: 25))
        mark("stuck again, fail panel after the revive")
        pause(3)
        keep("fail-after-revive")
        press("Try again")
        pause(4)
        mark("level starts again")
        stopRecording()
    }

    /// Moves by jar number, with the places the board has right now.
    func pourOnBoard(_ moves: [[Int]]) {
        for move in moves {
            let jars = (json("board.json")?["jars"] as? [[Double]] ?? []).map { CGPoint(x: $0[0], y: $0[1]) }
            guard jars.indices.contains(move[0]), jars.indices.contains(move[1]) else { return note("NO JAR \(move)") }
            taps([jars[move[0]], jars[move[1]]], every: 0.28)
            pause(0.45)
        }
    }

    func test06_Modes() {
        launch(["-preview", "-stuckPlan", "-shot", "daily"], keepsLog: false)
        record("06-modes")
        pause(3)
        mark("Daily Haunt intro")
        press("Play tonight's puzzle")
        if waitForBoard(level: nil) {
            pause(1)
            mark("daily board")
            playToTheEnd()
            _ = waitForPanel("win", seconds: 40)
            mark("daily solved")
            pause(4)
            keep("daily-won")
        }
        launch(["-preview", "-stuckPlan", "-shot", "endless"], keepsLog: true)
        pause(3)
        mark("All Night Long intro")
        press("Light the candle")
        for board in 1...3 {
            guard waitForPlan() else { break }
            pause(1)
            mark("endless board \(board)")
            play(board < 3 ? "win" : "stuck")
        }
        _ = waitForPanel("over", seconds: 40)
        mark("game over")
        pause(4)
        press("12 more moves")
        mark("12 more moves with a video (stand-in ad)")
        _ = waitForPanel("none", seconds: 20)
        pause(2)
        // One ghost to and fro between the last two jars: every move burns wax until the candle is out.
        let last = (json("board.json")?["jars"] as? [[Double]] ?? []).count - 1
        for turn in 0..<70 where !events(from: eventsRead).contains(where: { $0.contains(" panel over") }) {
            if turn == 0 { pause(0.5) }
            pourOnBoard([turn % 2 == 0 ? [last - 1, last] : [last, last - 1]])
            if turn > 34 { pause(1.2) }   // the panel comes soon: do not tap into it
        }
        _ = waitForPanel("over", seconds: 20)
        mark("game over again")
        pause(3)
        press("Home")
        pause(3)
        mark("Home")
        stopRecording()
    }

    func test07_AllMenus() {
        launch(["-preview"], keepsLog: false)
        record("07-all-menus")
        pause(3)
        tap(app.frameCenter(0.5, 0.75))
        pause(2)
        // Preview data is only filled for a shot, so this is a new player's Home after the first splash.
        app.terminate()
        launch(["-preview", "-shot", "home"], keepsLog: true)
        pause(4)
        mark("Home")
        for tile in ["Daily Haunt", "All Night Long"] {
            press(tile); pause(2); mark(tile); press("Back"); pause(1.5)
        }
        press("Gift"); pause(2); mark("Gift"); press("Collect"); pause(3); mark("gift collected")
        press("No Ads"); pause(2.5); mark("No-Ads Pass"); press("Monthly", orContains: "a month"); pause(1)
        press("Close"); pause(1.5)
        for tab in ["House", "Map", "Family", "Shop"] {
            press(tab); pause(2.5); mark(tab)
            if tab == "House" {
                tap(CGPoint(x: 195, y: 330)); pause(2); keep("house-room-tapped"); mark("a room tapped")
            }
            if tab == "Map" {
                _ = ReviewTouch.drag(from: CGPoint(x: 195, y: 250), to: CGPoint(x: 195, y: 650), seconds: 0.5); pause(1.5)
                _ = ReviewTouch.drag(from: CGPoint(x: 195, y: 650), to: CGPoint(x: 195, y: 250), seconds: 0.5); pause(1.5)
            }
            if tab == "Family" {
                tap(CGPoint(x: 70, y: 230)); pause(2.5); mark("family card"); press("Close"); pause(1.5)
            }
        }
        for step in 1...4 {
            _ = ReviewTouch.drag(from: CGPoint(x: 195, y: 640), to: CGPoint(x: 195, y: 260), seconds: 0.6)
            pause(1.8)
            keep("shop-scroll-\(step)")
        }
        mark("Shop scrolled to the end")
        press("Settings"); pause(2); mark("Settings")
        for row in ["Shape helper", "Less motion", "Sound", "Music", "Vibration"] {
            press(row, orContains: row); pause(1.2); mark("Settings: \(row)")
        }
        keep("settings-switches-changed")
        press("How to play", orContains: "How to play"); pause(2); mark("How to play"); press("Got it"); pause(1)
        press("Back"); pause(2)
        press("Home"); pause(2)
        mark("back on Home")
        press("Play level 84")
        if waitForBoard(level: 84) {
            pause(1); press("Paused"); pause(2); mark("Pause"); keep("pause-84")
            press("How to play"); pause(2); mark("How to play from Pause"); press("Got it"); pause(1.5)
            press("Resume"); pause(1.5); press("Restart"); pause(2); mark("Restart from the header")
            press("Paused"); pause(1.5); press("Home"); pause(2); mark("Home from Pause")
        }
        press("Shop"); pause(2)
        for _ in 0..<4 {
            _ = ReviewTouch.drag(from: CGPoint(x: 195, y: 640), to: CGPoint(x: 195, y: 260), seconds: 0.5); pause(0.8)
        }
        // On a simulator without an Apple account iOS asks to sign in here. Cancel, like a player would.
        press("Restore purchases"); mark("Restore purchases"); pause(5); keep("shop-restore")
        tap(CGPoint(x: 121, y: 507)); pause(3); keep("shop-restore-canceled"); mark("sign-in question of iOS canceled")
        stopRecording()
    }

    func test08_Stress() {
        launch(["-testSave", "-fresh", "-atLevel", "13"], keepsLog: false)
        record("08-stress")
        pause(3)
        tap(app.frameCenter(0.5, 0.75)); pause(2)
        mark("double tap on Play")
        if let place = place(of: "Play level 13") { taps([place, place, place], every: 0.12) }
        guard waitForBoard(level: 13), let jars = plan()?.jars else { return XCTFail("no board") }
        pause(1)
        mark("every jar tapped fast, during flights")
        taps(jars + jars.reversed() + jars, every: 0.09)
        pause(2); keep("stress-after-fast-taps")
        mark("Undo tapped 6 times fast")
        if let undo = place(of: "Undo") { taps(Array(repeating: undo, count: 6), every: 0.1) }
        pause(2.5); keep("stress-after-undo")
        if app.buttons["Close"].exists { press("Close"); pause(1) }
        mark("Hint tapped 4 times fast")
        if let hint = place(of: "Hint") { taps(Array(repeating: hint, count: 4), every: 0.1) }
        pause(3); keep("stress-after-hint")
        if app.buttons["Close"].exists { press("Close"); pause(1) }
        mark("moves, then app to background and back")
        if waitForPlan(any: true) { play("win", first: 3) }
        pause(1)
        let before = board()
        XCUIDevice.shared.press(.home); pause(3)
        app.activate(); pause(3)
        keep("stress-after-background")
        mark("back from background")
        press("Resume"); pause(1)
        note("moves before background \(before.moves), after \(board().moves)")
        mark("force quit")
        app.terminate(); pause(2)
        launch(["-testSave"], keepsLog: true); pause(3)
        tap(app.frameCenter(0.5, 0.75)); pause(2)
        press("Play level 13"); pause(3)
        keep("stress-after-force-quit")
        note("moves after force quit \(board().moves)")
        mark("reopened, same level")
        mark("leave mid-level through Pause, open again")
        press("Paused"); pause(1); press("Home"); pause(2); press("Play level 13"); pause(3)
        note("moves after leaving to Home \(board().moves)")
        keep("stress-after-leaving")
        lastPlan = 0
        if waitForPlan(any: true) { playToTheEnd() }
        _ = waitForPanel("win", seconds: 40); pause(1)
        mark("Next tapped 5 times fast")
        if let next = place(of: "Next") { taps(Array(repeating: next, count: 5), every: 0.1) }
        pause(4)
        note("board after five taps on Next: level \(board().level), moves \(board().moves)")
        keep("stress-after-next")
        stopRecording()
    }

    /// Prices from Products.storekit (StoreKitTest). The TestFlight build shows "Try again": no products in App Store Connect.
    func test09_ShopWithPrices() throws {
        launch(["-preview", "-shot", "shop"], keepsLog: false)
        pause(8)
        keep("shop-first-view")
        launch(["-preview", "-shot", "pass"], keepsLog: true)
        pause(8)
        keep("pass-first-view")
    }

    // MARK: Playing

    private func playTutorialLevel1() {
        guard waitForBoard(level: 1), let jars = plan()?.jars, jars.count >= 3 else { return XCTFail("level 1 did not open") }
        pause(2.5)
        mark("tutorial, level 1")
        lastPlan = plan()?.id ?? 0
        for jar in [0, 2, 1, 0, 2, 1] {
            // B-004: taps beside the jars at every step must not disturb the guide.
            taps([CGPoint(x: 195, y: 190), CGPoint(x: 20, y: 600)], every: 0.25)
            pause(0.6)
            tap(jars[jar])
            pause(1.2)
        }
    }

    func playToTheEnd() {
        play("win")
    }

    /// Plays the way to win (or to get stuck) that the app found for the board on screen: two real touches per move.
    func play(_ way: String, first: Int = 99) {
        guard let plan = plan() else { return }
        lastPlan = plan.id
        let moves = Array((way == "win" ? plan.win : plan.stuck).prefix(first))
        note("play \(way): \(moves.count) moves on level \(plan.level)")
        for move in moves {
            taps([plan.jars[move[0]], plan.jars[move[1]]], every: 0.32)
            pause(0.4)
        }
    }

    struct Plan {
        var id = 0
        var level = 0
        var jars: [CGPoint] = []
        var win: [[Int]] = []
        var stuck: [[Int]] = []
    }

    func json(_ name: String) -> [String: Any]? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(name)) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    func plan() -> Plan? {
        guard let made = json("plan.json"), let id = made["id"] as? Int else { return nil }
        let jars = (made["jars"] as? [[Double]] ?? []).map { CGPoint(x: $0[0], y: $0[1]) }
        return Plan(id: id, level: made["level"] as? Int ?? 0, jars: jars,
                    win: made["win"] as? [[Int]] ?? [], stuck: made["stuck"] as? [[Int]] ?? [])
    }

    func board() -> (level: Int, moves: Int) {
        let now = json("board.json")
        return (now?["level"] as? Int ?? -1, now?["moves"] as? Int ?? -1)
    }

    func waitForPlan(any: Bool = false, seconds: Double = 45) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if let plan = plan(), any || plan.id > lastPlan { return true }
            pause(0.2)
        }
        note("NO PLAN after \(Int(seconds)) s")
        return false
    }

    func waitForBoard(level: Int?) -> Bool {
        let end = Date().addingTimeInterval(60)
        while Date() < end {
            if let plan = plan(), plan.id > lastPlan, level == nil || plan.level == level { return true }
            pause(0.2)
        }
        keep("no-board-\(level ?? 0)")
        note("NO BOARD for level \(level ?? 0)")
        return false
    }

    /// Waits until a panel is open. A full-screen ad or the tracking question may come first: closes them like a player.
    func waitForPanel(_ name: String, seconds: Double) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        let start = Date()
        var tries = 0
        while Date() < end {
            if events(from: eventsRead).contains(where: { $0.contains(" panel \(name)") }) {
                eventsRead = events(from: 0).count
                return true
            }
            if Date().timeIntervalSince(start) > 6 + Double(tries) * 3 {
                tries += 1
                closeWhateverIsOnTop(tries)
            }
            pause(0.2)
        }
        keep("no-panel-\(name)")
        note("NO PANEL \(name) after \(Int(seconds)) s")
        return false
    }

    private func closeWhateverIsOnTop(_ tries: Int) {
        // Stand-in ads close by themselves.
        guard !app.launchArguments.contains("-preview"), !app.launchArguments.contains("-testSave") else { return }
        let refuse = springboard.alerts.buttons["Ask App Not to Track"]
        if refuse.exists {
            mark("tracking question")
            pause(1.5)
            refuse.tap()
            return
        }
        if app.state != .runningForeground {
            note("an ad opened another app, back to the game")
            app.activate()
            return
        }
        if isPrivacyForm() {
            mark("privacy form of Google (EU), answered with Do not consent")
            keep("privacy-form")
            pause(2)
            tap(CGPoint(x: 195, y: 657))
            pause(1)
            return
        }
        mark("full-screen ad, try \(tries) to close it")
        keep("ad-\(clip?.name ?? "adlog")-\(eventsRead)-\(tries)")
        let close = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS[c] 'close' OR identifier CONTAINS[c] 'close'")).firstMatch
        // The button of Google's test ads is in one of the top corners, and not always known to the accessibility tree.
        let corners = [CGPoint(x: 366, y: 72), CGPoint(x: 24, y: 72), CGPoint(x: 366, y: 40), CGPoint(x: 24, y: 40),
                       CGPoint(x: 366, y: 96), CGPoint(x: 24, y: 96)]
        if tries % 2 == 1, close.exists, close.frame.width > 0 {
            note("close button at \(close.frame) \(close.label)")
            tap(CGPoint(x: close.frame.midX, y: close.frame.midY))
        } else if tries > 1 {
            tap(corners[(tries / 2 - 1) % corners.count])
        }
        note("tried to close an ad (\(tries)), close button found: \(close.exists)")
    }

    /// Google's form is a web page: white, with two blue buttons. Read from the picture, the accessibility tree is slow there.
    private func isPrivacyForm() -> Bool {
        guard let image = XCUIScreen.main.screenshot().image.cgImage else { return false }
        func color(_ x: CGFloat, _ y: CGFloat) -> (Int, Int, Int) {
            let scale = CGFloat(image.width) / 390
            var pixel = [UInt8](repeating: 0, count: 4)
            guard let one = image.cropping(to: CGRect(x: x * scale, y: y * scale, width: 1, height: 1)) else { return (0, 0, 0) }
            pixel.withUnsafeMutableBytes { buffer in
                CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
                    .draw(one, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            }
            return (Int(pixel[0]), Int(pixel[1]), Int(pixel[2]))
        }
        let button = color(70, 657), other = color(70, 602), paper = color(195, 630)
        let isBlue = button.2 > 180 && button.0 < 80 && other.2 > 180 && other.0 < 80
        return isBlue && paper.0 > 235 && paper.1 > 235 && paper.2 > 235
    }

    func next(_ what: String) {
        _ = waitForPanel("win", seconds: 120)
        mark(what)
        pause(3.4)
        if events(from: 0).suffix(5).contains(where: { $0.contains("sheet pass-auto") }) {
            mark("the pass screen opens by itself, after the stars")
            keep("pass-after-third-ad")
            pause(2)
            press("Close")
            pause(1.2)
            keep("win-panel-after-pass")
            mark("back on the win panel")
        }
        let before = events(from: 0).count
        pressNext()
        answerQuestions(from: before)
    }

    /// After Next on level 3: Google's form and the tracking question, until the next screen is there.
    func answerQuestions(from index: Int, seconds: Double = 20) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if events(from: index).contains(where: { $0.contains(" route ") }) { return }
            if app.state == .runningForeground, isPrivacyForm() {
                mark("privacy form of Google, after Next. Answered with Do not consent")
                keep("privacy-form")
                pause(1.5)
                tap(CGPoint(x: 195, y: 657))
                pause(1.5)
            }
            pause(0.3)
        }
        note("NO NEW SCREEN after Next, \(Int(seconds)) s")
    }

    // MARK: Touches

    func tap(_ point: CGPoint) { taps([point], every: 0) }

    func taps(_ points: [CGPoint], every: Double) {
        let values = points.map { NSValue(cgPoint: $0) }
        let times = points.indices.map { NSNumber(value: Double($0) * every) }
        if ReviewTouch.tapPoints(values, times: times) { return }
        note("no direct touches, slow taps used")
        for point in points {
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x, dy: point.y)).tap()
        }
    }

    func place(of label: String, orContains part: String? = nil) -> CGPoint? {
        var element = app.buttons.matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex.last
            ?? app.buttons[label].firstMatch
        if !element.waitForExistence(timeout: 2), let part = part {
            element = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
        }
        guard element.exists else { return nil }
        let frame = element.frame
        guard frame.width > 0 else { return nil }
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    /// The map says more than the number now: "Level 2. 3 of 3 stars" (B-075).
    var mapLevel2: XCUIElement {
        return app.buttons.matching(NSPredicate(format: "label == 'Level 2' OR label BEGINSWITH 'Level 2.'")).firstMatch
    }

    /// Next on the win panel. After a full screen (the pass) closed, iOS tells the test an old place for this button, 195
    /// points too high, while the picture and the touches are right. So the place comes from the button below it.
    func pressNext() {
        guard let told = place(of: "Next") else { return press("Next") }
        guard let double = place(of: "Double coins") else { return press("Next") }
        let real = CGPoint(x: double.x, y: double.y - 78)
        note("press Next at \(Int(real.x)),\(Int(real.y)), iOS said \(Int(told.x)),\(Int(told.y))")
        tap(real)
    }

    func press(_ label: String, orContains part: String? = nil) {
        guard let point = place(of: label, orContains: part) else {
            keep("not-found-\(label)")
            note("BUTTON NOT FOUND: \(label)")
            return
        }
        note("press \(label)")
        tap(point)
    }

    /// The booster behind a panel can have the same name: takes the upper one, the button on the panel.
    func pressOnPanel(_ label: String) {
        let frames = app.buttons.matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex
            .map { $0.frame }.filter { $0.width > 0 }
        guard let frame = frames.min(by: { $0.minY < $1.minY }) else { return note("BUTTON NOT FOUND: \(label)") }
        note("press \(label) at \(frame)")
        tap(CGPoint(x: frame.midX, y: frame.midY))
    }

    // MARK: Recording and notes

    func launch(_ arguments: [String], keepsLog: Bool) {
        for file in ["plan.json", "board.json"] + (keepsLog ? [] : ["events.log"]) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(file))
        }
        lastPlan = 0
        eventsRead = events(from: 0).count
        app.launchArguments = ["-review", folder.path, "-showTouches"] + arguments
        app.launch()
    }

    func events(from: Int) -> [String] {
        let text = (try? String(contentsOf: folder.appendingPathComponent("events.log"), encoding: .utf8)) ?? ""
        return Array(text.split(separator: "\n").map(String.init).dropFirst(from))
    }

    func record(_ name: String) {
        try? name.write(to: folder.appendingPathComponent("record"), atomically: true, encoding: .utf8)
        let running = folder.appendingPathComponent("recording").path
        let end = Date().addingTimeInterval(30)
        while Date() < end, !FileManager.default.fileExists(atPath: running) { pause(0.1) }
        clip = (name, Date())
        note("RECORDING \(name)")
    }

    func stopRecording() {
        guard let clip = clip else { return }
        note("RECORDING STOPPED \(clip.name)")
        self.clip = nil
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("record"))
        let running = folder.appendingPathComponent("recording").path
        let end = Date().addingTimeInterval(60)
        while Date() < end, FileManager.default.fileExists(atPath: running) { pause(0.2) }
    }

    /// A line for video/INDEX.md: seconds into the recording, and what happens.
    func mark(_ what: String) {
        guard let clip = clip else { return note(what) }
        let at = Int(Date().timeIntervalSince(clip.start))
        append("index.txt", "\(clip.name) \(at / 60):\(String(format: "%02d", at % 60)) \(what)")
        note(what)
    }

    func note(_ text: String) {
        print("[REVIEW] \(text)")
        append("notes.txt", "\(name) \(text)")
    }

    private func append(_ file: String, _ line: String) {
        let url = folder.appendingPathComponent(file)
        let old = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        try? (old + line + "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    func keep(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        try? shot.pngRepresentation.write(to: folder.appendingPathComponent("\(name).png"))
    }

    func pause(_ seconds: Double) { usleep(useconds_t(seconds * 1_000_000)) }
}

private extension XCUIApplication {
    /// A place on a 390 x 844 screen, without asking the app.
    func frameCenter(_ x: CGFloat, _ y: CGFloat) -> CGPoint { return CGPoint(x: 390 * x, y: 844 * y) }
}
