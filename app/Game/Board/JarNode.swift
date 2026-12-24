import QuartzCore
import SpriteKit
import UIKit

/// The glass of one jar and everything that belongs to it. The ghosts are children of the scene, not of this node,
/// so they can fly from jar to jar without changing parents.
///
/// Fixed layers (zPosition), drawing order of board.js draw():
/// shelf 0, additive light behind the jars 5, jar back 10, ghost glows 21-25, ghosts 26-30 (the top slot first, so a
/// hat covers the ghost above), melting ghosts 33, lantern light 35, jar front 40, candle veil 44, lid / lock /
/// plaque / cork 45, candle flame 46, ribbons 55, selected and flying ghosts 60+, big ghost 70, rings and corks 72,
/// particles 75, hint 80, counter row 85, words 90.
final class JarNode {
    let back: SKSpriteNode
    let front: SKSpriteNode
    let extras = SKNode()
    /// Additive light behind the jar: run glows, bottom glow, lantern glows, merge glow.
    let light = SKNode()
    /// The lantern inside the glass.
    let lamp = SKNode()

    private var w: CGFloat
    private(set) var height: CGFloat = 0
    private var foot: CGPoint = .zero
    private var isPlaced = false
    private let style: String
    private var cap: Int
    private var tint: UIColor?

    // Glows of the runs of one family (board.js draw(), additive part).
    private var runGlows: [SKSpriteNode] = []
    private var runPhase: [CGFloat] = []
    private var runBase: [CGFloat] = []
    private let bottomGlow = SKSpriteNode(texture: BooArt.shared.image("fx_glow"))
    private let mergeGlow = SKSpriteNode(texture: BooArt.shared.image("fx_glow"))

    // Lantern (lantern() in board.js).
    private let outerGlow = SKSpriteNode(texture: BooArt.shared.image("fx_glow"))
    private let footGlow = SKSpriteNode(texture: BooArt.shared.image("fx_glow"))
    private let lampFill: SKSpriteNode
    private let lampGlow = SKSpriteNode(texture: BooArt.shared.image("fx_glow"))
    private let lampCore = SKSpriteNode(texture: BooArt.shared.image("fx_glow"))
    private var fireflies: [SKSpriteNode] = []
    private var fireGlows: [SKSpriteNode] = []
    private let cork = SKSpriteNode(texture: BooArt.shared.image("icon_cork"))
    private(set) var lanternStart: TimeInterval?
    private var lanternColor = UIColor.white

    // Candle lock.
    private var flame: SKSpriteNode?
    private var flameBase: CGFloat = 0

    /// Sideways shake, intro drop, scale-in of a new jar, the squeeze of a pulse.
    var offset: CGPoint = .zero { didSet { applyPosition() } }
    private var shakeX: CGFloat = 0
    var isCalm = false
    private var index: Int

    init(jar: BooJar, style: String, width w: CGFloat, index: Int) {
        self.w = w
        self.style = style
        self.index = index
        cap = jar.cap
        let backTexture = BooArt.shared.image("jar_\(style)_\(jar.cap == 5 ? 5 : 4)_back")
        back = SKSpriteNode(texture: backTexture)
        front = SKSpriteNode(texture: BooArt.shared.image("jar_\(style)_\(jar.cap == 5 ? 5 : 4)_front"))
        lampFill = SKSpriteNode(texture: backTexture)
        back.zPosition = 10
        front.zPosition = 40
        extras.zPosition = 45
        light.zPosition = 5
        lamp.zPosition = 35

        for glow in [bottomGlow, mergeGlow, outerGlow, footGlow] {
            glow.blendMode = .add
            glow.colorBlendFactor = 1
            glow.alpha = 0
            light.addChild(glow)
        }
        for k in 0..<5 {
            let glow = SKSpriteNode(texture: BooArt.shared.image("fx_glow"))
            glow.blendMode = .add
            glow.colorBlendFactor = 1
            glow.alpha = 0
            light.addChild(glow)
            runGlows.append(glow)
            runPhase.append(CGFloat(k) * 1.7 + CGFloat(index))
            runBase.append(0)
        }

        lampFill.blendMode = .add
        lampFill.colorBlendFactor = 1
        lamp.addChild(lampFill)
        for glow in [lampGlow, lampCore] {
            glow.blendMode = .add
            glow.colorBlendFactor = 1
            lamp.addChild(glow)
        }
        for _ in 0..<5 {
            let glow = SKSpriteNode(texture: BooArt.shared.image("fx_glow"))
            glow.blendMode = .add
            glow.colorBlendFactor = 1
            lamp.addChild(glow)
            fireGlows.append(glow)
            let spark = SKSpriteNode(texture: BooArt.shared.image("fx_spark"))
            spark.blendMode = .add
            spark.colorBlendFactor = 0.6
            lamp.addChild(spark)
            fireflies.append(spark)
        }
        lamp.isHidden = true
        cork.zPosition = 1
        setTint(for: jar)
    }

