import UIKit

/// Short vibrations. Respects the game's own switch; iOS adds the system setting on top.
@MainActor
final class Haptics {
    var isOn = true

    private let light = UIImpactFeedbackGenerator(style: .light)
    private let medium = UIImpactFeedbackGenerator(style: .medium)
    private let heavy = UIImpactFeedbackGenerator(style: .heavy)
    private let selection = UISelectionFeedbackGenerator()
    private let notice = UINotificationFeedbackGenerator()

    /// Call when a level starts, so the first tap has no delay.
    func prepare() {
        guard isOn else { return }
        light.prepare()
        medium.prepare()
        notice.prepare()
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
    }

    func success() {
        guard isOn else { return }
        notice.notificationOccurred(.success)
    }

    func mistake() {
        guard isOn else { return }
        notice.notificationOccurred(.error)
    }
}
