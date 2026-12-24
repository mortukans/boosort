import XCTest

/// The saving rules of R01: B-005, B-012, B-013, B-014 and old saves.
@MainActor
final class BooBoardStoreTests: XCTestCase {
    private func makeFolder() -> URL {
        return FileManager.default.temporaryDirectory.appendingPathComponent("boards-\(UUID().uuidString)")
    }

    private func state(_ ghosts: [Int], moves: Int = 1) -> BooState {
        return BooState(jars: [BooJar(cap: 4, g: ghosts), BooJar(cap: 4, g: [])], moves: moves)
    }

    private func board(_ level: Int, minutes: Double = 0, moves: Int = 1) -> BooBoardSave {
        var save = BooBoardSave(level: level, state: state([0, 1, 2], moves: moves), history: [state([0, 1], moves: 0)],
                                undosLeft: 2, usedExtraJar: true, lanterns: [1: 5])
        save.revivesUsed = 1
        save.savedAt = Date(timeIntervalSince1970: 1_800_000_000 + minutes * 60)
        return save
    }

    func testThreeJourneyBoardsAreKeptAndTheOldestGoes() {
        let save = SaveStore(folder: makeFolder())
        for (index, level) in [20, 3, 45].enumerated() {
            BooBoardStore.store(board(level, minutes: Double(index)), slot: .journey(level), in: save)
        }
        // Level 20 is played again: now level 3 is the oldest.
        BooBoardStore.store(board(20, minutes: 10, moves: 7), slot: .journey(20), in: save)
        BooBoardStore.store(board(60, minutes: 11), slot: .journey(60), in: save)
        XCTAssertNil(BooBoardStore.load(.journey(3), from: save))
        XCTAssertEqual(BooBoardStore.load(.journey(20), from: save)?.state.moves, 7)
        XCTAssertNotNil(BooBoardStore.load(.journey(45), from: save))
        XCTAssertNotNil(BooBoardStore.load(.journey(60), from: save))
        XCTAssertNil(BooBoardStore.load(.journey(21), from: save), "a level that was only looked at has no board")
    }

    func testOnlyTheBoardOfTheLevelIsRemoved() {
        let save = SaveStore(folder: makeFolder())
        BooBoardStore.store(board(5), slot: .journey(5), in: save)
        BooBoardStore.store(board(6), slot: .journey(6), in: save)
        BooBoardStore.remove(.journey(5), from: save)
        XCTAssertNil(BooBoardStore.load(.journey(5), from: save))
        XCTAssertNotNil(BooBoardStore.load(.journey(6), from: save))
    }

    func testLastNightsHauntDoesNotComeBack() {
        let save = SaveStore(folder: makeFolder())
        BooBoardStore.store(board(356), slot: .daily(356), in: save)
        XCTAssertNotNil(BooBoardStore.load(.daily(356), from: save))
        XCTAssertNil(BooBoardStore.load(.daily(357), from: save))
    }

    func testRunComesBackWithItsSeedAfterTheAppWasClosed() {
        let folder = makeFolder()
        let save = SaveStore(folder: folder)
        var run = board(4)
        run.seed = 4_242
        run.wax = 17
        run.score = 275
        run.families = 8
        run.steps = [[1, 10, 0], [-1, 20, 1]]
        run.bestBefore = 120
        BooBoardStore.store(run, slot: .endless, in: save)
        XCTAssertTrue(save.flush())

        let reopened = SaveStore(folder: folder)
        XCTAssertEqual(BooBoardStore.load(.endless, from: reopened), run)
    }

    func testNextBoardOfARunHasNoJarsYet() {
        let save = SaveStore(folder: makeFolder())
        var next = board(2)
        next.state = BooState(jars: [])
        next.seed = 7
        BooBoardStore.store(next, slot: .endless, in: save)
        let found = BooBoardStore.load(.endless, from: save)
        XCTAssertEqual(found?.state.jars.count, 0)
        // The board model deals a new board when the saved one counts as won.
        XCTAssertTrue(found.map { BooEngine.isWin($0.state) } ?? false)
    }

    private struct OldProgress: Encodable {
        struct Board: Encodable {
            var level: Int
            var state: BooState
        }
        var jarStyle = "classic"
        var openBoard: Board
    }

    /// The fields of a board as builds 1 and 2 wrote them.
    private struct OldBoardSave: Encodable {
        var level: Int
        var state: BooState
        var history: [BooState]
        var undosLeft: Int
        var usedExtraJar: Bool
        var lanterns: [Int: Int]
    }

    func testSaveOfTheFirstBuildsStillLoads() {
        let save = SaveStore(folder: makeFolder())
        let old = state([3, 3, 1], moves: 9)
        save.setValue(OldProgress(openBoard: OldProgress.Board(level: 12, state: old)), key: "boosort")
        // Without the second blob: the jars come back with fresh undos.
        XCTAssertEqual(BooBoardStore.load(.journey(12), from: save)?.state, old)
        XCTAssertEqual(BooBoardStore.load(.journey(12), from: save)?.undosLeft, 3)
        XCTAssertNil(BooBoardStore.load(.journey(13), from: save))
        // With it: undos, history and the used jar too.
        save.setValue(OldBoardSave(level: 12, state: old, history: [state([3, 3])], undosLeft: 1, usedExtraJar: true,
                                   lanterns: [:]), key: BooBoardSave.key)
        let found = BooBoardStore.load(.journey(12), from: save)
        XCTAssertEqual(found?.undosLeft, 1)
        XCTAssertEqual(found?.history.count, 1)
        XCTAssertEqual(found?.usedExtraJar, true)
        XCTAssertNil(found?.revivesUsed)
    }

    /// R03-27: the start screen shows the points of the open run, so an undo can take them back.
    func testScoreOfTheOpenRun() {
        let save = SaveStore(folder: makeFolder())
        XCTAssertEqual(BooBoardStore.openRunScore(in: save), 0)
        var run = BooBoardSave(level: 3, state: state([3, 3]), history: [], undosLeft: 2, usedExtraJar: false, lanterns: [:])
        run.score = 110
        BooBoardStore.store(run, slot: .endless, in: save)
        XCTAssertEqual(BooBoardStore.openRunScore(in: save), 110)
        run.score = 90
        BooBoardStore.store(run, slot: .endless, in: save)
        XCTAssertEqual(BooBoardStore.openRunScore(in: save), 90)
        BooBoardStore.remove(.endless, from: save)
        XCTAssertEqual(BooBoardStore.openRunScore(in: save), 0)
    }
}
