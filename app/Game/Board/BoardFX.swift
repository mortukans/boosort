import SpriteKit
import UIKit

/// Pooled effects of board.js: burst() particles and star dust (parts()), light ribbons (ribbon() / drawRibs()),
/// shock rings, flying corks and the family words (pop()). Every node is made when the board is built; play only
/// moves, tints and hides them, so nothing is allocated per frame.
final class BoardFX {
    private struct Particle {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var vx: CGFloat = 0
        var vy: CGFloat = 0
        var gravity: CGFloat = 0
        var age: CGFloat = 0
        var life: CGFloat = 1
        var size: CGFloat = 0
        var star = false
        var alive = false
    }

    private struct TrailPiece {
        var born: TimeInterval = 0
        var width: CGFloat = 0
        var length: CGFloat = 0
        var alive = false
    }

    let layer = SKNode()
    var isCalm = false
    var w: CGFloat = 60

    private var particles: [Particle]
    private var particleNodes: [SKSpriteNode] = []
    private var nextParticle = 0

    private var glows: [TrailPiece]
    private var glowNodes: [SKSpriteNode] = []
    private var cores: [TrailPiece]
    private var coreNodes: [SKSpriteNode] = []
    private var nextGlow = 0
    private var nextCore = 0

    private var rings: [SKShapeNode] = []
    private var nextRing = 0
    private var corks: [SKSpriteNode] = []
    private var nextCork = 0
    private var words: [(back: SKLabelNode, front: SKLabelNode, holder: SKNode)] = []
    private var nextWord = 0

    private let sparkTexture = BooArt.shared.image("fx_spark")
    private let glowTexture = BooArt.shared.image("fx_glow")

    init(particleCount: Int = 220, trailCount: Int = 260) {
        particles = Array(repeating: Particle(), count: particleCount)
        glows = Array(repeating: TrailPiece(), count: trailCount)
        cores = Array(repeating: TrailPiece(), count: trailCount)
        for _ in 0..<particleCount {
            let node = SKSpriteNode(texture: sparkTexture)
            node.blendMode = .add
            node.colorBlendFactor = 0.6
            node.isHidden = true
            node.zPosition = 75
            layer.addChild(node)
            particleNodes.append(node)
        }
        for _ in 0..<trailCount {
            let glow = SKSpriteNode(texture: glowTexture)
            glow.blendMode = .add
            glow.colorBlendFactor = 1
            glow.isHidden = true
            glow.zPosition = 55
            layer.addChild(glow)
            glowNodes.append(glow)
            let core = SKSpriteNode(texture: BooArt.shared.ribbonCore)
            core.blendMode = .add
            core.colorBlendFactor = 1
            core.isHidden = true
            core.zPosition = 56
            layer.addChild(core)
            coreNodes.append(core)
        }
        for _ in 0..<3 {
            // Radius 100, scaled: a small path would be cut into too few segments when it grows.
            let ring = SKShapeNode(circleOfRadius: 100)
            ring.fillColor = .clear
            ring.isHidden = true
            ring.zPosition = 72
            ring.isAntialiased = true
            layer.addChild(ring)
            rings.append(ring)
            let cork = SKSpriteNode(texture: BooArt.shared.image("icon_cork"))
            cork.isHidden = true
            cork.zPosition = 72
            layer.addChild(cork)
            corks.append(cork)
        }
        let font = FontRegistry.display
        for _ in 0..<4 {
            let holder = SKNode()
            holder.zPosition = 90
            holder.isHidden = true
            let back = SKLabelNode(fontNamed: font)
            back.fontColor = UIColor(rgb: 0x1D0C48)
            back.verticalAlignmentMode = .center
            back.horizontalAlignmentMode = .center
            back.position = CGPoint(x: 0, y: -2)
            let front = SKLabelNode(fontNamed: font)
            front.verticalAlignmentMode = .center
            front.horizontalAlignmentMode = .center
            front.zPosition = 1
            holder.addChild(back)
            holder.addChild(front)
            layer.addChild(holder)
            words.append((back: back, front: front, holder: holder))
        }
    }

    /// Drop everything that is on its way (undo of a free, new layout).
    func clearTrails() {
        for k in 0..<glows.count {
            glows[k].alive = false
            glowNodes[k].isHidden = true
            cores[k].alive = false
            coreNodes[k].isHidden = true
        }
    }

    // MARK: Particles

