import Foundation

/// Seeded boards for the Daily Haunt and All Night Long. Port of the last part of engine.js.
/// Same seed, same board, on every phone and in the prototype. Every random call must stay in this order.
enum BoardFactory {
    struct Spec {
        var colors: Int
        var empty: Int
        var sleep: Double = 0
        var lid = 0
        var lock = 0
        var tall = 0
        var shy = 0
        var only = 0
        var lockEmpty = 0

        /// engine.js spec keys: c, e, sleep, lid, lock, tall, shy, only, lockEmpty.
        init(colors: Int, empty: Int, sleep: Double = 0, lid: Int = 0, lock: Int = 0, tall: Int = 0, shy: Int = 0,
             only: Int = 0, lockEmpty: Int = 0) {
            self.colors = colors
            self.empty = empty
            self.sleep = sleep
            self.lid = lid
            self.lock = lock
            self.tall = tall
            self.shy = shy
            self.only = only
            self.lockEmpty = lockEmpty
        }
    }

    /// Sunday first.
    static let daily: [Spec] = [
        Spec(colors: 7, empty: 2, sleep: 0.3),
        Spec(colors: 6, empty: 2),
        Spec(colors: 7, empty: 2, sleep: 0.25),
        Spec(colors: 7, empty: 2, lock: 1),
        Spec(colors: 8, empty: 2, shy: 2),
        Spec(colors: 8, empty: 2, sleep: 0.2, tall: 1),
        Spec(colors: 9, empty: 2, tall: 1)
    ]

    /// `seed` is 20261222 for 22 December 2026, the number DayClock.seed(for:) gives.
    /// engine.js dailyLevel(y, m, d): the spec of that weekday (Sunday first), seed y * 10000 + m * 100 + d.
    static func dailyLevel(seed: UInt32) -> BooLevel? {
        let number = Int(seed)
        return dailyLevel(year: number / 10_000, month: number / 100 % 100, day: number % 100)
    }

    static func dailyLevel(year: Int, month: Int, day: Int) -> BooLevel? {
        guard let dayOfWeek = weekday(year: year, month: month, day: day) else { return nil }
        let seed = UInt32(truncatingIfNeeded: year * 10_000 + month * 100 + day)
        return generate(daily[dayOfWeek], seed: seed)
    }

    /// 0 for Sunday up to 6 for Saturday, like JavaScript getUTCDay(). Nil for a date that does not exist.
    static func weekday(year: Int, month: Int, day: Int) -> Int? {
        var parts = DateComponents()
        parts.year = year
        parts.month = month
        parts.day = day
        parts.hour = 12
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? TimeZone.current
        guard parts.isValidDate(in: calendar), let date = calendar.date(from: parts) else { return nil }
        return calendar.component(.weekday, from: date) - 1
    }

    static func endlessSpec(board n: Int) -> Spec {
        return Spec(
            colors: min(10, 3 + (n + 1) / 2),
            empty: 2,
            sleep: n > 4 && n % 3 == 0 ? 0.3 : 0,
            tall: n > 8 && n % 5 == 0 ? 1 : 0,
            shy: n > 6 && n % 4 == 0 ? 2 : 0
        )
    }

    /// Board number `n` (from 1) of an endless run.
    static func endlessLevel(seed: UInt32, board n: Int) -> BooLevel? {
        return generate(endlessSpec(board: n), seed: seed &+ UInt32(truncatingIfNeeded: n * 104_729))
    }

    /// Deals until the solver finds a way. Nil after 60 tries, which did not happen in any test.
    static func generate(_ spec: Spec, seed: UInt32) -> BooLevel? {
        for k in 0..<60 {
            var random = SeededRandom(seed: seed &+ UInt32(truncatingIfNeeded: k * 7_919))
            let jars = deal(spec, &random)
            let alreadySorted = jars.contains { jar in
                jar.g.count == 4 && jar.g.allSatisfy { $0 & 15 == jar.g[0] & 15 }
            }
            if alreadySorted { continue }
            let level = BooLevel(jars: jars, best: 0)
            if let moves = BooEngine.solve(BooState(level: level), limit: 4_000, weight: 2.2).moves {
                return BooLevel(jars: jars, best: moves.count)
            }
        }
        return nil
    }

    static func deal(_ spec: Spec, _ random: inout SeededRandom) -> [BooJarSpec] {
        var pool = Array(BooEngine.familyOrder.prefix(max(spec.colors, 10)))
        random.shuffle(&pool)
        pool = Array(pool.prefix(spec.colors))
        var bag: [Int] = []
        for c in pool {
            bag.append(contentsOf: repeatElement(c, count: BooEngine.familySize))
        }
        random.shuffle(&bag)

        var jars: [BooJarSpec] = []
        for i in 0..<spec.colors {
            jars.append(BooJarSpec(g: Array(bag[(i * 4)..<(i * 4 + 4)])))
        }

        var order = Array(jars.indices)
        random.shuffle(&order)
        var p = 0
        for _ in 0..<spec.lid {
            jars[order[p]].t = "lid"
            p += 1
        }
        for _ in 0..<spec.lock {
            let i = order[p]
            p += 1
            jars[i].t = "lock"
            let inside = Set(jars[i].g)
            let outside = pool.filter { !inside.contains($0) }
            let pick = Int(random.nextDouble() * Double(outside.count))
            jars[i].k = outside.indices.contains(pick) ? outside[pick] : nil
        }
        for _ in 0..<spec.tall {
            jars[order[p]].cap = 5
            p += 1
        }
        for _ in 0..<spec.lockEmpty {
            jars.append(BooJarSpec(g: [], t: "lock", k: pool[random.nextInt(pool.count)]))
        }
        for _ in 0..<spec.only {
            jars.append(BooJarSpec(g: [], t: "only", k: pool[random.nextInt(pool.count)]))
        }
        for _ in 0..<spec.empty {
            jars.append(BooJarSpec(g: []))
        }

        // Sleepers: never the top ghost.
        var slots: [(jar: Int, slot: Int)] = []
        for (a, jar) in jars.enumerated() {
            for b in jar.g.indices where b < jar.g.count - 1 { slots.append((a, b)) }
        }
        random.shuffle(&slots)
        let sleepers = min(slots.count, BooEngine.jsRound(Double(slots.count) * spec.sleep))
        for place in slots.prefix(sleepers) {
            jars[place.jar].g[place.slot] |= BooEngine.asleep
        }

        // Shy ghosts: awake, never at the bottom, never in a lid jar.
        var places: [(jar: Int, slot: Int)] = []
        for (a, jar) in jars.enumerated() where jar.t != "lid" {
            for b in jar.g.indices where b > 0 && jar.g[b] & BooEngine.asleep == 0 { places.append((a, b)) }
        }
        random.shuffle(&places)
        for place in places.prefix(spec.shy) {
            jars[place.jar].g[place.slot] |= BooEngine.shy
        }

        for i in jars.indices where jars[i].t != "lock" {
            var jar = BooJar(g: jars[i].g)
            _ = BooEngine.wake(&jar)
            jars[i].g = jar.g
        }
        return jars
    }
}
