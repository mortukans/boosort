import SwiftUI

// ─────────────────────────────────────────────────────────────────────────────
// SHARED CONTRACT between the screen files. Owned by the integrator (do not edit
// in a feature agent: if you need something here, write it in your own file as
// an extension, or note it in your report).
//
// Navigation: every screen reads `@EnvironmentObject var nav: BooNav` and
// `@EnvironmentObject var services: GameServices`, and has an init with NO
// arguments (or only the associated value of its route). BooShell (Game/App/
// BooShell.swift) switches on `nav.route` and presents `nav.sheet`.
//
// Text: every visible string comes from Resources/strings.en.json via L("key")
// or L("key", ["n": "5"]) — placeholders are written {n}, {a}, {b} ... in the JSON.
// ─────────────────────────────────────────────────────────────────────────────

/// What a play screen is asked to play.
struct BooPlayRequest: Hashable {
    var mode: GameMode
    /// Journey: level 1...300. Daily: day number since 2026-01-01. Endless: board number (starts at 1).
    var level: Int
}

/// Full-screen places.
enum BooRoute: Hashable {
    case splash
    case home
    case map
    case play(BooPlayRequest)
    case daily          // 15 daily intro
    case endless        // 16 endless intro (17 play = .play(.endless), 18 over = a panel inside play)
    case house          // 19
    case families       // 20
    case shop           // 23
    case settings       // 25
}

/// Panels and sheets over the current route.
enum BooSheet: Identifiable, Hashable {
    case howToPlay              // 11
    case familyCard(Int)        // 21, family index 0...
    case gift                   // 22
    case pass(from: String)     // 24, `from` = analytics place
    case needMore(String)       // 14, what is missing: "coins" | "hints" | "jars"

    var id: String {
        switch self {
        case .howToPlay: return "howToPlay"
        case .familyCard(let i): return "family-\(i)"
        case .gift: return "gift"
        case .pass(let from): return "pass-\(from)"
        case .needMore(let what): return "need-\(what)"
        }
    }
}

@MainActor
final class BooNav: ObservableObject {
    @Published private(set) var route: BooRoute
    @Published var sheet: BooSheet?
    /// A short message over any screen, such as "+30 coins". Goes away by itself.
    @Published private(set) var note: String?
    private var noteTask: Task<Void, Never>?
    private var stack: [BooRoute] = []

    init(start: BooRoute = .splash) {
        self.route = start
    }

    /// Go to a place. Home clears the back stack.
    func go(_ next: BooRoute) {
        if next == .home { stack = [] } else if route != .splash { stack.append(route) }
        route = next
        sheet = nil
    }

    /// Back to where we came from (home if nothing).
    func back() {
        route = stack.popLast() ?? .home
        sheet = nil
    }

    /// Replace the current route without adding to the back stack (e.g. Next level).
    func replace(with next: BooRoute) {
        route = next
        sheet = nil
    }

    func show(_ s: BooSheet) { sheet = s }
    func dismissSheet() { sheet = nil }

    func say(_ text: String) {
        note = text
        UIAccessibility.post(notification: .announcement, argument: text)
        noteTask?.cancel()
        noteTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            if Task.isCancelled { return }
            self?.note = nil
        }
    }

    /// The pass holder's 100 coins of the day, once: on Home, on a new day while the game is open, right after buying.
    func payPassCoins(_ services: GameServices, isPass: Bool? = nil) {
        let paid = services.economy.claimPassGift(isPass: isPass ?? services.store.isPass)
        guard paid > 0 else { return }
        services.feel(.coin)
        say(L("toast.coins", n: paid))
    }

    func play(level: Int) { go(.play(BooPlayRequest(mode: .journey, level: level))) }
}

// MARK: - Strings

enum BooStrings {
    static let table: [String: String] = {
        guard let url = Bundle.main.url(forResource: "strings.en", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        var out: [String: String] = [:]
        for (key, value) in object {
            if let text = value as? String { out[key] = text }
        }
        return out
    }()
}

/// Text for a key in strings.en.json, with {placeholders} filled in. Missing key → the key itself (visible in screenshots).
func L(_ key: String, _ args: [String: String] = [:]) -> String {
    var text = BooStrings.table[key] ?? key
    for (name, value) in args {
        text = text.replacingOccurrences(of: "{\(name)}", with: value)
    }
    return text
}

/// Convenience for one number placeholder {n}.
func L(_ key: String, n: Int) -> String {
    return L(key, ["n": String(n)])
}
