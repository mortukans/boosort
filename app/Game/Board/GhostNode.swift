import SpriteKit
import UIKit

/// The twelve families in the order of the color number in levels.json.
enum GhostFamily: Int, CaseIterable {
    case ember, pip, merlo, fizz, moss, dot, nap, rex, rosie, cocoa, patch, nox

    /// "ember", as used in sprite names: ghost_ember_stack_idle.
    var id: String { return String(describing: self) }

    /// Glow and particle color, tokens.json "colors.ghosts".
    var glow: UIColor {
        let hex: [UInt32] = [
            0xFF3B45, 0xFF8A1F, 0xFFD024, 0xA5F02A, 0x12C274, 0x2FE6EA,
            0x2F7DFF, 0x7F45FF, 0xFF7CC3, 0xC07A45, 0xDFE8FF, 0x5A63E8
        ]
        return UIColor(rgb: hex[rawValue])
    }
}

extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(
            red: CGFloat((rgb >> 16) & 255) / 255,
            green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255,
            alpha: 1
        )
    }
}

/// One ghost: glow, body picture, and small marks. Expressions are finished pictures, so changing a face is one texture swap.
final class GhostNode: SKNode {
    enum Pose: String {
        case stack, free
    }

    let family: GhostFamily
    private(set) var isAsleep: Bool
    private(set) var isShy: Bool
    /// True from the first pour action to the landing. The scene does not move the ghost while this is on.
    var isFlying = false

    private let glowNode: SKSpriteNode
    private let body = SKSpriteNode()
    private let questionMark: SKSpriteNode
    private let shyBadge = SKShapeNode()
    private var w: CGFloat
    private var pose: Pose = .stack
    private var face = "idle"

    init(ghost: Ghost, width w: CGFloat) {
        family = GhostFamily(rawValue: ghost & 15) ?? .ember
        isAsleep = ghost & BooEngine.asleep != 0
        isShy = ghost & BooEngine.shy != 0
        self.w = w
        glowNode = SKSpriteNode(texture: SKTexture(imageNamed: "fx_glow"))
        questionMark = SKSpriteNode(texture: SKTexture(imageNamed: "face_q"))
        super.init()

        glowNode.color = family.glow
        glowNode.colorBlendFactor = 1
        glowNode.blendMode = .add
        glowNode.alpha = 0.5
        glowNode.zPosition = -1
        addChild(glowNode)

        body.anchorPoint = CGPoint(x: 0.5, y: 0.455)
        addChild(body)

        questionMark.zPosition = 2
        addChild(questionMark)

        shyBadge.fillColor = UIColor(rgb: 0xFFF6E6)
        shyBadge.strokeColor = UIColor(rgb: 0xE0357F)
        shyBadge.zPosition = 3
        addChild(shyBadge)

        resize(to: w)
        refresh()
        startIdle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("GhostNode is only made in code")
    }

    func resize(to w: CGFloat) {
        self.w = w
        glowNode.size = CGSize(width: w * 2.4, height: w * 1.9)
        questionMark.size = CGSize(width: w * 0.52, height: w * 0.52)
        questionMark.position = CGPoint(x: 0, y: -w * 0.24)
        // PORT: replace the plain dot by the two arrows of badge() in board.js.
        shyBadge.path = CGPath(ellipseIn: CGRect(x: -w * 0.13, y: -w * 0.13, width: w * 0.26, height: w * 0.26), transform: nil)
        shyBadge.lineWidth = max(1, w * 0.04)
        shyBadge.position = CGPoint(x: w * 0.33, y: w * 0.12)
        refresh()
    }

    // MARK: Looks

