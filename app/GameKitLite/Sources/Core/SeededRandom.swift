import Foundation

/// mulberry32, bit for bit the same as the usual JavaScript version:
///
///     function mulberry32(a) {
///       return function () {
///         a |= 0; a = a + 0x6D2B79F5 | 0;
///         let t = Math.imul(a ^ a >>> 15, 1 | a);
///         t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t;
///         return ((t ^ t >>> 14) >>> 0) / 4294967296;
///       };
///     }
///
/// Use it for the daily puzzle and the endless mode, so the app and the prototype make the same boards.
struct SeededRandom {
    private(set) var state: UInt32

    init(seed: UInt32) {
        state = seed
    }

    /// The raw 32-bit value: JavaScript's `(t ^ t >>> 14) >>> 0`.
    mutating func nextUInt32() -> UInt32 {
        state = state &+ 0x6D2B79F5
        let a: UInt32 = state
        var t: UInt32 = (a ^ (a >> 15)) &* (1 | a)
        let mixed: UInt32 = (t ^ (t >> 7)) &* (61 | t)
        t = (t &+ mixed) ^ t
        return t ^ (t >> 14)
    }

    /// 0 up to but not including 1: JavaScript's `rng()`.
    mutating func nextDouble() -> Double {
        return Double(nextUInt32()) / 4_294_967_296.0
    }

    /// 0 up to but not including `upperBound`: JavaScript's `Math.floor(rng() * n)`.
    mutating func nextInt(_ upperBound: Int) -> Int {
        precondition(upperBound > 0, "upperBound must be positive")
        return Int(nextDouble() * Double(upperBound))
    }

    /// Fisher-Yates from the end: `for (let i = n - 1; i > 0; i--) { const j = Math.floor(rng() * (i + 1)); swap }`.
    /// If a game's JavaScript shuffles in another way, copy that way instead or boards will differ.
    mutating func shuffle<Element>(_ items: inout [Element]) {
        guard items.count > 1 else { return }
        var i = items.count - 1
        while i > 0 {
            let j = nextInt(i + 1)
            if i != j { items.swapAt(i, j) }
            i -= 1
        }
    }

    mutating func pick<Element>(_ items: [Element]) -> Element? {
        guard !items.isEmpty else { return nil }
        return items[nextInt(items.count)]
    }
}
