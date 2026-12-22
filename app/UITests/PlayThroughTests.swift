import XCTest

/// Plays the real app: launches it, touches the board, wins levels. A board that is not drawn fails here
/// (TestFlight build 1 had a plain gray board while every unit test passed).
final class PlayThroughTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app = XCUIApplication()
    }

    /// A new player: splash, guided level 1, level 2, then level 3 with the app closed in the middle.
    func test1_NewPlayerWinsAndResumes() {
        launch([])
        text("Tap to wake the ghosts").firstMatch.tap()

        waitForBoard(jars: 3)
        assertBoardIsDrawn("level-1-start")
        for jar in [0, 2, 1, 0, 2, 1] { tapJar(jar) }
        next(after: "Level 1 done")

        waitForBoard(jars: 4)
        assertBoardIsDrawn("level-2-start")
        pour([(0, 2), (1, 2), (0, 3), (1, 3), (0, 2), (1, 2)])
        next(after: "Level 2 done")

        waitForBoard(jars: 5)
        pour([(2, 3), (1, 3)])
        XCTAssertTrue(text("2 moves").waitForExistence(timeout: 5), "two moves are counted")
        sleep(1)
        app.terminate()

        launch([])
        text("Tap to wake the ghosts").firstMatch.tap()
        let play = text("Play level 3").firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 15), "Home offers level 3")
        play.tap()
        waitForBoard(jars: 5)
        XCTAssertTrue(text("2 moves").waitForExistence(timeout: 5), "the board comes back after the app was closed")
        assertBoardIsDrawn("level-3-resumed")
        pour([(0, 1), (2, 0), (1, 2), (0, 1), (0, 3), (1, 0), (2, 1), (2, 3)])
        XCTAssertTrue(text("Level 3 done").waitForExistence(timeout: 20))
        keep("level-3-won")
    }

    func test2_BoostersAndPause() {
        launch(["-preview", "-shot", "level-12"])
        waitForBoard(jars: 5)
        pour([(3, 4)])
        XCTAssertTrue(text("1 moves").waitForExistence(timeout: 5))
        app.buttons["Undo"].firstMatch.tap()
        XCTAssertTrue(text("0 moves").waitForExistence(timeout: 5), "undo takes the move back")

        app.buttons["Paused"].firstMatch.tap()
        let resume = app.buttons["Resume"].firstMatch
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        keep("paused")
        resume.tap()
        sleep(1)
        assertBoardIsDrawn("after-pause")

        app.buttons["Hint"].firstMatch.tap()
        sleep(2)
        assertBoardIsDrawn("hint")
        app.buttons["Extra jar"].firstMatch.tap()
        XCTAssertTrue(jar(5).waitForExistence(timeout: 5), "the extra jar is on the board")
        sleep(1)
        assertBoardIsDrawn("extra-jar")
        pour([(3, 4)])
        XCTAssertTrue(text("1 moves").waitForExistence(timeout: 5), "the board still answers")
    }

    func test3_TwistSleep() { winByItself(11) }
    func test3_TwistLock() { winByItself(31) }
    func test3_TwistLid() { winByItself(51) }
    func test3_TwistShy() { winByItself(101) }
    func test3_TwistTall() { winByItself(151) }
    func test3_TwistCrystal() { winByItself(201) }
    func test3_BiggestBoard() { winByItself(290) }

    func test4_DailyAndEndlessBoards() {
        launch(["-preview", "-shot", "daily"])
        let play = app.buttons["Play tonight's puzzle"].firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 15))
        play.tap()
        waitForBoard(jars: 3)
        assertBoardIsDrawn("daily-board")
        app.terminate()

        launch(["-preview", "-shot", "endless-play"])
        waitForBoard(jars: 3)
        assertBoardIsDrawn("endless-board")
    }

    // MARK: Helpers

    private func launch(_ arguments: [String]) {
        app.launchArguments = ["-uitest"] + arguments
        app.launch()
    }

    private func text(_ label: String) -> XCUIElementQuery {
        return app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label))
    }

    private func jar(_ index: Int) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: "jar-\(index)").firstMatch
    }

    /// The board has at least this many jars and its intro is over.
    private func waitForBoard(jars: Int, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(jar(jars - 1).waitForExistence(timeout: 20), "the board opens", file: file, line: line)
        sleep(2)
    }

    /// A real touch in the middle of the jar.
    private func tapJar(_ index: Int) {
        let frame = jar(index).frame
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.midX, dy: frame.midY))
            .tap()
        usleep(250_000)
    }

    private func pour(_ moves: [(Int, Int)]) {
        for move in moves {
            tapJar(move.0)
            tapJar(move.1)
        }
    }

    private func next(after title: String) {
        XCTAssertTrue(text(title).waitForExistence(timeout: 20), title)
        keep(title)
        app.buttons["Next"].firstMatch.tap()
    }

    private func winByItself(_ level: Int) {
        launch(["-preview", "-autoplay", "-shot", "level-\(level)"])
        XCTAssertTrue(jar(2).waitForExistence(timeout: 20), "the board opens")
        usleep(1_500_000)
        assertBoardIsDrawn("level-\(level)-start")
        XCTAssertTrue(text("Level \(level) done").waitForExistence(timeout: 120), "level \(level) can be won")
        keep("level-\(level)-won")
    }

    @discardableResult
    private func keep(_ name: String) -> XCUIScreenshot {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        return shot
    }

    /// Looks at the pixels of the board: it must not be one flat color, and not the gray of an SKView that never drew.
    private func assertBoardIsDrawn(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let shot = keep(name)
        var area = CGRect.null
        for index in 0..<16 {
            let element = jar(index)
            guard element.exists else { break }
            area = area.union(element.frame)
        }
        let screen = app.frame
        guard let image = shot.image.cgImage, !area.isNull, screen.width > 0 else {
            XCTFail("no picture of the board", file: file, line: line)
            return
        }
        let scale = CGFloat(image.width) / screen.width
        let crop = CGRect(x: area.minX * scale, y: area.minY * scale, width: area.width * scale, height: area.height * scale)
        guard let board = image.cropping(to: crop) else {
            XCTFail("the board is off screen", file: file, line: line)
            return
        }
        let side = 80
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            context?.draw(board, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        var counts: [Int: Int] = [:]
        var vivid = 0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = Int(pixels[i]), g = Int(pixels[i + 1]), b = Int(pixels[i + 2])
            counts[(r / 16) << 8 | (g / 16) << 4 | (b / 16), default: 0] += 1
            if max(r, g, b) > 170, max(r, g, b) - min(r, g, b) > 90 { vivid += 1 }
        }
        let total = side * side
        let most = counts.values.max() ?? total
        print("[BOARD] \(name): \(counts.count) colors, biggest \(most * 100 / total)%, vivid \(vivid * 100 / total)%")
        XCTAssertGreaterThan(counts.count, 60, "\(name): the board is nearly one color", file: file, line: line)
        XCTAssertLessThan(most, total * 6 / 10, "\(name): the board is nearly one color", file: file, line: line)
        XCTAssertGreaterThan(vivid, total / 50, "\(name): no ghosts on the board", file: file, line: line)
    }
}