    /// burst() in board.js. Speeds there are px per ms, y down; here pt per second, y up.
    func burst(at point: CGPoint, color: UIColor, count n: Int, speed sp: CGFloat = 1, star: Bool = false) {
        let amount = isCalm ? Int((Double(n) / 3).rounded(.up)) : n
        for _ in 0..<amount {
            let a = CGFloat.random(in: 0...(2 * .pi))
            let v = (0.05 + CGFloat.random(in: 0...0.17)) * sp * 1000
            let size = (star ? 0.20 : 0.17) * w * (0.5 + CGFloat.random(in: 0...1))
            emit(x: point.x, y: point.y, vx: cos(a) * v, vy: -sin(a) * v + 0.05 * sp * 1000,
                 gravity: -220, life: 0.45 + CGFloat.random(in: 0...0.5), size: size, color: color, star: star)
        }
    }

    /// The star dust a flying ghost leaves every 55 ms.
    func dust(at point: CGPoint, color: UIColor) {
        let x = point.x + CGFloat.random(in: -0.5...0.5) * w * 0.4
        let y = point.y - (CGFloat.random(in: 0...1) - 0.3) * w * 0.5
        emit(x: x, y: y, vx: CGFloat.random(in: -0.5...0.5) * 25, vy: -12, gravity: -60,
             life: 0.48 + CGFloat.random(in: 0...0.3), size: w * (0.09 + CGFloat.random(in: 0...0.09)), color: color, star: true)
    }

    private func emit(x: CGFloat, y: CGFloat, vx: CGFloat, vy: CGFloat, gravity: CGFloat,
                      life: CGFloat, size: CGFloat, color: UIColor, star: Bool) {
        let k = nextParticle
        nextParticle = (nextParticle + 1) % particles.count
        particles[k] = Particle(x: x, y: y, vx: vx, vy: vy, gravity: gravity, age: 0, life: life, size: size, star: star, alive: true)
        let node = particleNodes[k]
        node.texture = star ? sparkTexture : glowTexture
        node.colorBlendFactor = star ? 0.6 : 1
        node.color = color
        node.position = CGPoint(x: x, y: y)
        node.isHidden = false
    }

    // MARK: Ribbons

    /// One frame of a light ribbon: a soft wide glow at the point and a bright thin core from the last point.
    func ribbon(from a: CGPoint, to b: CGPoint, color: UIColor, scale k: CGFloat, now: TimeInterval) {
        let g = nextGlow
        nextGlow = (nextGlow + 1) % glows.count
        glows[g] = TrailPiece(born: now, width: w * k, length: 0, alive: true)
        let glow = glowNodes[g]
        glow.color = color
        glow.position = b
        glow.isHidden = false

        let dx = b.x - a.x
        let dy = b.y - a.y
        let length = hypot(dx, dy)
        guard length > 0.5 else { return }
        let c = nextCore
        nextCore = (nextCore + 1) % cores.count
        cores[c] = TrailPiece(born: now, width: w * 0.17 * k, length: length + w * 0.05 * k, alive: true)
        let core = coreNodes[c]
        core.color = color.mixed(with: .white, 0.42)
        core.position = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        core.zRotation = atan2(dy, dx)
        core.isHidden = false
    }

    // MARK: Frame

    func update(now: TimeInterval, dt: CGFloat) {
        for k in 0..<particles.count where particles[k].alive {
            particles[k].age += dt
            let q = 1 - particles[k].age / particles[k].life
            let node = particleNodes[k]
            if q <= 0 {
                particles[k].alive = false
                node.isHidden = true
                continue
            }
            particles[k].x += particles[k].vx * dt
            particles[k].y += particles[k].vy * dt
            particles[k].vy += particles[k].gravity * dt
            node.position = CGPoint(x: particles[k].x, y: particles[k].y)
            node.alpha = min(1, q * 1.6)
            let z = particles[k].size * (0.4 + q * 0.6) * (particles[k].star ? 1.5 : 1.2)
            node.size = CGSize(width: z, height: z)
        }
        let life: CGFloat = isCalm ? 0.18 : 0.42
        for k in 0..<glows.count where glows[k].alive {
            let q = 1 - CGFloat(now - glows[k].born) / life
            let node = glowNodes[k]
            if q <= 0 {
                glows[k].alive = false
                node.isHidden = true
                continue
            }
            let z = glows[k].width * (0.16 + 0.50 * q) * 2
            node.size = CGSize(width: z, height: z)
            node.alpha = 0.34 * q
        }
        for k in 0..<cores.count where cores[k].alive {
            let q = 1 - CGFloat(now - cores[k].born) / life
            let node = coreNodes[k]
            if q <= 0 {
                cores[k].alive = false
                node.isHidden = true
                continue
            }
            node.size = CGSize(width: cores[k].length, height: max(0.5, cores[k].width * q))
            node.alpha = 0.62 * q * q
        }
    }

