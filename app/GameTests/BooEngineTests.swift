import XCTest

/// Compares the Swift rules with engine.js. If the two disagree, engine.js is right.
///
/// Resources (all in the test bundle, see project.yml target BooSortTests):
/// - test-vectors.json  copy of package/04_LEVELS/test-vectors.json (60 moves, stuck, stars, rng, daily, endless, solutions)
/// - board-vectors.json made by tools/verify-rules.mjs: a daily board for every weekday and endless boards 1 to 20, with best
/// - hint-vectors.json  made by tools/verify-rules.mjs: engine.js solve(level, 30000, 2.2) for all 300 levels
/// - levels.json        from Resources
/// `node tools/verify-rules.mjs` checks every expected value below against engine.js.
final class BooEngineTests: XCTestCase {
    // MARK: File shapes

    private struct Event: Decodable {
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
                guard let jar = jar else { return nil }
                return .swap(jar: jar)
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

    private struct Vectors: Decodable {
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

    private struct BoardVectors: Decodable {
        struct Daily: Decodable {
            var date: String
            var weekday: Int
            var best: Int
            var jars: [BooJarSpec]
        }

        struct Endless: Decodable {
            var seed: UInt32
            var n: Int
            var best: Int
            var jars: [BooJarSpec]
        }

        struct EndlessSpec: Decodable {
            var n: Int
            var c: Int
            var e: Int
            var sleep: Double
            var shy: Int
            var tall: Int
        }

        var daily: [Daily]
        var endless: [Endless]
        var endlessSpecs: [EndlessSpec]
    }

    private struct HintVectors: Decodable {
        struct Hint: Decodable {
            var level: Int
            var first: [Int]?
            var length: Int
            var nodes: Int
        }

        var hints: [Hint]
    }

    // MARK: Loading

    private var bundle: Bundle { return Bundle(for: BooEngineTests.self) }

    private func load<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
        let url = try XCTUnwrap(bundle.url(forResource: name, withExtension: "json"), "\(name).json is not in the test bundle")
        return try JSONDecoder().decode(T.self, from: Data(contentsOf: url))
    }

    private func vectors() throws -> Vectors {
        return try load(Vectors.self, "test-vectors")
    }

    private func levels() throws -> [BooLevel] {
        return try LevelStore<BooLevel>(resource: "levels", bundle: bundle).levels
    }

    private func jar(_ g: [Ghost], cap: Int = 4, type: JarType = .normal, key: Int = -1) -> BooJar {
        return BooJar(cap: cap, type: type, key: key, g: g)
    }

    // MARK: 60 moves with events

    func testSixtyMovesWithEvents() throws {
        let file = try vectors()
        XCTAssertEqual(file.cases.count, 60)
        for test in file.cases {
            XCTAssertEqual(test.move.count, 2, test.name)
            let before = test.state
            let result = BooEngine.apply(test.state, BooMove(test.move[0], test.move[1]))
            XCTAssertEqual(test.state, before, "apply changed its input: \(test.name)")
            XCTAssertEqual(result != nil, test.legal, test.name)
            XCTAssertEqual(BooEngine.canPour(test.state, test.move[0], test.move[1]), test.legal, "canPour: \(test.name)")
            guard let found = result else {
                XCTAssertNil(test.expected, test.name)
                continue
            }
            XCTAssertEqual(found.state, try XCTUnwrap(test.expected, test.name), test.name)
            let raw: [Event] = try XCTUnwrap(test.events, test.name)
            let wanted: [BooEvent] = raw.compactMap { $0.event }
            XCTAssertEqual(wanted.count, raw.count, "unknown event in \(test.name)")
            XCTAssertEqual(found.events, wanted, test.name)
            // A legal move is also listed by moves(), in engine.js order.
            XCTAssertTrue(BooEngine.moves(test.state).contains(BooMove(test.move[0], test.move[1])), "moves(): \(test.name)")
        }
    }

    // MARK: Stuck and stars

    func testStuck() throws {
        let file = try vectors()
        XCTAssertFalse(file.stuck.isEmpty)
        for test in file.stuck {
            XCTAssertEqual(BooEngine.isStuck(test.state), test.stuck)
        }
        // A won board is never stuck.
        XCTAssertFalse(BooEngine.isStuck(BooState(jars: [jar([]), jar([])])))
    }

