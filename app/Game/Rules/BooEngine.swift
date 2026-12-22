import Foundation

/// A ghost is one Int: color 0...11, +16 while asleep, +32 while shy (one swap left).
typealias Ghost = Int

enum JarType: String, Codable, Equatable {
    /// Anybody in, anybody out.
    case normal = "n"
    /// Pumpkin lid: ghosts can leave, never enter.
    case lid
    /// Candle lock: nothing in or out until family `key` is free. Then it becomes normal.
    case lock
    /// Crystal jar: only family `key` may enter, anybody may leave.
    case only
}

struct BooJar: Codable, Equatable {
    var cap: Int
    var type: JarType
    /// Color, or -1.
    var key: Int
    /// Bottom to top.
    var g: [Ghost]
    /// The family is free and the jar is closed for the rest of the level.
    var done: Bool

    init(cap: Int = 4, type: JarType = .normal, key: Int = -1, g: [Ghost] = [], done: Bool = false) {
        self.cap = cap
        self.type = type
        self.key = key
        self.g = g
        self.done = done
    }
}

struct BooState: Codable, Equatable {
    var jars: [BooJar]
    /// Colors in the order they were set free.
    var freed: [Int]
    var moves: Int

    init(jars: [BooJar], freed: [Int] = [], moves: Int = 0) {
        self.jars = jars
        self.freed = freed
        self.moves = moves
    }

    init(level: BooLevel) {
        jars = level.jars.map { spec in
            var jar = BooJar(
                cap: spec.cap ?? 4,
                type: JarType(rawValue: spec.t ?? "n") ?? .normal,
                key: spec.k ?? -1,
                g: spec.g
            )
            _ = BooEngine.wake(&jar)
            return jar
        }
        freed = []
        moves = 0
    }
}

/// `from == to` is a shy swap of the two top ghosts.
struct BooMove: Codable, Equatable, Hashable {
    var from: Int
    var to: Int

    init(_ from: Int, _ to: Int) {
        self.from = from
        self.to = to
    }
}

/// What happened in one move, in the order to show it.
enum BooEvent: Equatable {
    case pour(from: Int, to: Int, count: Int)
    case swap(jar: Int)
    case wake(jar: Int, slots: [Int])
    case free(jar: Int, color: Int)
    case unlock(jar: Int, color: Int)
}

struct BooSolution: Equatable {
    /// nil when no way was found.
    var moves: [BooMove]?
    /// True only when it is proven that the board cannot be won.
    var isDead: Bool
    var nodes: Int
}

/// Line by line port of engine.js. Pure functions: no UI, no randomness, no global state.
/// Check it with test-vectors.json. If the two disagree, engine.js is right.
enum BooEngine {
    static let asleep = 16
    static let shy = 32
    static let familySize = 4
    /// The order in which families join the levels: easy to tell apart first, look-alikes last.
    static let familyOrder = [0, 5, 2, 8, 4, 6, 7, 1, 10, 3, 9, 11]

    static func color(_ ghost: Ghost) -> Int { return ghost & 15 }

    // MARK: Rules

    /// A ghost wakes when it is on top, or when it touches an awake ghost of its own family above it.
    /// Returns the slots that woke up, top first.
    static func wake(_ jar: inout BooJar) -> [Int] {
        var woken: [Int] = []
        if jar.type == .lock { return woken }
        var i = jar.g.count - 1
        while i >= 0 {
            if i < jar.g.count - 1, color(jar.g[i]) != color(jar.g[i + 1]) { break }
            if jar.g[i] & asleep != 0 {
                jar.g[i] &= ~asleep
                woken.append(i)
            }
            i -= 1
        }
        return woken
    }

    /// How many ghosts of one family sit together at the top.
    static func topRun(_ jar: BooJar) -> Int {
        guard let top = jar.g.last else { return 0 }
        let n = jar.g.count
        var k = 1
        while k < n, color(jar.g[n - 1 - k]) == color(top) { k += 1 }
        return k
    }