    func add(to scene: SKNode) {
        for node in [light, back, lamp, front, extras] as [SKNode] { scene.addChild(node) }
    }

    func remove() {
        for node in [light, back, lamp, front, extras] as [SKNode] { node.removeFromParent() }
    }

    /// jarSprite() paints a crystal jar from the family color. Here the classic glass is tinted with it.
    private func setTint(for jar: BooJar) {
        if jar.type == .only, let family = GhostFamily(rawValue: jar.key) {
            tint = family.glow
        } else {
            tint = nil
        }
        for layer in [back, front] {
            layer.color = tint ?? .white
            layer.colorBlendFactor = tint == nil ? 0 : 0.7
        }
    }

    private func applyPosition() {
        let p = CGPoint(x: foot.x + offset.x + shakeX, y: foot.y + offset.y)
        for node in [light, back, lamp, front, extras] as [SKNode] { node.position = p }
    }

    func place(_ slot: BoardLayout.Slot, jar: BooJar, width w: CGFloat, animated: Bool) {
        self.w = w
        height = slot.height
        cap = jar.cap
        // The picture is 1.5 W wide and W x 0.30 higher than the jar. Its anchor is the bottom center of the glass.
        let size = CGSize(width: w * 1.5, height: slot.height + w * 0.3)
        let anchor = CGPoint(x: 0.5, y: w * 0.15 / size.height)
        for layer in [back, front, lampFill] {
            layer.size = size
            layer.anchorPoint = anchor
        }
        lampFill.position = .zero
        if animated && isPlaced {
            let from = foot
            let to = slot.foot
            light.run(.tween(0.32) { [weak self] q in
                guard let self = self else { return }
                let u = Ease.out(q)
                self.foot = CGPoint(x: Ease.lerp(from.x, to.x, u), y: Ease.lerp(from.y, to.y, u))
                self.applyPosition()
            }, withKey: "slide")
        } else {
            light.removeAction(forKey: "slide")
            foot = slot.foot
            applyPosition()
        }
        isPlaced = true
        rebuildExtras(for: jar)
        layoutLantern()
    }

    // MARK: Extras: lid, lock, plaque, cork

    func rebuildExtras(for jar: BooJar) {
        extras.removeAllChildren()
        flame?.removeFromParent()
        flame = nil
        setTint(for: jar)
        switch jar.type {
        case .normal:
            break
        case .lid:
            let lid = SKSpriteNode(texture: BooArt.shared.image("icon_lid"))
            let z = w * 1.18
            lid.size = CGSize(width: z, height: z)
            lid.position = CGPoint(x: 0, y: height + z * 0.1)
            extras.addChild(lid)
        case .lock:
            addLock(family: jar.key)
        case .only:
            addPlaque(family: jar.key, radius: w * 0.25, at: CGPoint(x: 0, y: w * 0.20))
        }
        // The cork comes with the lantern, not while the ghosts still melt (R03-24).
        if jar.done, lanternStart != nil {
            cork.removeFromParent()
            extras.addChild(cork)
            layoutCork(drop: 0)
        }
    }

    /// lock() in board.js: a dark veil over the glass, two crossed chains, the candle with its flame, the plaque.
    private func addLock(family: Int) {
        let veil = SKSpriteNode(texture: back.texture)
        veil.size = back.size
        veil.anchorPoint = back.anchorPoint
        veil.color = UIColor(rgb: 0x10062C)
        veil.colorBlendFactor = 1
        veil.alpha = 0.55
        veil.zPosition = -1
        extras.addChild(veil)
        let y = height * 0.46
        for k in [CGFloat(-1), CGFloat(1)] {
            let chain = SKSpriteNode(texture: BooArt.shared.chain)
            chain.size = CGSize(width: w * 1.6, height: w * 0.2)
            chain.position = CGPoint(x: 0, y: y)
            chain.zRotation = -k * 0.62
            extras.addChild(chain)
        }
        let z = w * 0.86
        let candle = SKSpriteNode(texture: BooArt.shared.image("icon_candle"))
        candle.size = CGSize(width: z, height: z)
        candle.position = CGPoint(x: 0, y: y + z * 0.3)
        candle.zPosition = 1
        extras.addChild(candle)
        let glow = SKSpriteNode(texture: BooArt.shared.image("fx_glow"))
        glow.blendMode = .add
        glow.color = UIColor(rgb: 0xFFB545)
        glow.colorBlendFactor = 1
        glow.alpha = isCalm ? 0 : 0.55
        glow.position = CGPoint(x: 0, y: y + z * 0.52)
        glow.zPosition = 1.5
        flameBase = w * 1.1
        glow.size = CGSize(width: flameBase, height: flameBase)
        extras.addChild(glow)
        flame = glow
        addPlaque(family: family, radius: w * 0.27, at: CGPoint(x: 0, y: y - w * 0.30))
    }

