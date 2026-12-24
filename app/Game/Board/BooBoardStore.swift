import Foundation

/// A board the player left in the middle: jars, moves, undo stack, undo count. A killed app comes back to it.
struct BooBoardSave: Codable, Equatable {
    /// The one slot of the first builds. Only read any more.
    static let key = "boosort.board"
    static let historyLimit = 60

    /// Journey: the level. Daily: the day number. All Night Long: the board number.
    var level: Int
    /// No jars: the next board of an All Night Long run, not dealt yet.
    var state: BooState
    var history: [BooState]
    var undosLeft: Int
    var usedExtraJar: Bool
    /// Finished jar -> family, for the lanterns.
    var lanterns: [Int: Int]
    // Everything below came with R01. Optional, so older saves still load.
    var revivesUsed: Int?
    var savedAt: Date?
    // All Night Long only.
    var seed: UInt32?
    var wax: Int?
    var score: Int?
    var families: Int?
    /// Per move: wax, score, families. Same order as `history`.
    var steps: [[Int]]?
    var bestBefore: Int?
}

/// Half-played boards: the last three journey levels, tonight's Haunt and one All Night Long run (R01 B-012, B-013).
/// Works on SaveStore alone, so the unit tests can use it (BooBoardStoreTests).
@MainActor
enum BooBoardStore {
    enum Slot: Equatable {
        case journey(Int)
        /// The day number of the Haunt.
        case daily(Int)
        case endless
    }

    static let journeyPrefix = "boosort.board.j"
    static let journeyLimit = 3
    /// BooProgress.key: its `openBoard` is where the first builds kept their one board.
    private static let oldProgressKey = "boosort"

    private struct OldProgress: Decodable {
        struct Board: Decodable {
            var level: Int
            var state: BooState
        }
        var openBoard: Board?
    }

    private static func key(_ slot: Slot) -> String {
        switch slot {
        case .journey(let level): return "\(journeyPrefix)\(level)"
        case .daily: return "boosort.board.daily"
        case .endless: return "boosort.board.endless"
        }
    }

    static func load(_ slot: Slot, from save: SaveStore, freeUndos: Int = 3) -> BooBoardSave? {
        if let found = save.value(BooBoardSave.self, key: key(slot)) {
            // Last night's board does not come back tonight.
            if case .daily(let day) = slot, found.level != day { return nil }
            return found
        }
        guard case .journey(let level) = slot,
              let old = save.value(OldProgress.self, key: oldProgressKey)?.openBoard, old.level == level else { return nil }
        if let extra = save.value(BooBoardSave.self, key: BooBoardSave.key), extra.level == level, extra.state == old.state {
            return extra
        }
        return BooBoardSave(level: level, state: old.state, history: [], undosLeft: freeUndos,
                            usedExtraJar: false, lanterns: [:])
    }

    /// Points of the All Night Long run that is still open, 0 if there is none.
    static func openRunScore(in save: SaveStore) -> Int {
        return load(.endless, from: save)?.score ?? 0
    }

    static func store(_ board: BooBoardSave, slot: Slot, in save: SaveStore) {
        let name = key(slot)
        let isNew = save.data.blobs[name] == nil
        save.setValue(board, key: name)
        if case .journey = slot, isNew { dropOldest(save) }
    }

    static func remove(_ slot: Slot, from save: SaveStore) {
        let name = key(slot)
        save.update { $0.blobs[name] = nil }
    }

    private static func dropOldest(_ save: SaveStore) {
        let slots: [String] = save.data.blobs.keys.filter { $0.hasPrefix(journeyPrefix) }
        guard slots.count > journeyLimit else { return }
        let dated: [(slot: String, date: Date)] = slots.map { slot in
            let board = save.value(BooBoardSave.self, key: slot)
            return (slot: slot, date: board?.savedAt ?? Date.distantPast)
        }
        let old = dated.sorted { $0.date < $1.date }.prefix(slots.count - journeyLimit)
        save.update { data in
            for item in old { data.blobs[item.slot] = nil }
        }
    }
}