    static func canLeave(_ jar: BooJar) -> Bool {
        return !jar.done && jar.type != .lock && !jar.g.isEmpty
    }

    static func canEnter(_ jar: BooJar, color c: Int) -> Bool {
        if jar.done || jar.type == .lock || jar.type == .lid || jar.g.count >= jar.cap { return false }
        if jar.type == .only, jar.key != c { return false }
        guard let top = jar.g.last else { return true }
        return color(top) == c
    }

    static func canSwap(_ jar: BooJar) -> Bool {
        guard canLeave(jar), jar.g.count > 1, let top = jar.g.last else { return false }
        return top & shy != 0
    }

    static func canPour(_ state: BooState, _ from: Int, _ to: Int) -> Bool {
        guard state.jars.indices.contains(from), state.jars.indices.contains(to) else { return false }
        if from == to { return canSwap(state.jars[from]) }
        guard canLeave(state.jars[from]), let top = state.jars[from].g.last else { return false }
        return canEnter(state.jars[to], color: color(top))
    }

    /// The whole family of four, and nobody else, in one jar.
    static func isFamily(_ jar: BooJar) -> Bool {
        guard !jar.done, jar.type != .lock, jar.g.count == familySize, let first = jar.g.first else { return false }
        return jar.g.allSatisfy { color($0) == color(first) }
    }

    /// Returns the new state and the events, or nil when the move is not allowed. The input is never changed.
    static func apply(_ state: BooState, _ move: BooMove) -> (state: BooState, events: [BooEvent])? {
        let a = move.from
        let b = move.to
        guard canPour(state, a, b) else { return nil }
        var st = state
        var events: [BooEvent] = []
        st.moves += 1

        if a == b {
            let n = st.jars[a].g.count
            let top = st.jars[a].g[n - 1] & ~shy
            st.jars[a].g[n - 1] = st.jars[a].g[n - 2]
            st.jars[a].g[n - 2] = top
            events.append(.swap(jar: a))
        } else {
            let n = min(topRun(st.jars[a]), st.jars[b].cap - st.jars[b].g.count)
            for _ in 0..<n {
                st.jars[b].g.append(st.jars[a].g.removeLast())
            }
            events.append(.pour(from: a, to: b, count: n))
        }

        let wokeInSource = wake(&st.jars[a])
        if !wokeInSource.isEmpty { events.append(.wake(jar: a, slots: wokeInSource)) }
        if a != b {
            let wokeInTarget = wake(&st.jars[b])
            if !wokeInTarget.isEmpty { events.append(.wake(jar: b, slots: wokeInTarget)) }
        }

        // Target first, then source: a tall source can become a family when the stranger leaves.
        for i in (a == b ? [a] : [b, a]) where isFamily(st.jars[i]) {
            let c = color(st.jars[i].g[0])
            st.jars[i].g = []
            st.jars[i].done = true
            st.freed.append(c)
            events.append(.free(jar: i, color: c))
            for k in st.jars.indices where st.jars[k].type == .lock && st.jars[k].key == c {
                st.jars[k].type = .normal
                st.jars[k].key = -1
                events.append(.unlock(jar: k, color: c))
                let woke = wake(&st.jars[k])
                if !woke.isEmpty { events.append(.wake(jar: k, slots: woke)) }
            }
        }
        return (st, events)
    }

    static func isWin(_ state: BooState) -> Bool {
        return state.jars.allSatisfy { $0.g.isEmpty }
    }

    /// Every allowed move, in the same order as engine.js.
    static func moves(_ state: BooState) -> [BooMove] {
        var out: [BooMove] = []
        let n = state.jars.count
        for a in 0..<n where canLeave(state.jars[a]) {
            if canSwap(state.jars[a]) { out.append(BooMove(a, a)) }
            for b in 0..<n where a != b && canPour(state, a, b) {
                out.append(BooMove(a, b))
            }
        }
        return out
    }