    func testStars() throws {
        let file = try vectors()
        XCTAssertEqual(file.stars.count, 5)
        for test in file.stars {
            XCTAssertEqual(BooEngine.stars(moves: test.moves, best: test.best), test.stars, "\(test.moves)/\(test.best)")
        }
        // Edges checked in tools/verify-rules.mjs. 20 * 1.15 is 22.999... in floating point, ceil gives 23 as in JavaScript.
        let edges: [(Int, Int, Int)] = [(1, 1, 3), (3, 1, 3), (4, 1, 2), (5, 1, 1), (20, 20, 3), (24, 20, 3), (25, 20, 2), (34, 20, 2), (35, 20, 1)]
        for (moves, best, stars) in edges {
            XCTAssertEqual(BooEngine.stars(moves: moves, best: best), stars, "\(moves)/\(best)")
        }
    }

    // MARK: Random numbers

    func testRandomNumbers() throws {
        let file = try vectors()
        XCTAssertEqual(file.rng.count, 5)
        var random = SeededRandom(seed: 1)
        for value in file.rng {
            // Every value is k / 2^32; the tiny accuracy only guards against JSON number parsing.
            XCTAssertEqual(random.nextDouble(), value, accuracy: 1e-15)
        }
    }

    func testJavaScriptRound() {
        XCTAssertEqual(BooEngine.jsRound(2.5), 3)
        XCTAssertEqual(BooEngine.jsRound(2.4999999), 2)
        XCTAssertEqual(BooEngine.jsRound(0.49999999999999994), 0)
        XCTAssertEqual(BooEngine.jsRound(-2.5), -2)
        XCTAssertEqual(BooEngine.jsRound(-2.6), -3)
        XCTAssertEqual(BooEngine.jsRound(7), 7)
    }

    // MARK: Daily and endless boards

    func testDailyBoards() throws {
        let file = try vectors()
        XCTAssertEqual(file.daily.count, 3)
        for test in file.daily {
            let seed = try XCTUnwrap(UInt32(test.date.replacingOccurrences(of: "-", with: "")), test.date)
            let level = try XCTUnwrap(BoardFactory.dailyLevel(seed: seed), test.date)
            XCTAssertEqual(level.jars, test.jars, test.date)
            XCTAssertGreaterThan(level.best, 0, test.date)
        }
    }

    func testEndlessBoards() throws {
        let file = try vectors()
        XCTAssertEqual(file.endless.count, 3)
        for test in file.endless {
            let level = try XCTUnwrap(BoardFactory.endlessLevel(seed: test.seed, board: test.n), "board \(test.n)")
            XCTAssertEqual(level.jars, test.jars, "board \(test.n)")
        }
    }

    /// One daily board per weekday (covers the lock, shy and tall specs) and the `best` the solver gives.
    func testDailyBoardForEveryWeekday() throws {
        let file = try load(BoardVectors.self, "board-vectors")
        XCTAssertEqual(file.daily.count, 7)
        for test in file.daily {
            let parts = test.date.split(separator: "-").compactMap { Int($0) }
            XCTAssertEqual(parts.count, 3, test.date)
            guard parts.count == 3 else { continue }
            XCTAssertEqual(BoardFactory.weekday(year: parts[0], month: parts[1], day: parts[2]), test.weekday, test.date)
            let level = try XCTUnwrap(BoardFactory.dailyLevel(year: parts[0], month: parts[1], day: parts[2]), test.date)
            XCTAssertEqual(level.jars, test.jars, test.date)
            XCTAssertEqual(level.best, test.best, test.date)
        }
    }

    func testEndlessRuns() throws {
        let file = try load(BoardVectors.self, "board-vectors")
        XCTAssertEqual(file.endless.count, 40)
        for test in file.endless {
            let level = try XCTUnwrap(BoardFactory.endlessLevel(seed: test.seed, board: test.n), "seed \(test.seed) board \(test.n)")
            XCTAssertEqual(level.jars, test.jars, "seed \(test.seed) board \(test.n)")
            XCTAssertEqual(level.best, test.best, "seed \(test.seed) board \(test.n)")
        }
        for test in file.endlessSpecs {
            let spec = BoardFactory.endlessSpec(board: test.n)
            XCTAssertEqual(spec.colors, test.c, "spec \(test.n)")
            XCTAssertEqual(spec.empty, test.e, "spec \(test.n)")
            XCTAssertEqual(spec.sleep, test.sleep, "spec \(test.n)")
            XCTAssertEqual(spec.shy, test.shy, "spec \(test.n)")
            XCTAssertEqual(spec.tall, test.tall, "spec \(test.n)")
        }
    }