    private func refresh() {
        let name: String
        if isAsleep {
            name = "ghost_asleep_stack"
        } else if pose == .free {
            name = "ghost_\(family.id)_free_\(face == "blink" ? "idle" : face)"
        } else {
            name = "ghost_\(family.id)_stack_\(face == "sleep" ? "blink" : face)"
        }
        let texture = GhostTextures.shared.texture(name)
        body.texture = texture
        let scale = w * JarGeometry.ghostWidth * (pose == .free ? 0.82 : 1) / JarGeometry.ghostPictureBody
        let pixels = GhostTextures.shared.pixelSize(name)
        body.size = CGSize(width: pixels.width * scale, height: pixels.height * scale)
        questionMark.isHidden = !isAsleep
        shyBadge.isHidden = !isShy || isAsleep
        glowNode.isHidden = isAsleep
    }

    func setPose(_ pose: Pose) {
        guard self.pose != pose else { return }
        self.pose = pose
        refresh()
    }

    /// "idle", "happy", "worried" or "blink". Falls back to idle after `seconds`.
    func show(_ face: String, for seconds: TimeInterval) {
        guard !isAsleep else { return }
        self.face = face
        refresh()
        run(.sequence([.wait(forDuration: seconds), .run { [weak self] in
            self?.face = "idle"
            self?.refresh()
        }]), withKey: "face")
    }

    func wakeUp() {
        guard isAsleep else { return }
        isAsleep = false
        show("happy", for: 0.6)
        squash(0.30)
    }

    /// After an undo, a ghost that was seen stays awake but gets its shy swap back.
    func setShy(_ isShy: Bool) {
        self.isShy = isShy
        refresh()
    }

    // MARK: Movement

    /// Damped wave: amount x e^(-6.5t) x cos(21t) for 0.7 s. Landing 0.24, neighbors 0.13 and 0.065.
    func squash(_ amount: CGFloat) {
        let action = SKAction.customAction(withDuration: 0.7) { node, elapsed in
            guard let ghost = node as? GhostNode else { return }
            let q = amount * CGFloat(exp(-6.5 * Double(elapsed)) * cos(21 * Double(elapsed)))
            ghost.body.xScale = 1 + q * 0.75
            ghost.body.yScale = 1 - q
        }
        let rest = SKAction.run { [weak self] in
            self?.body.setScale(1)
        }
        run(.sequence([action, rest]), withKey: "squash")
    }

    /// Stretch while leaving or entering a jar.
    func stretch(x: CGFloat, y: CGFloat) {
        removeAction(forKey: "squash")
        body.xScale = x
        body.yScale = y
    }

    private func startIdle() {
        let breath = SKAction.sequence([
            .scaleY(to: 1.012, duration: 1.95).eased(.easeInEaseOut),
            .scaleY(to: 0.988, duration: 1.95).eased(.easeInEaseOut)
        ])
        // Starts after the level intro (at most 1.2 s), because both change the scale.
        run(.sequence([.wait(forDuration: Double.random(in: 1.2...3.2)), .repeatForever(breath)]), withKey: "breath")
        let blink = SKAction.sequence([
            .wait(forDuration: 4.4, withRange: 5.2),
            .run { [weak self] in
                guard let self = self, self.face == "idle", !self.isFlying else { return }
                self.show("blink", for: 0.13)
            }
        ])
        run(.repeatForever(blink), withKey: "blink")
    }
}

extension SKAction {
    func eased(_ mode: SKActionTimingMode) -> SKAction {
        timingMode = mode
        return self
    }
}

/// Keeps one texture per picture, so many ghosts with the same face draw in one batch.
@MainActor
final class GhostTextures {
    static let shared = GhostTextures()

    private var textures: [String: SKTexture] = [:]

    func texture(_ name: String) -> SKTexture {
        if let found = textures[name] { return found }
        let made = SKTexture(imageNamed: name)
        textures[name] = made
        return made
    }

    /// The catalog stores the pictures as @3x, so points x 3 are the pixels sprites.json speaks about.
    func pixelSize(_ name: String) -> CGSize {
        let points = texture(name).size()
        return CGSize(width: points.width * 3, height: points.height * 3)
    }
}