    /// Moving a jar that holds one family into an empty jar of the same sort changes nothing.
    static func isPointless(_ state: BooState, _ move: BooMove) -> Bool {
        guard move.from != move.to else { return false }
        let a = state.jars[move.from]
        let b = state.jars[move.to]
        return b.g.isEmpty && topRun(a) == a.g.count && a.type == b.type && a.key == b.key && a.cap == b.cap
    }

    /// 3 stars: at most best + 15% (rounded up) + 1. 2 stars: at most best + 60% + 2. Undone moves do not count.
    static func stars(moves: Int, best: Int) -> Int {
        let three = Int((Double(best) * 1.15).rounded(.up)) + 1
        let two = Int((Double(best) * 1.6).rounded(.up)) + 2
        if moves <= three { return 3 }
        return moves <= two ? 2 : 1
    }

    // MARK: Solver

    /// Order-free key: two boards that differ only in jar order count as the same board.
    /// Sleep is left out on purpose, because it never changes what is allowed.
    /// One number per jar: 3 bits length, 5 bits per ghost, then type, key, capacity. 1 means closed.
    static func boardKey(_ state: BooState) -> [UInt64] {
        return state.jars.map { jarKey($0) }.sorted()
    }

    private static func jarKey(_ jar: BooJar) -> UInt64 {
        if jar.done { return 1 }
        var value: UInt64 = 0
        for ghost in jar.g {
            let code = UInt64(color(ghost)) | (ghost & shy != 0 ? 16 : 0)
            value = (value << 5) | code
        }
        value = (value << 3) | UInt64(jar.g.count)
        let type: UInt64
        switch jar.type {
        case .normal: type = 0
        case .lid: type = 1
        case .lock: type = 2
        case .only: type = 3
        }
        value = (value << 2) | type
        value = (value << 4) | UInt64(jar.key + 1)
        value = (value << 3) | UInt64(jar.cap)
        return (value << 1)
    }

    /// Lower bound on the moves left: one move can join at most one pair of groups.
    static func heuristic(_ state: BooState) -> Int {
        var blocks = 0
        var seen: Set<Int> = []
        for jar in state.jars {
            for i in jar.g.indices {
                let c = color(jar.g[i])
                seen.insert(c)
                if i == 0 || c != color(jar.g[i - 1]) { blocks += 1 }
            }
        }
        return blocks - seen.count
    }

    private final class Node {
        let state: BooState
        let depth: Int
        let previous: Node?
        let move: BooMove?
        let key: [UInt64]

        init(state: BooState, depth: Int, previous: Node?, move: BooMove?, key: [UInt64]) {
            self.state = state
            self.depth = depth
            self.previous = previous
            self.move = move
            self.key = key
        }
    }

    /// Best-first search. `weight` 1 finds the shortest way, higher is faster. The game uses 30000 and 2.2 for hints.
    /// Run it off the main thread. Hard boards can take a few hundred milliseconds.
    static func solve(_ start: BooState, limit: Int = 30_000, weight: Double = 2.2) -> BooSolution {
        var best: [[UInt64]: Int] = [:]
        var buckets: [[Node]] = []
        var count = 0
        var low = 0

        func push(_ state: BooState, _ depth: Int, _ previous: Node?, _ move: BooMove?) {
            let key = boardKey(state)
            if let old = best[key], old <= depth { return }
            best[key] = depth
            let f = jsRound((Double(depth) + weight * Double(heuristic(state))) * 4)
            while buckets.count <= f { buckets.append([]) }
            buckets[f].append(Node(state: state, depth: depth, previous: previous, move: move, key: key))
            if f < low { low = f }
        }

        push(start, 0, nil, nil)
        while count < limit {
            while low < buckets.count, buckets[low].isEmpty { low += 1 }
            if low >= buckets.count { return BooSolution(moves: nil, isDead: true, nodes: count) }
            let node = buckets[low].removeLast()
            if let known = best[node.key], known < node.depth { continue }
            if isWin(node.state) {
                var path: [BooMove] = []
                var step: Node? = node
                while let current = step, let move = current.move {
                    path.append(move)
                    step = current.previous
                }
                return BooSolution(moves: path.reversed(), isDead: false, nodes: count)
            }
            count += 1
            var usedEmpty: Set<Int> = []
            for move in moves(node.state) where !isPointless(node.state, move) {
                let target = node.state.jars[move.to]
                if move.from != move.to, target.g.isEmpty {
                    // Two equal empty jars are one choice, not two.
                    let type = target.type == .only ? 1 : 0
                    let mark = ((move.from * 2 + type) * 16 + target.key + 1) * 8 + target.cap
                    if usedEmpty.contains(mark) { continue }
                    usedEmpty.insert(mark)
                }
                if let next = apply(node.state, move) {
                    push(next.state, node.depth + 1, node, move)
                }
            }
        }
        return BooSolution(moves: nil, isDead: false, nodes: count)
    }

