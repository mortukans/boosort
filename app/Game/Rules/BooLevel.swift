import Foundation

/// One jar as written in levels.json. See 04_LEVELS/schema.md.
struct BooJarSpec: Codable, Equatable {
    /// Ghosts from bottom to top: color, +16 if asleep, +32 if shy.
    var g: [Int]
    /// 5 for a tall jar, missing for 4.
    var cap: Int?
    /// "lid", "lock", "only", missing for a normal jar.
    var t: String?
    /// The family that opens a lock or may enter a crystal jar.
    var k: Int?

    init(g: [Int], cap: Int? = nil, t: String? = nil, k: Int? = nil) {
        self.g = g
        self.cap = cap
        self.t = t
        self.k = k
    }
}

/// One level as written in levels.json. Generated boards leave the optional fields empty.
struct BooLevel: Codable, Equatable {
    var id: Int?
    var chapter: Int?
    var jars: [BooJarSpec]
    /// The fewest moves needed. Stars are counted from it.
    var best: Int
    var hard: Bool?
    /// The twist to explain before this level: sleep, lock, lid, shy, tall, only.
    var intro: String?

    init(jars: [BooJarSpec], best: Int, id: Int? = nil, chapter: Int? = nil, hard: Bool? = nil, intro: String? = nil) {
        self.jars = jars
        self.best = best
        self.id = id
        self.chapter = chapter
        self.hard = hard
        self.intro = intro
    }

    var isHard: Bool { return hard ?? false }

    /// The families on this board, in the order they join the game. Used for the counter row.
    var families: [Int] {
        let present = Set(jars.flatMap { $0.g.map { $0 & 15 } })
        return BooEngine.familyOrder.filter { present.contains($0) }
    }
}
