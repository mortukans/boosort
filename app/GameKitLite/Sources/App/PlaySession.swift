import Combine
import Foundation

enum GameMode: String {
    case journey, daily, endless
}

/// The contract between a game board and the shell around it.
/// The board reads `mode`, `level` and `seed`, calls the three report methods, and continues when `revives` goes up.
@MainActor
final class PlaySession: ObservableObject {
    enum Report: Equatable {
        case won(stars: Int, score: Int)
        /// Journey and daily: failed. Endless: game over.
        case failed(score: Int)
    }

    let mode: GameMode
    let level: Int
    /// For daily and endless boards: feed it to SeededRandom.
    let seed: UInt32
    let startedAt = Date()

    @Published private(set) var report: Report?
    /// Goes up by one after each revive. The board then gives back a heart, frees a pad, and so on.
    @Published private(set) var revives = 0

    /// Revives and continues used on this board or run, also those from before the app was closed (R01 B-014).
    @Published private(set) var revivesUsed = 0
    /// Seconds until the last ghost of the winning move has landed. The celebration waits for it.
    private(set) var landing: TimeInterval = 0
    /// The result is booked. The board must not be saved any more.
    var isClosed = false

    var onMove: (() -> Void)?

    init(mode: GameMode, level: Int, seed: UInt32) {
        self.mode = mode
        self.level = level
        self.seed = seed
    }

    /// Call on every accepted move.
    func reportMove() {
        onMove?()
    }

    func reportWin(stars: Int, score: Int = 0, landing: TimeInterval = 0) {
        guard report == nil else { return }
        self.landing = landing
        report = .won(stars: stars, score: score)
    }

    func reportFail(score: Int = 0) {
        guard report == nil else { return }
        report = .failed(score: score)
    }

    func revive() {
        guard case .some(.failed) = report else { return }
        report = nil
        revivesUsed += 1
        revives += 1
    }

    /// A saved board comes back: remember what it has used. Does not start a revive.
    func restore(revivesUsed: Int) {
        self.revivesUsed = revivesUsed
    }

    /// Clears a fail without counting a revive (the fail panel's "take one move back").
    func resume() {
        guard case .some(.failed) = report else { return }
        report = nil
    }

    var secondsPlayed: Int {
        return max(0, Int(Date().timeIntervalSince(startedAt)))
    }

    /// The journey level for the ad rules. Daily and endless go by overall progress instead.
    var journeyLevel: Int? {
        return mode == .journey ? level : nil
    }
}