    /// Stuck: at most `limit` different boards can still be reached and none of them is a win.
    static func isStuck(_ state: BooState, limit: Int = 40) -> Bool {
        var seen: Set<[UInt64]> = [boardKey(state)]
        var queue = [state]
        while let current = queue.popLast() {
            if isWin(current) { return false }
            for move in moves(current) {
                guard let next = apply(current, move)?.state else { continue }
                let key = boardKey(next)
                if seen.contains(key) { continue }
                if seen.count >= limit { return false }
                seen.insert(key)
                queue.append(next)
            }
        }
        return true
    }
}

// MARK: - Hints, revive and small helpers (main.js hint() and revive())

extension BooEngine {
    /// The search sizes main.js uses. Hints search 30000 boards, the "how far back" and revive checks 12000.
    static let hintLimit = 30_000
    static let backLimit = 12_000
    static let hintWeight = 2.2
    /// main.js revive(): at most this many moves are taken back.
    static let reviveMaxUndos = 40

    /// JavaScript `Math.round` for numbers of either sign: halves go up. Exact, unlike `floor(x + 0.5)`.
    static func jsRound(_ value: Double) -> Int {
        let down = value.rounded(.down)
        return Int(value - down >= 0.5 ? down + 1 : down)
    }

    /// The next move of a way to win, or nil when the hint search finds none. Slow: call it off the main thread.
    static func hint(_ state: BooState) -> BooMove? {
        return solve(state, limit: hintLimit, weight: hintWeight).moves?.first
    }

    /// main.js hint() when no way is found: how many undos bring the board back to one that can be won.
    /// `history` is the undo stack, oldest first: history.last is the board before the last move.
    /// Counts back from the newest entry and stops at the first winnable one; if none is, returns history.count
    /// (back to the start). Returns 0 only for an empty history. Slow: call it off the main thread.
    static func stepsBackToWinnable(history: [BooState]) -> Int {
        var steps = 0
        var i = history.count - 1
        while i >= 0 {
            steps += 1
            if solve(history[i], limit: backLimit, weight: hintWeight).moves != nil { break }
            i -= 1
        }
        return steps
    }

    /// main.js revive(): after the extra jar was added (to `current` and to every history entry), how many undos
    /// to take until the board can be won again. 0 when it already can. At most `reviveMaxUndos`.
    /// Slow: call it off the main thread.
    static func undosForRevive(current: BooState, history: [BooState]) -> Int {
        var undos = 0
        var state = current
        var index = history.count
        while index > 0, undos < reviveMaxUndos, solve(state, limit: backLimit, weight: hintWeight).moves == nil {
            index -= 1
            state = history[index]
            undos += 1
        }
        return undos
    }

    /// The board with one more empty normal jar at the end, as board.js addJar() does.
    static func addingJar(_ state: BooState) -> BooState {
        var copy = state
        copy.jars.append(BooJar())
        return copy
    }
}
