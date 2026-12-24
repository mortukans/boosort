import QuartzCore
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

/// One ghost: glow, body picture and small marks. Expressions are finished pictures, so a new face is one texture swap.
/// Breathing, blinking, squash and faces are driven by `tick(now:)`, which the scene calls once per frame:
/// no endless actions per ghost, and motion depends on time, not on frames.
final class GhostNode: SKNode {
    enum Pose {
        case stack, free
    }

    enum Glow {
        /// Soft column inside the jar.
        case band
        /// Round glow while flying (2 W) or hovering over a selected jar (2.3 W).
        case flying, selected
        case none
    }

    let family: GhostFamily
    private(set) var isAsleep: Bool
    private(set) var isShy: Bool
    /// True from the first pour action to the landing. The scene does not move the ghost while this is on.
    var isFlying = false
    /// In the light ribbon phase of a flight: the scene draws the ribbon and star dust behind it.
    var leavesTrail = false
    /// Ribbon width factor (the big ghost uses its size).
    var trailScale: CGFloat = 1
    var trailLast: CGPoint?
    var dustAt: TimeInterval = 0
    /// Calm mode: no bobbing of the question mark.
    var isCalm = false

    private let glowNode: SKSpriteNode
    private let body = SKSpriteNode()
    private let questionMark: SKSpriteNode
    private let shyBadge: SKSpriteNode
    private let helperMark: SKSpriteNode
    private var w: CGFloat
    private(set) var pose: Pose = .stack
    private var glowMode: Glow = .band
    private var showsHelper = false
    private var isBig = false

    // Face and motion state.
    private var face = "idle"
    private var faceUntil: TimeInterval = 0
    private var blinkAt: TimeInterval
    private var shownName = ""
    /// The base sizes ignore the face: it is only a texture swap.
    private(set) var stretchX: CGFloat = 1
    private var stretchY: CGFloat = 1
    private var squashAmount: CGFloat = 0
    private var squashStart: TimeInterval = -10
    private let phase: Double

    init(ghost: Ghost, width w: CGFloat) {
        family = GhostFamily(rawValue: ghost & 15) ?? .ember
        isAsleep = ghost & BooEngine.asleep != 0
        isShy = ghost & BooEngine.shy != 0
        self.w = w
        phase = Double.random(in: 0...10)
        blinkAt = CACurrentMediaTime() + 0.8 + Double.random(in: 0...5)
        glowNode = SKSpriteNode(texture: BooArt.shared.glowBand)
        questionMark = SKSpriteNode(texture: BooArt.shared.image("face_q"))
        shyBadge = SKSpriteNode(texture: BooArt.shared.shyBadge)
        helperMark = SKSpriteNode(texture: BooArt.shared.symbol(GhostFamily(rawValue: ghost & 15) ?? .ember))
        super.init()

        glowNode.color = family.glow
        glowNode.colorBlendFactor = 1
        glowNode.blendMode = .add
        glowNode.alpha = 0.55
        // Below every ghost of the jar: ghosts sit at 26 to 30, their glows at 21 to 25.
        glowNode.zPosition = -5
        addChild(glowNode)

        body.anchorPoint = CGPoint(x: 0.5, y: 0.455)
        addChild(body)

        questionMark.zPosition = 2
        addChild(questionMark)
        shyBadge.zPosition = 3
        addChild(shyBadge)
        helperMark.zPosition = 2.5
        addChild(helperMark)

        resize(to: w)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("GhostNode is only made in code")
    }

    func resize(to w: CGFloat) {
        self.w = w
        questionMark.size = CGSize(width: w * 0.52, height: w * 0.52)
        // badge(x + .33 W, y - .12 W, .15 W): the 48 pt picture has a circle of radius 20.
        let badge = w * 0.15 * 48 / 20
        shyBadge.size = CGSize(width: badge, height: badge)
        shyBadge.position = CGPoint(x: w * 0.33, y: w * 0.12)
        applyGlow()
        refresh(force: true)
    }

    var helper: Bool {
        get { return showsHelper }
        set {
            showsHelper = newValue
            refresh(force: true)
        }
    }

    // MARK: Looks

    private func textureName() -> String {
        if isAsleep { return "ghost_asleep_stack" }
        if pose == .free {
            // The free pose has no blink picture: closed eyes are "sleep" there.
            let f = face == "blink" ? "sleep" : face
            return "ghost_\(family.id)_free_\(f)"
        }
        return "ghost_\(family.id)_stack_\(face == "sleep" ? "blink" : face)"
    }

    private func refresh(force: Bool = false) {
        let name = textureName()
        if !force && name == shownName { return }
        shownName = name
        let textures = GhostTextures.shared
        body.texture = textures.texture(name)
        let scale = w * JarGeometry.ghostWidth * (pose == .free ? 0.82 : 1) / JarGeometry.ghostPictureBody
        let pixels = textures.pixelSize(name)
        body.size = CGSize(width: pixels.width * scale, height: pixels.height * scale)
        questionMark.isHidden = !isAsleep
        shyBadge.isHidden = !isShy || isAsleep
        helperMark.isHidden = !showsHelper || isAsleep
        // drawSym(.58 u, .42 u, .15 u) where u is the body width / 1.84 (stack) or / 1.68 (free).
        let u = w * JarGeometry.ghostWidth * (pose == .free ? 0.82 / 1.68 : 1 / 1.84)
        helperMark.position = CGPoint(x: 0.58 * u, y: -0.42 * u)
        helperMark.size = CGSize(width: 0.6 * u, height: 0.6 * u)
        applyGlow()
    }

