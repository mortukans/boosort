import XCTest

/// Compares the Swift rules with engine.js through test-vectors.json. All of these must pass before any art work starts.
final class BooEngineTests: XCTestCase {
    private struct Vectors: Decodable {
        struct Event: Decodable {
            var t: String
            var from: Int?
            var to: Int?
            var n: Int?
            var jar: Int?
            var slots: [Int]?
            var c: Int?

            var event: BooEvent? {
                switch t {
                case "pour":
                    guard let from = from, let to = to, let n = n else { return nil }
                    return .pour(from: from, to: to, count: n)
                case "swap":
                    return jar.map { .swap(jar: $0) }
                case "wake":
                    guard let jar = jar, let slots = slots else { return nil }
                    return .wake(jar: jar, slots: slots)
                case "free":
                    guard let jar = jar, let c = c else { return nil }
                    return .free(jar: jar, color: c)
                case "unlock":
                    guard let jar = jar, let c = c else { return nil }
                    return .unlock(jar: jar, color: c)
                default:
                    return nil
                }
            }
        }

        struct Case: Decodable {
            var name: String
            var state: BooState
            var move: [Int]
            var legal: Bool
            var events: [Event]?
            var expected: BooState?
        }

        struct Stuck: Decodable {
            var state: BooState
            var stuck: Bool
        }

        struct Stars: Decodable {
            var moves: Int
            var best: Int
            var stars: Int
        }

        struct Daily: Decodable {
            var date: String
            var jars: [BooJarSpec]
        }

        struct Endless: Decodable {
            var seed: UInt32
            var n: Int
            var jars: [BooJarSpec]
        }

        struct Solution: Decodable {
            var level: Int
            var moves: [[Int]]
        }

        var cases: [Case]
        var stuck: [Stuck]
        var stars: [Stars]
        var rng: [Double]
        var daily: [Daily]
        var endless: [Endless]
        var solutions: [Solution]
    }

    private var vectors: Vectors!
    private var levels: [BooLevel] = []

    override func setUpWithError() throws {
        let bundle = Bundle(for: BooEngineTests.self)
        let url = try XCTUnwrap(bundle.url(forResource: "test-vectors", withExtension: "json"))
        vectors = try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: url))
        levels = try LevelStore<BooLevel>(resource: "levels", bundle: bundle).levels
    }

    func testSixtyMoves() throws {
        XCTAssertEqual(vectors.cases.count, 60)
        for test in vectors.cases {
            let result = BooEngine.apply(test.state, BooMove(test.move[0], test.move[1]))
            XCTAssertEqual(result != nil, test.legal, test.name)
            guard let found = result else { continue }
            XCTAssertEqual(found.state, try XCTUnwrap(test.expected), test.name)
            let wanted = try XCTUnwrap(test.events).map { try XCTUnwrap($0.event, test.name) }
            XCTAssertEqual(found.events, wanted, test.name)
        }
    }

    func testStuckAndStars() {
        for test in vectors.stuck { XCTAssertEqual(BooEngine.isStuck(test.state), test.stuck) }
        for test in vectors.stars { XCTAssertEqual(BooEngine.stars(moves: test.moves, best: test.best), test.stars) }
    }

    func testRandomNumbers() {
        var random = SeededRandom(seed: 1)
        for value in vectors.rng { XCTAssertEqual(random.nextDouble(), value, accuracy: 1e-12) }
    }

    func testDailyBoards() throws {
        for test in vectors.daily {
            let seed = try XCTUnwrap(UInt32(test.date.replacingOccurrences(of: "-", with: "")))
            let level = try XCTUnwrap(BoardFactory.dailyLevel(seed: seed), test.date)
            XCTAssertEqual(level.jars, test.jars, test.date)
        }
    }

    func testEndlessBoards() throws {
        for test in vectors.endless {
            let level = try XCTUnwrap(BoardFactory.endlessLevel(seed: test.seed, board: test.n))
            XCTAssertEqual(level.jars, test.jars, "board \(test.n)")
        }
    }

    func testStoredSolutionsWin() {
        for test in vectors.solutions {
            var state = BooState(level: levels[test.level - 1])
            for move in test.moves {
                guard let next = BooEngine.apply(state, BooMove(move[0], move[1])) else {
                    return XCTFail("level \(test.level): move \(move) refused")
                }
                state = next.state
            }
            XCTAssertTrue(BooEngine.isWin(state), "level \(test.level)")
            XCTAssertEqual(state.moves, levels[test.level - 1].best, "level \(test.level)")
        }
    }

    /// Slow in Debug (up to a minute). Every level must give a hint from its start.
    func testHintSolverFindsEveryLevel() {
        XCTAssertEqual(levels.count, 300)
        for level in levels {
            XCTAssertNotNil(BooEngine.solve(BooState(level: level)).moves, "level \(level.id ?? 0)")
        }
    }
}