    func testDailySpecsAreSundayFirst() {
        XCTAssertEqual(BoardFactory.daily.count, 7)
        XCTAssertEqual(BoardFactory.daily[3].lock, 1)
        XCTAssertEqual(BoardFactory.daily[4].shy, 2)
        XCTAssertEqual(BoardFactory.weekday(year: 2026, month: 12, day: 20), 0)
        XCTAssertEqual(BoardFactory.weekday(year: 2026, month: 12, day: 26), 6)
        XCTAssertNil(BoardFactory.weekday(year: 2027, month: 2, day: 30))
    }

    // MARK: Stored solutions

    func testTwentyStoredSolutionsWin() throws {
        let file = try vectors()
        let all = try levels()
        XCTAssertEqual(file.solutions.count, 20)
        for test in file.solutions {
            XCTAssertTrue(all.indices.contains(test.level - 1), "level \(test.level)")
            guard all.indices.contains(test.level - 1) else { continue }
            let level = all[test.level - 1]
            XCTAssertEqual(level.id, test.level)
            var state = BooState(level: level)
            var refused = false
            for move in test.moves {
                guard move.count == 2, let next = BooEngine.apply(state, BooMove(move[0], move[1])) else {
                    XCTFail("level \(test.level): move \(move) refused after \(state.moves) moves")
                    refused = true
                    break
                }
                state = next.state
            }
            if refused { continue }
            XCTAssertTrue(BooEngine.isWin(state), "level \(test.level)")
            XCTAssertEqual(state.moves, level.best, "level \(test.level)")
            XCTAssertEqual(state.freed.count, level.families.count, "level \(test.level)")
        }
    }

    // MARK: Hints

    /// A hint exists from the start of every level, and the Swift search walks exactly like engine.js:
    /// same first move, same length, same number of boards looked at. Slow in Debug (well under a minute).
    func testHintForAllThreeHundredLevels() throws {
        let all = try levels()
        let file = try load(HintVectors.self, "hint-vectors")
        XCTAssertEqual(all.count, 300)
        XCTAssertEqual(file.hints.count, 300)
        for (level, expected) in zip(all, file.hints) {
            XCTAssertEqual(level.id, expected.level)
            let answer = BooEngine.solve(BooState(level: level), limit: BooEngine.hintLimit, weight: BooEngine.hintWeight)
            let moves = try XCTUnwrap(answer.moves, "no hint for level \(expected.level)")
            XCTAssertFalse(answer.isDead, "level \(expected.level)")
            XCTAssertEqual(moves.count, expected.length, "length, level \(expected.level)")
            XCTAssertEqual(answer.nodes, expected.nodes, "nodes, level \(expected.level)")
            if let first = expected.first, first.count == 2 {
                XCTAssertEqual(moves.first, BooMove(first[0], first[1]), "first move, level \(expected.level)")
            }
            // The found way really wins.
            var state = BooState(level: level)
            for move in moves {
                guard let next = BooEngine.apply(state, move) else {
                    XCTFail("level \(expected.level): hint path refused")
                    break
                }
                state = next.state
            }
            XCTAssertTrue(BooEngine.isWin(state), "level \(expected.level)")
        }
    }

