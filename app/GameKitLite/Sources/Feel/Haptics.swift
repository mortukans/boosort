import UIKit

/// The kinds of vibration the sound list (09_AUDIO/sounds.json, field "haptic") and GAME-DESIGN.md section 11 use.
enum HapticKind: String, CaseIterable {
    case none, light, medium, heavy, rigid, soft, selection, success, warning, error
}

/// Short vibrations. Respects the game's own switch; iOS adds the system setting on top.
@MainActor
final class Haptics {
    var isOn = true

    private let light = UIImpactFeedbackGenerator(style: .light)
    private let medium = UIImpactFeedbackGenerator(style: .medium)
    private let heavy = UIImpactFeedbackGenerator(style: .heavy)
    private let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private let soft = UIImpactFeedbackGenerator(style: .soft)
    private let selection = UISelectionFeedbackGenerator()
    private let notice = UINotificationFeedbackGenerator()

    /// Call when a level starts, so the first tap has no delay.
    func prepare() {
        guard isOn else { return }
        light.prepare()
        medium.prepare()
        notice.prepare()
        selection.prepare()
        soft.prepare()
        rigid.prepare()
    }

    /// Buttons, picking something up.
    func tap() {
        guard isOn else { return }
        light.impactOccurred()
        light.prepare()
    }

    /// Placing, landing, a normal clear.
    func thump() {
        guard isOn else { return }
        medium.impactOccurred()
        medium.prepare()
    }

    /// Big clears and celebrations. `strength` from 0 to 1.
    func boom(strength: CGFloat = 1) {
        guard isOn else { return }
        heavy.impactOccurred(intensity: min(1, max(0, strength)))
    }

    func tick() {
        guard isOn else { return }
        selection.selectionChanged()
        selection.prepare()
    }

    func success() {
        guard isOn else { return }
        notice.notificationOccurred(.success)
    }

    func mistake() {
        guard isOn else { return }
        notice.notificationOccurred(.error)
    }

    // MARK: Added for Boo Sort

    /// A refused move (GAME-DESIGN.md: "Refused ... warning").
    func warning() {
        guard isOn else { return }
        notice.notificationOccurred(.warning)
    }

    /// A short hard click (cork pop, combo 5).
    func snap() {
        guard isOn else { return }
        rigid.impactOccurred()
        rigid.prepare()
    }

    /// A soft cushioned bump (swirl, hint, panel).
    func puff() {
        guard isOn else { return }
        soft.impactOccurred()
        soft.prepare()
    }

    /// Plays any kind by name. `.none` does nothing.
    func play(_ kind: HapticKind) {
        switch kind {
        case .none: break
        case .light: tap()
        case .medium: thump()
        case .heavy: boom()
        case .rigid: snap()
        case .soft: puff()
        case .selection: tick()
        case .success: success()
        case .warning: warning()
        case .error: mistake()
        }
    }

    /// The vibration sounds.json gives the sound with this name ("coin", "star3", "ghost_swirl" ...).
    func play(forSound name: String) {
        play(BooSoundCatalog.haptic(for: name))
    }
}
