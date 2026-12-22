import Foundation

/// Decides when to ask for an App Store rating. Only after a good win, never after a fail, never right after an ad.
/// iOS itself shows the window at most three times a year. Never link the question to a reward and never pre-filter
/// ("Do you like the game?"): both break Apple's rules.
enum ReviewPrompt {
    struct Facts: Equatable {
        var didWin: Bool
        var stars: Int
        var level: Int
        var dayNumber: Int
        var adWasJustShown: Bool
        var lastAskedAt: Date?
        var lastAskedVersion: String
        var currentVersion: String
        var now: Date
    }

    static func shouldAsk(_ facts: Facts, rules: ReviewRules) -> Bool {
        guard facts.didWin, !facts.adWasJustShown else { return false }
        guard facts.stars >= rules.minStars, facts.level >= rules.minLevel else { return false }
        guard facts.dayNumber >= rules.minDay else { return false }
        guard facts.lastAskedVersion != facts.currentVersion else { return false }
        if let last = facts.lastAskedAt {
            let days = facts.now.timeIntervalSince(last) / 86_400
            guard days >= Double(rules.minDaysBetweenAsks) else { return false }
        }
        return true
    }
}