    func testHintHelpers() {
        // Two jars of two mixed families and no room: no way out.
        let dead = BooState(jars: [jar([0, 1, 0, 1]), jar([1, 0, 1, 0])])
        XCTAssertNil(BooEngine.hint(dead))
        XCTAssertTrue(BooEngine.solve(dead).isDead)

        // The same with an empty jar can be won.
        let roomy = BooEngine.addingJar(dead)
        XCTAssertEqual(roomy.jars.count, 3)
        XCTAssertEqual(roomy.jars[2], BooJar())
        XCTAssertNotNil(BooEngine.hint(roomy))

        // stepsBackToWinnable walks the history from the newest entry.
        XCTAssertEqual(BooEngine.stepsBackToWinnable(history: []), 0)
        XCTAssertEqual(BooEngine.stepsBackToWinnable(history: [roomy, dead, dead]), 3)
        XCTAssertEqual(BooEngine.stepsBackToWinnable(history: [dead, dead]), 2)
        XCTAssertEqual(BooEngine.stepsBackToWinnable(history: [dead, roomy]), 1)

        // undosForRevive: 0 when the board can be won, otherwise back to the first winnable entry.
        XCTAssertEqual(BooEngine.undosForRevive(current: roomy, history: [dead]), 0)
        XCTAssertEqual(BooEngine.undosForRevive(current: dead, history: [roomy, dead]), 2)
        XCTAssertEqual(BooEngine.undosForRevive(current: dead, history: []), 0)
        let longHistory = [BooState](repeating: dead, count: 50)
        XCTAssertEqual(BooEngine.undosForRevive(current: dead, history: longHistory), BooEngine.reviveMaxUndos)
    }

    // MARK: Single rules

    func testStartStateWakesTopsButNotLocks() {
        let level = BooLevel(jars: [
            BooJarSpec(g: [16, 21, 21]),             // top two Dot: both asleep, both wake; Ember below stays asleep
            BooJarSpec(g: [16, 5], t: "lock", k: 2)  // locked jars never wake
        ], best: 1)
        let state = BooState(level: level)
        XCTAssertEqual(state.jars[0].g, [16, 5, 5])
        XCTAssertEqual(state.jars[1].g, [16, 5])
        XCTAssertEqual(state.jars[1].type, .lock)
        XCTAssertEqual(state.jars[1].key, 2)
        XCTAssertEqual(state.moves, 0)
        XCTAssertEqual(state.freed, [])
    }

    func testJarRules() {
        XCTAssertFalse(BooEngine.canEnter(jar([], type: .lid), color: 0))
        XCTAssertTrue(BooEngine.canLeave(jar([0], type: .lid)))
        XCTAssertFalse(BooEngine.canLeave(jar([0], type: .lock, key: 1)))
        XCTAssertTrue(BooEngine.canEnter(jar([], type: .only, key: 3), color: 3))
        XCTAssertFalse(BooEngine.canEnter(jar([], type: .only, key: 3), color: 4))
        XCTAssertTrue(BooEngine.canEnter(jar([1, 1, 1, 1], cap: 5), color: 1))
        XCTAssertFalse(BooEngine.canSwap(jar([32])))
        XCTAssertTrue(BooEngine.canSwap(jar([1, 32])))
        XCTAssertEqual(BooEngine.topRun(jar([2, 1, 1])), 2)
        XCTAssertEqual(BooEngine.topRun(jar([])), 0)
        XCTAssertTrue(BooEngine.isFamily(jar([4, 4, 4, 4])))
        XCTAssertFalse(BooEngine.isFamily(jar([4, 4, 4, 4, 4], cap: 5)))
    }

    func testBoardKeyIgnoresJarOrderAndSleep() {
        let a = BooState(jars: [jar([0, 1]), jar([2])])
        let b = BooState(jars: [jar([2]), jar([16, 1])])
        let c = BooState(jars: [jar([2]), jar([0, 33])])
        XCTAssertEqual(BooEngine.boardKey(a), BooEngine.boardKey(b))
        XCTAssertNotEqual(BooEngine.boardKey(a), BooEngine.boardKey(c))
        let tall = BooState(jars: [jar([0, 1], cap: 5), jar([2])])
        XCTAssertNotEqual(BooEngine.boardKey(a), BooEngine.boardKey(tall))
        var done = BooJar()
        done.done = true
        XCTAssertNotEqual(BooEngine.boardKey(BooState(jars: [done])), BooEngine.boardKey(BooState(jars: [BooJar()])))
    }

    func testLevelsDecode() throws {
        let all = try levels()
        XCTAssertEqual(all.count, 300)
        XCTAssertEqual(all.filter { $0.isHard }.count, 30)
        XCTAssertEqual(all[10].intro, "sleep")
        XCTAssertEqual(all[200].intro, "only")
        for (index, level) in all.enumerated() {
            XCTAssertEqual(level.id, index + 1)
            XCTAssertGreaterThan(level.best, 0)
        }
    }
}
