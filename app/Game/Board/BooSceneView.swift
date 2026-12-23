import SpriteKit
import SwiftUI

/// Shows a BooBoardScene. Used in the place of SwiftUI's SpriteView, which stayed plain gray on the board
/// (TestFlight build 1): it was transparent and paused before it had drawn anything. Here
/// - the view is transparent before the scene is presented,
/// - the scene is presented once the view has a real size,
/// - a pause waits until the board has been drawn (BooBoardScene.wantsPause).
struct BooSceneView: UIViewRepresentable {
    let scene: BooBoardScene
    var isPaused = false

    func makeUIView(context: Context) -> BooSKView {
        let view = BooSKView(frame: .zero)
        view.waiting = scene
        scene.wantsPause = isPaused
        return view
    }

    func updateUIView(_ view: BooSKView, context: Context) {
        scene.wantsPause = isPaused
    }

    static func dismantleUIView(_ view: BooSKView, coordinator: ()) {
        view.waiting = nil
        view.presentScene(nil)
    }
}

final class BooSKView: SKView {
    /// Presented as soon as the view has a size.
    var waiting: BooBoardScene?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        allowsTransparency = true
        ignoresSiblingOrder = true
        isMultipleTouchEnabled = false
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("BooSKView is only made in code")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let scene = waiting, bounds.width > 40, bounds.height > 40 else { return }
        waiting = nil
        // An SKView is plain gray until its first frame. 0.011 is invisible, but still drawn.
        alpha = 0.011
        scene.onFirstDraw = { [weak self] in
            UIView.animate(withDuration: 0.12) { self?.alpha = 1 }
        }
        presentScene(scene)
        watch(scene, tries: 3)
    }

    /// Nothing drawn after a while: show the scene again.
    private func watch(_ scene: BooBoardScene, tries: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self, weak scene] in
            guard let self = self, let scene = scene, self.scene === scene, scene.drawnFrames == 0, tries > 0,
                  UIApplication.shared.applicationState == .active else { return }
            scene.isPaused = false
            self.isPaused = false
            self.presentScene(nil)
            self.presentScene(scene)
            self.watch(scene, tries: tries - 1)
        }
    }
}
