import SpriteKit
import UIKit

/// The glass of one jar: back layer, front layer, and what hangs on it. The ghosts are children of the scene's ghost
/// layer, not of this node, so they can fly from jar to jar without changing parents.
///
/// Order from back to front: shelf 0, glow 5, jar back 10, ghosts 20 (the top slot first, so a hat covers the ghost
/// above), jar front 40, lid, lock and plaque 45, flying ghosts 60, texts 80.
@MainActor
final class JarNode {
    let back: SKSpriteNode
    let front: SKSpriteNode
    let extras = SKNode()
    private let lamp = SKSpriteNode(imageNamed: "fx_glow")
    private var w: CGFloat
    private var height: CGFloat = 0

    init(jar: BooJar, style: String, width w: CGFloat) {
        self.w = w
        back = SKSpriteNode(imageNamed: "jar_\(style)_\(jar.cap)_back")
        front = SKSpriteNode(imageNamed: "jar_\(style)_\(jar.cap)_front")
        back.zPosition = 10
        front.zPosition = 40
        extras.zPosition = 45
        lamp.blendMode = .add
        lamp.colorBlendFactor = 1
        lamp.alpha = 0
        lamp.zPosition = 15
        if jar.type == .only, let family = GhostFamily(rawValue: jar.key) {
            // PORT: jarSprite() paints crystal jars from the family color. A tint on the classic glass comes close.
            for layer in [back, front] {
                layer.color = family.glow
                layer.colorBlendFactor = 0.55
            }
        }
    }

    func add(to scene: SKNode) {
        for node in [back, front, extras, lamp] as [SKNode] { scene.addChild(node) }
    }

    func place(_ slot: BoardLayout.Slot, jar: BooJar, width w: CGFloat) {
        self.w = w
        height = slot.height
        // The picture is 1.5 W wide and W * 0.30 higher than the jar. Its anchor is the bottom center of the glass.
        let size = CGSize(width: w * 1.5, height: slot.height + w * 0.3)
        let anchor = CGPoint(x: 0.5, y: w * 0.15 / size.height)
        for layer in [back, front] {
            layer.size = size
            layer.anchorPoint = anchor
            layer.position = slot.foot
        }
        extras.position = slot.foot
        lamp.position = CGPoint(x: slot.foot.x, y: slot.foot.y + slot.height * 0.42)
        lamp.size = CGSize(width: w * 3.4, height: w * 4.2)
        rebuildExtras(for: jar)
    }

    func rebuildExtras(for jar: BooJar) {
        extras.removeAllChildren()
        switch jar.type {
        case .normal:
            break
        case .lid:
            let lid = SKSpriteNode(imageNamed: "icon_lid")
            lid.size = CGSize(width: w * 1.18, height: w * 1.18)
            lid.position = CGPoint(x: 0, y: height + w * 0.01)
            extras.addChild(lid)
        case .lock:
            // PORT: the two chains and the dark veil of lock() in board.js.
            let candle = SKSpriteNode(imageNamed: "icon_candle")
            candle.size = CGSize(width: w * 0.86, height: w * 0.86)
            candle.position = CGPoint(x: 0, y: height * 0.46 + w * 0.37)
            extras.addChild(candle)
            addPlaque(family: jar.key, radius: w * 0.27, at: CGPoint(x: 0, y: height * 0.46 - w * 0.30))
        case .only:
            addPlaque(family: jar.key, radius: w * 0.25, at: CGPoint(x: 0, y: w * 0.20))
        }
        // A new layout or an undo of another jar must not take the cork off a lantern.
        if jar.done { extras.addChild(makeCork()) }
    }

    private func makeCork() -> SKSpriteNode {
        let cork = SKSpriteNode(imageNamed: "icon_cork")
        cork.size = CGSize(width: w * 0.92, height: w * 0.92)
        cork.position = CGPoint(x: 0, y: height - w * 0.12)
        return cork
    }

    private func addPlaque(family key: Int, radius: CGFloat, at position: CGPoint) {
        guard let family = GhostFamily(rawValue: key) else { return }
        let disc = SKShapeNode(circleOfRadius: radius)
        disc.fillColor = UIColor(rgb: 0xF6DDB8)
        disc.strokeColor = UIColor(rgb: 0x8A4F3A)
        disc.lineWidth = radius * 0.14
        disc.position = position
        let face = SKSpriteNode(imageNamed: "ghost_\(family.id)_stack_idle")
        let scale = radius * 1.5 / JarGeometry.ghostPictureBody
        let pixels = GhostTextures.shared.pixelSize("ghost_\(family.id)_stack_idle")
        face.anchorPoint = CGPoint(x: 0.5, y: 0.455)
        face.size = CGSize(width: pixels.width * scale, height: pixels.height * scale)
        face.zPosition = 1
        disc.addChild(face)
        extras.addChild(disc)
    }

    /// The jar of a freed family stays on the shelf as a lantern with a cork.
    func lightLantern(color: UIColor, after delay: TimeInterval) {
        lamp.color = color
        lamp.run(.sequence([.wait(forDuration: delay), .fadeAlpha(to: 0.95, duration: 0.6).eased(.easeOut)]))
        let cork = makeCork()
        let rest = cork.position
        cork.position = CGPoint(x: 0, y: rest.y + w * 0.8)
        cork.alpha = 0
        extras.addChild(cork)
        cork.run(.sequence([
            .wait(forDuration: delay + 0.42),
            .group([.fadeIn(withDuration: 0.1), .move(to: rest, duration: 0.26).eased(.easeIn)])
        ]))
        // PORT: five fireflies circling inside, see lantern() in board.js.
    }

    func putOut() {
        lamp.removeAllActions()
        lamp.alpha = 0
    }

    /// Shake 0.11 W, about four turns in 380 ms.
    func shake() {
        let reach = w * 0.11
        let action = SKAction.customAction(withDuration: 0.38) { [weak self] _, elapsed in
            guard let self = self else { return }
            let q = CGFloat(elapsed) / 0.38
            let dx = sin(q * 26) * (1 - q) * reach
            for layer in [self.back, self.front, self.extras] as [SKNode] {
                layer.position.x = self.lamp.position.x + dx
            }
        }
        back.run(action, withKey: "shake")
    }
}