    func setPose(_ pose: Pose) {
        guard self.pose != pose else { return }
        self.pose = pose
        refresh()
    }

    func setGlow(_ mode: Glow) {
        guard glowMode != mode else { return }
        glowMode = mode
        applyGlow()
    }

    private func applyGlow() {
        if isBig {
            glowNode.texture = BooArt.shared.image("fx_glow")
            glowNode.size = CGSize(width: w * 2.5, height: w * 2.5)
            glowNode.alpha = 0.75
            glowNode.isHidden = false
            return
        }
        glowNode.isHidden = isAsleep || glowMode == .none
        switch glowMode {
        case .band, .none:
            glowNode.texture = BooArt.shared.glowBand
            glowNode.size = CGSize(width: w * 1.1, height: w * 1.84)
            glowNode.alpha = 0.55
        case .flying:
            glowNode.texture = BooArt.shared.image("fx_glow")
            glowNode.size = CGSize(width: w * 2, height: w * 2)
            glowNode.alpha = 0.55
        case .selected:
            glowNode.texture = BooArt.shared.image("fx_glow")
            glowNode.size = CGSize(width: w * 2.3, height: w * 2.3)
            glowNode.alpha = 0.55
        }
    }

    /// The big free ghost: a round glow of 2.5 W at 75%, which scales with the ghost.
    func makeBig() {
        isBig = true
        applyGlow()
    }

    /// "idle", "happy", "worried", "blink" or "wow" (shown as happy: there is no wow picture). Back to idle after `seconds`.
    func show(_ face: String, for seconds: TimeInterval) {
        guard !isAsleep else { return }
        self.face = face == "wow" ? "happy" : face
        faceUntil = CACurrentMediaTime() + seconds
        refresh()
    }

    func wakeUp() {
        guard isAsleep else { return }
        isAsleep = false
        show("wow", for: 0.6)
        squash(0.30)
        refresh(force: true)
    }

    /// After an undo, a ghost that was seen stays awake but gets its shy swap back.
    func setShy(_ isShy: Bool) {
        guard self.isShy != isShy else { return }
        self.isShy = isShy
        refresh(force: true)
    }

    // MARK: Movement

    /// Damped wave: amount x e^(-6.5t) x cos(21t) for 0.7 s. Landing 0.24, neighbors 0.13 and 0.065.
    func squash(_ amount: CGFloat) {
        squashAmount = amount
        squashStart = CACurrentMediaTime()
    }

    /// Stretch while leaving, flying or entering a jar. (1, 1) is the resting shape.
    func stretch(x: CGFloat, y: CGFloat) {
        stretchX = x
        stretchY = y
        body.xScale = x
        body.yScale = y
    }

    /// Called by the scene every frame for the ghosts on the board.
    func tick(now: TimeInterval) {
        if !isAsleep {
            var changed = false
            if now >= faceUntil, face != "idle" {
                face = "idle"
                changed = true
            }
            // Blink 130 ms every 1.8 to 7 s.
            if face == "idle", !isFlying, !isCalm, pose == .stack, now > blinkAt {
                face = "blink"
                faceUntil = now + 0.13
                blinkAt = now + 1.8 + Double.random(in: 0...5.2)
                changed = true
            }
            // A texture name is only built when the face really changed: nothing is allocated per frame.
            if changed { refresh() }
        }
        var sx = stretchX
        var sy = stretchY
        var dy: CGFloat = 0
        let t = now - squashStart
        if t >= 0 && t < 0.7 {
            let q = squashAmount * CGFloat(exp(-6.5 * t) * cos(21 * t))
            sy *= 1 - q
            sx *= 1 + q * 0.75
            dy = -q * w * 0.26
        }
        if !isFlying && !isCalm {
            let b = CGFloat(sin(now / (isAsleep ? 0.9 : 0.62) + phase))
            sy *= 1 + b * 0.012
            sx *= 1 - b * 0.008
        }
        body.xScale = sx
        body.yScale = sy
        body.position.y = dy
        if isAsleep {
            let bob = isCalm ? 0 : CGFloat(sin(now / 0.9 + phase)) * w * 0.015
            questionMark.position = CGPoint(x: 0, y: -w * 0.24 + dy + bob)
        }
    }
}

/// Keeps one texture per picture, so many ghosts with the same face draw in one batch.
final class GhostTextures {
    static let shared = GhostTextures()

    private var textures: [String: SKTexture] = [:]
    private var sizes: [String: CGSize] = [:]

    func texture(_ name: String) -> SKTexture {
        if let found = textures[name] { return found }
        let made = SKTexture(imageNamed: name)
        textures[name] = made
        return made
    }

    /// The catalog stores the pictures as @3x, so points x 3 are the pixels sprites.json speaks about.
    func pixelSize(_ name: String) -> CGSize {
        if let found = sizes[name] { return found }
        let points = texture(name).size()
        let size = CGSize(width: points.width * 3, height: points.height * 3)
        sizes[name] = size
        return size
    }

    /// Loads every picture a board needs before the first frame.
    func preload(families: [Int], completion: @escaping () -> Void) {
        var list: [SKTexture] = [texture("ghost_asleep_stack")]
        for color in families {
            guard let family = GhostFamily(rawValue: color) else { continue }
            for face in ["idle", "blink", "happy", "worried"] { list.append(texture("ghost_\(family.id)_stack_\(face)")) }
            for face in ["idle", "happy", "sleep", "worried"] { list.append(texture("ghost_\(family.id)_free_\(face)")) }
        }
        SKTexture.preload(list, withCompletionHandler: completion)
    }
}