    private func addPlaque(family key: Int, radius r: CGFloat, at position: CGPoint) {
        guard let family = GhostFamily(rawValue: key) else { return }
        let disc = SKSpriteNode(texture: BooArt.shared.plaque)
        // The picture is 100 pt with a disc of radius 40.
        disc.size = CGSize(width: r * 2.5, height: r * 2.5)
        disc.position = position
        disc.zPosition = 2
        let name = "ghost_\(family.id)_stack_idle"
        let face = SKSpriteNode(texture: GhostTextures.shared.texture(name))
        let scale = r * 1.5 / JarGeometry.ghostPictureBody
        let pixels = GhostTextures.shared.pixelSize(name)
        face.anchorPoint = CGPoint(x: 0.5, y: 0.455)
        face.size = CGSize(width: pixels.width * scale, height: pixels.height * scale)
        face.position = CGPoint(x: 0, y: -r * 0.08)
        face.zPosition = 1
        disc.addChild(face)
        extras.addChild(disc)
    }

    private func layoutCork(drop: CGFloat) {
        let z = w * 0.92
        cork.size = CGSize(width: z, height: z)
        cork.position = CGPoint(x: 0, y: height - z * 0.16 + drop)
    }

    // MARK: Glows

    /// Run glows for the awake, resting ghosts of this jar, as (color, center y above the foot, ghosts in the run),
    /// and the soft light on the shelf under the bottom ghost.
    func setGlows(runs: [(color: UIColor, y: CGFloat, count: Int)], bottom: UIColor?) {
        for (k, glow) in runGlows.enumerated() {
            if k < runs.count {
                let run = runs[k]
                glow.color = run.color
                glow.position = CGPoint(x: 0, y: run.y)
                runBase[k] = w * (1.15 + CGFloat(run.count) * 0.33)
                glow.alpha = 0.62
            } else {
                glow.alpha = 0
            }
        }
        if let color = bottom {
            bottomGlow.color = color
            bottomGlow.size = CGSize(width: w * 2.2, height: w * 2.2)
            bottomGlow.position = CGPoint(x: 0, y: -4)
            bottomGlow.alpha = 0.5
        } else {
            bottomGlow.alpha = 0
        }
    }

    /// The glow that grows while a family melts: W x (1 + 1.3 q), alpha .3 + .7 q.
    func setMergeGlow(color: UIColor, q: CGFloat) {
        mergeGlow.color = color
        let r = w * (1 + q * 1.3)
        mergeGlow.size = CGSize(width: r * 2, height: r * 2)
        mergeGlow.position = CGPoint(x: 0, y: height * 0.42)
        mergeGlow.alpha = q >= 1 ? 0 : 0.3 + 0.7 * q
    }

    // MARK: Lantern

    /// The jar of a freed family stays on the shelf as a lantern with a cork. Light from `start` on (600 ms, cubic out),
    /// the cork falls in from 0.8 W above between 420 and 680 ms.
    func lightLantern(color: UIColor, at start: TimeInterval) {
        lanternColor = color
        lanternStart = start
        for node in [outerGlow, footGlow, lampFill, lampGlow, fireGlows[0], fireGlows[1], fireGlows[2], fireGlows[3], fireGlows[4]] {
            node.color = color
        }
        lampCore.color = color.mixed(with: .white, 0.45)
        for spark in fireflies { spark.color = color }
        runGlows.forEach { $0.alpha = 0 }
        bottomGlow.alpha = 0
        cork.removeFromParent()
        extras.addChild(cork)
        cork.alpha = 0
        layoutLantern()
    }

    /// A lantern that is already lit (restored board).
    func lightNow(color: UIColor) {
        lightLantern(color: color, at: CACurrentMediaTime() - 2)
    }

    func putOut() {
        lanternStart = nil
        lamp.isHidden = true
        outerGlow.alpha = 0
        footGlow.alpha = 0
        mergeGlow.alpha = 0
        cork.removeFromParent()
    }