    // MARK: Ring, cork, word

    /// Shock ring at the rim: radius W x (0.4 + 1.9 out(q)), line 0.16 W x (1 - q), 480 ms.
    func ring(at point: CGPoint, color: UIColor) {
        let ring = rings[nextRing]
        nextRing = (nextRing + 1) % rings.count
        ring.removeAllActions()
        ring.position = point
        ring.strokeColor = color
        ring.isHidden = false
        let w = self.w
        ring.run(.sequence([
            .tween(0.48) { [weak ring] q in
                guard let ring = ring else { return }
                let s = w * (0.4 + Ease.out(q) * 1.9) / 100
                ring.setScale(s)
                ring.lineWidth = max(0.01, w * 0.16 * (1 - q) / s)
                ring.alpha = 1 - q
            },
            .hide()
        ]))
    }

    /// The cork flies off: x + vx t, a throw up and down (y - .62 t + .00125 t² in ms, y down), spinning, 900 ms.
    func flyCork(from point: CGPoint, towardCenter: Bool, sceneWidth: CGFloat) {
        let cork = corks[nextCork]
        nextCork = (nextCork + 1) % corks.count
        cork.removeAllActions()
        let z = w * 0.74
        cork.size = CGSize(width: z, height: z)
        cork.position = point
        cork.isHidden = false
        let vx: CGFloat = (point.x > sceneWidth / 2 ? -1 : 1) * 0.12
        cork.run(.sequence([
            .tween(0.9) { [weak cork] q in
                guard let cork = cork else { return }
                let t = q * 900
                cork.position = CGPoint(x: point.x + vx * t, y: point.y + 0.62 * t - 0.00125 * t * t)
                cork.zRotation = -t * 0.012 * (vx > 0 ? 1 : -1)
                cork.alpha = Ease.clamp((900 - t) / 200, 0, 1)
            },
            .hide()
        ]))
    }

    /// pop() and the text part of parts(): springs in (back, 240 ms), rises 22 pt, fades in the last quarter.
    func word(_ text: String, at point: CGPoint, size: CGFloat, color: UIColor, delay: TimeInterval,
              duration: TimeInterval, sceneWidth: CGFloat) {
        let slot = words[nextWord]
        nextWord = (nextWord + 1) % words.count
        let holder = slot.holder
        holder.removeAllActions()
        for label in [slot.back, slot.front] {
            label.text = text
            label.fontSize = size
        }
        let stroke = NSAttributedString(string: text, attributes: [
            .font: UIFont(name: FontRegistry.display, size: size) ?? UIFont.boldSystemFont(ofSize: size),
            .strokeColor: UIColor(rgb: 0x1D0C48),
            .strokeWidth: 26,
            .foregroundColor: UIColor(rgb: 0x1D0C48)
        ])
        slot.back.attributedText = stroke
        slot.front.attributedText = nil
        slot.front.text = text
        slot.front.fontName = FontRegistry.display
        slot.front.fontSize = size
        slot.front.fontColor = color.mixed(with: .white, 0.5)
        let half = size * CGFloat(text.count) * 0.32 + 8
        let x = Ease.clamp(point.x, half, max(half, sceneWidth - half))
        holder.position = CGPoint(x: x, y: point.y)
        holder.isHidden = true
        holder.setScale(0.01)
        holder.name = size >= 30 ? "family word" : nil
        let wobble = size > 30 && !isCalm
        holder.run(.sequence([
            .wait(forDuration: delay),
            .run { [weak self, weak holder] in
                // Two families right after each other: the first word makes room (R03-41).
                guard size >= 30, let self = self else { return }
                for other in self.words where other.holder !== holder && other.holder.name != nil && !other.holder.isHidden {
                    other.holder.removeAllActions()
                    other.holder.run(.sequence([.fadeOut(withDuration: 0.12), .hide()]))
                }
            },
            .unhide(),
            .tween(duration) { [weak holder] q in
                guard let holder = holder else { return }
                let t = q * CGFloat(duration)
                holder.setScale(Ease.back(Ease.clamp(t / 0.24, 0, 1)))
                holder.position = CGPoint(x: x, y: point.y + q * 22)
                holder.zRotation = wobble ? -sin(q * 9) * 0.03 : 0
                holder.alpha = Ease.clamp((1 - q) * 4, 0, 1)
            },
            .hide()
        ]))
    }
}