    private func layoutLantern() {
        let cy = height * 0.40
        lampGlow.position = CGPoint(x: 0, y: cy)
        lampCore.position = CGPoint(x: 0, y: cy - height * 0.06)
        outerGlow.position = CGPoint(x: 0, y: height * 0.42)
        footGlow.position = CGPoint(x: 0, y: -3)
    }

    // MARK: Motion

    /// Shake 0.11 W, about four turns in 380 ms.
    func shake() {
        // Less motion: a small squeeze says no as well.
        if isCalm {
            pulse()
            return
        }
        let reach = w * 0.11
        back.run(.tween(0.38) { [weak self] q in
            guard let self = self else { return }
            self.shakeX = q >= 1 ? 0 : sin(q * 26) * (1 - q) * reach
            self.applyPosition()
        }, withKey: "shake")
    }

    /// A short squeeze, 420 ms: the jar the player should tap, a lock that opens.
    func pulse() {
        front.run(.tween(0.42) { [weak self] q in
            guard let self = self else { return }
            let e = q >= 1 ? 1 : 1 + sin(q * .pi) * 0.05
            for node in [self.back, self.front, self.extras, self.lamp] as [SKNode] {
                node.xScale = e
                node.yScale = 2 - e
            }
        }, withKey: "pulse")
    }

    /// Intro and new jars: everything of the jar fades and scales together.
    func setAppearance(alpha: CGFloat, scale: CGFloat) {
        for node in [back, front, extras, lamp] as [SKNode] {
            node.alpha = alpha
            node.setScale(scale)
        }
        light.alpha = alpha >= 0.6 ? 1 : 0
    }

    /// Called by the scene every frame: run glow pulse, candle flicker, lantern fireflies.
    func tick(now: TimeInterval) {
        let calm = isCalm
        for k in 0..<runGlows.count where runGlows[k].alpha > 0 {
            let p: CGFloat = calm ? 1 : 1 + CGFloat(sin(now / 0.7 + Double(runPhase[k]))) * 0.06
            let r = runBase[k] * p
            runGlows[k].size = CGSize(width: w * 3, height: r * 2)
        }
        if let flame = flame, !calm {
            let f = 1 + CGFloat(sin(now / 0.09)) * 0.06 + CGFloat(sin(now / 0.037)) * 0.03
            flame.size = CGSize(width: flameBase * f, height: flameBase * f)
        }
        guard let start = lanternStart else { return }
        let t = now - start
        if t < 0 {
            lamp.isHidden = true
            return
        }
        lamp.isHidden = false
        let q = Ease.out(Ease.clamp(CGFloat(t / 0.6), 0, 1))
        let light = Ease.clamp(CGFloat(t / 0.5), 0, 1)
        let flicker: CGFloat = calm ? 1 : 1 + CGFloat(sin(now / 0.16 + Double(index))) * 0.04
        outerGlow.size = CGSize(width: w * 4.2 * light * flicker, height: w * 4.2 * light * flicker)
        outerGlow.alpha = 0.62
        footGlow.size = CGSize(width: w * 2.4 * light, height: w * 2.4 * light)
        footGlow.alpha = 0.5
        lampFill.alpha = 0.55 * q
        lampGlow.size = CGSize(width: w * 2.1 * q, height: w * 2.1 * q)
        lampGlow.alpha = 0.95
        lampCore.size = CGSize(width: w * 1.24 * q, height: w * 1.24 * q)
        lampCore.alpha = 0.8
        let cy = height * 0.40
        let clock = calm ? 0 : now / 0.9
        for k in 0..<5 {
            let a = clock * (1 + Double(k) * 0.13) + Double(k) * 1.257
            let x = CGFloat(cos(a)) * w * 0.22
            let y = cy - CGFloat(sin(a * 1.3 + Double(k))) * height * 0.17
            fireGlows[k].position = CGPoint(x: x, y: y)
            fireGlows[k].size = CGSize(width: w * q, height: w * q)
            fireGlows[k].alpha = 0.55
            fireflies[k].position = CGPoint(x: x, y: y)
            fireflies[k].size = CGSize(width: w * 0.2, height: w * 0.2)
            fireflies[k].alpha = 0.9 * q
        }
        // The cork drops in between 420 and 680 ms.
        let c = Ease.clamp(CGFloat((t - 0.42) / 0.26), 0, 1)
        cork.alpha = c > 0 ? 1 : 0
        layoutCork(drop: (1 - Ease.cubicIn(c)) * w * 0.8)
    }
}
