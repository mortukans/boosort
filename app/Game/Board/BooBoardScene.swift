import QuartzCore
import SpriteKit
import UIKit

@MainActor
protocol BooBoardDelegate: AnyObject {
    func boardDidMove(_ move: BooMove, events: [BooEvent])
    func boardDidFree(color: Int, freed: Int, families: Int)
    func boardDidWin(moves: Int)
    func boardIsStuck()
    func boardRefused(_ reason: BooBoardScene.Refusal)
    func boardPlay(_ sound: SoundName, volume: Float)
    func boardHaptic(_ kind: BooBoardScene.Tap)
}

/// The play field. The rules state changes at touch time and the sprites catch up, so a flight never blocks the player.
/// Every open spot is marked PORT: with the function in the prototype that shows how it should look.
@MainActor
final class BooBoardScene: SKScene {
    enum Refusal: Equatable {
        case locked(family: Int), lid, crystal(family: Int), wrongFamily
    }

    enum Tap {
        case select, light, medium, warning
    }

    weak var output: BooBoardDelegate?
    /// iOS Reduce Motion or the game's own "Less motion" switch.
    var isCalm = false
    /// During level 1 only this jar answers. Nil means free play.
    var guidedJar: Int?

    private(set) var state: BooState
    private(set) var history: [BooState] = []
    private(set) var selected: Int?
    private(set) var isOver = false
    private let families: Int
    private let jarStyle: String

    private var layout: BoardLayout
    private var jars: [JarNode] = []
    private var ghosts: [[GhostNode]] = []
    private var shelves: [SKSpriteNode] = []
    private let shelfName: String
    private var combo = 0
    private var touchStart: Int?
    private var stuckCheck: DispatchWorkItem?
    /// The second tap of a double tap on Next must not reach the board.
    private var openedAt: TimeInterval = 0
    private let deafTime: TimeInterval = 0.38

    init(size: CGSize, level: BooLevel, restored: BooState?, jarStyle: String, room: String) {
        let start = restored ?? BooState(level: level)
        state = start
        families = level.families.count
        self.jarStyle = jarStyle
        shelfName = "shelf_\(room)"
        layout = BoardLayout(size: size, caps: start.jars.map { $0.cap })
        super.init(size: size)
        scaleMode = .resizeFill
        backgroundColor = .clear
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("BooBoardScene is only made in code")
    }

    override func didMove(to view: SKView) {
        view.allowsTransparency = true
        view.ignoresSiblingOrder = true
        view.isMultipleTouchEnabled = false
        openedAt = CACurrentMediaTime()
        if jars.isEmpty { build() }
    }

    override func didChangeSize(_ oldSize: CGSize) {
        super.didChangeSize(oldSize)
        guard !jars.isEmpty, size != oldSize else { return }
        relayout(animated: false)
    }

    // MARK: Building

    private func build() {
        layout = BoardLayout(size: size, caps: state.jars.map { $0.cap })
        guard !layout.slots.isEmpty else { return }
        for jar in state.jars {
            let node = JarNode(jar: jar, style: jarStyle, width: layout.w)
            node.add(to: self)
            jars.append(node)
            let row = jar.g.map { GhostNode(ghost: $0, width: layout.w) }
            row.forEach { addChild($0) }
            ghosts.append(row)
        }
        relayout(animated: false)
        playIntro()
    }

    private func relayout(animated: Bool) {
        layout = BoardLayout(size: size, caps: state.jars.map { $0.cap })
        guard layout.slots.count == jars.count else { return }
        shelves.forEach { $0.removeFromParent() }
        shelves = layout.shelves.map { shelf in
            let node = SKSpriteNode(imageNamed: shelfName)
            node.centerRect = CGRect(x: 0.05, y: 0, width: 0.9, height: 1)
            node.size = CGSize(width: shelf.width, height: layout.shelfHeight * 2.4)
            node.position = CGPoint(x: shelf.center.x, y: shelf.center.y - layout.shelfHeight * 0.3)
            node.zPosition = 0
            addChild(node)
            return node
        }
        for (j, node) in jars.enumerated() {
            node.place(layout.slots[j], jar: state.jars[j], width: layout.w)
            for (i, ghost) in ghosts[j].enumerated() {
                ghost.resize(to: layout.w)
                ghost.zPosition = depth(of: i)
                let target = layout.ghostPosition(jar: j, index: i)
                if animated {
                    ghost.run(.move(to: target, duration: 0.32).eased(.easeOut), withKey: "place")
                } else {
                    ghost.position = target
                }
            }
        }
    }

    /// The top slot is drawn first, so a hat covers the ghost above it.
    private func depth(of index: Int) -> CGFloat {
        return 30 - CGFloat(index)
    }

    private func playIntro() {
        guard !isCalm else { return }
        // PORT: jars drop in one after the other, 420 ms each, 45 ms apart, back out. See intro() in board.js.
        for (j, row) in ghosts.enumerated() {
            for (i, ghost) in row.enumerated() {
                ghost.setScale(0.01)
                let pop = SKAction.sequence([
                    .wait(forDuration: 0.045 * Double(j) + 0.04 * Double(i) + 0.1),
                    .scale(to: 1.12, duration: 0.18).eased(.easeOut),
                    .scale(to: 1, duration: 0.10).eased(.easeInEaseOut)
                ])
                ghost.run(pop)
            }
        }
    }

    // MARK: Touch

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard !isOver, CACurrentMediaTime() - openedAt > deafTime, let touch = touches.first else { return }
        touchStart = layout.jar(at: touch.location(in: self))
        tap(touchStart)
    }

    /// Dragging: press on one jar, lift on another.
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        defer { touchStart = nil }
        guard !isOver, let start = touchStart, selected == start, let touch = touches.first,
              let end = layout.jar(at: touch.location(in: self)), end != start,
              BooEngine.canPour(state, start, end) else { return }
        tap(end)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        touchStart = nil
    }

    /// Public so UI tests and VoiceOver actions can use it.
    func tap(_ jar: Int?) {
        guard !isOver else { return }
        guard let jar = jar else {
            putDown()
            return
        }
        if let guide = guidedJar, guide != jar { return }
        guard let from = selected else {
            startSelection(jar)
            return
        }
        if from == jar {
            if BooEngine.canSwap(state.jars[jar]) { perform(BooMove(jar, jar)) } else { putDown() }
        } else if BooEngine.canPour(state, from, jar) {
            perform(BooMove(from, jar))
        } else {
            refuseTarget(jar, from: from)
        }
    }

    private func startSelection(_ jar: Int) {
        let target = state.jars[jar]
        if target.done || (target.g.isEmpty && target.type != .lock) { return }
        if target.type == .lock {
            refuse(jar, .locked(family: target.key))
            return
        }
        selected = jar
        output?.boardPlay(SoundName("boo_soft"), volume: 0.25)
        output?.boardHaptic(.select)
        let run = BooEngine.topRun(target)
        for k in 0..<run {
            let ghost = ghosts[jar][ghosts[jar].count - 1 - k]
            if k > 0 { ghost.squash(0.12) }
        }
        if let top = ghosts[jar].last, !top.isFlying {
            top.zPosition = 60
            let up = SKAction.move(to: layout.mouth(jar), duration: 0.17).eased(.easeOut)
            let bob = SKAction.sequence([
                .moveBy(x: 0, y: layout.w * 0.05, duration: 0.8).eased(.easeInEaseOut),
                .moveBy(x: 0, y: -layout.w * 0.05, duration: 0.8).eased(.easeInEaseOut)
            ])
            top.run(.sequence([up, .repeatForever(bob)]), withKey: "place")
        }
    }

    private func putDown() {
        guard let jar = selected else { return }
        selected = nil
        guard let top = ghosts[jar].last, !top.isFlying else { return }
        let index = ghosts[jar].count - 1
        let down = SKAction.move(to: layout.ghostPosition(jar: jar, index: index), duration: 0.16).eased(.easeOut)
        top.run(.sequence([down, .run { [weak self, weak top] in
            guard let self = self else { return }
            top?.zPosition = self.depth(of: index)
            top?.squash(0.14)
        }]), withKey: "place")
        output?.boardPlay(.button, volume: 0.4)
    }

    private func refuseTarget(_ jar: Int, from: Int) {
        let target = state.jars[jar]
        let color = BooEngine.color(state.jars[from].g.last ?? 0)
        if target.type == .lid {
            refuse(jar, .lid)
        } else if target.type == .only, target.key != color, target.g.count < target.cap {
            refuse(jar, .crystal(family: target.key))
        } else if BooEngine.canLeave(target) {
            // The second jar has its own ghosts: the player changed their mind.
            putDown()
            startSelection(jar)
        } else if target.type == .lock {
            refuse(jar, .locked(family: target.key))
        } else {
            refuse(jar, .wrongFamily)
        }
    }

    private func refuse(_ jar: Int, _ reason: Refusal) {
        jars[jar].shake()
        ghosts[jar].forEach { $0.show("worried", for: 0.5) }
        output?.boardPlay(.popup, volume: 0.6)
        output?.boardHaptic(.warning)
        output?.boardRefused(reason)
    }

    // MARK: Moves

    private func perform(_ move: BooMove) {
        guard let result = BooEngine.apply(state, move) else { return }
        history.append(state)
        state = result.state
        selected = nil
        var landing: TimeInterval = 0
        for event in result.events {
            switch event {
            case .pour(let from, let to, let count):
                landing = pour(from: from, to: to, count: count)
            case .swap(let jar):
                swapTop(jar)
                landing = 0.38
            case .wake(let jar, let slots):
                let delay = jar == move.to && move.from != move.to ? landing : 0.15
                wake(jar, slots, after: delay)
            case .free(let jar, let color):
                setFree(jar, color: color, after: landing)
            case .unlock(let jar, _):
                unlock(jar, after: landing + 0.9)
            }
        }
        output?.boardDidMove(move, events: result.events)
        judge(after: landing)
    }

    /// Leave 120 ms, spiral flight 330 ms + 0.22 ms per point, dive 130 ms. The next ghost starts 60 ms later.
    private func pour(from: Int, to: Int, count: Int) -> TimeInterval {
        let joins = !ghosts[to].isEmpty
        combo = joins ? combo + 1 : 0
        output?.boardPlay(SoundName("ghost_swirl"), volume: 0.7)
        output?.boardHaptic(.light)
        let start = layout.mouth(from)
        let end = layout.mouth(to)
        let distance = hypot(end.x - start.x, end.y - start.y)
        let flight = isCalm ? 0.24 : 0.33 + Double(distance) * 0.00022
        let direction: CGFloat = end.x >= start.x ? 1 : -1
        var last: TimeInterval = 0

        for k in 0..<count {
            guard let ghost = ghosts[from].popLast() else { break }
            ghosts[to].append(ghost)
            let index = ghosts[to].count - 1
            let target = layout.ghostPosition(jar: to, index: index)
            let isHovering = ghost.position.y > layout.slots[from].foot.y + layout.slots[from].height + layout.w * 0.1
            let rise = isHovering ? 0.001 : 0.12
            let dive = 0.13 + Double(3 - min(3, index)) * 0.018
            let wait = Double(k) * 0.06
            ghost.isFlying = true
            ghost.zPosition = 60 + CGFloat(count - k)
            let steps: [SKAction] = [
                .wait(forDuration: wait),
                .run { [weak ghost] in ghost?.stretch(x: 0.8, y: 1.2) },
                .move(to: start, duration: rise).eased(.easeOut),
                .run { [weak ghost] in
                    ghost?.stretch(x: 1, y: 1)
                    ghost?.setPose(.free)
                    ghost?.show("happy", for: flight + 0.4)
                },
                flightAction(from: start, to: end, duration: flight, direction: direction, phase: CGFloat(k) * 1.25),
                .run { [weak self, weak ghost] in
                    guard let self = self else { return }
                    ghost?.setPose(.stack)
                    ghost?.zRotation = 0
                    ghost?.stretch(x: 0.8, y: 1.2)
                    // Behind the front glass from here on.
                    ghost?.zPosition = self.depth(of: index)
                },
                .move(to: target, duration: dive).eased(.easeIn),
                .run { [weak self, weak ghost] in self?.landed(ghost, jar: to, index: index) }
            ]
            ghost.run(.sequence(steps), withKey: "place")
            last = max(last, wait + rise + flight + dive)
        }
        return last
    }

    /// Curved path plus a spiral of 1.35 turns with radius 0.52 W x sin(pi t). Numbers from GAME-DESIGN.md, section 10.
    private func flightAction(
        from a: CGPoint, to b: CGPoint, duration: TimeInterval, direction: CGFloat, phase: CGFloat
    ) -> SKAction {
        let distance = hypot(b.x - a.x, b.y - a.y)
        let arc = min(130, 34 + distance * 0.28)
        let control = CGPoint(x: (a.x + b.x) / 2, y: min(size.height - 30, max(a.y, b.y) + arc))
        let radius = isCalm ? 0 : layout.w * 0.52
        return SKAction.customAction(withDuration: duration) { node, elapsed in
            let q = CGFloat(elapsed) / CGFloat(duration)
            let u = 0.5 - 0.5 * cos(.pi * q)
            let v = 1 - u
            let x = v * v * a.x + 2 * v * u * control.x + u * u * b.x
            let y = v * v * a.y + 2 * v * u * control.y + u * u * b.y
            let r = radius * sin(.pi * q)
            let angle = direction * q * 2 * .pi * 1.35 + phase
            let point = CGPoint(x: x + cos(angle) * r, y: y - sin(angle) * r * 0.8)
            let lean = max(-0.9, min(0.9, (node.position.x - point.x) * 0.06))
            node.zRotation += (lean - node.zRotation) * 0.25
            node.position = point
        }
        // PORT: the light ribbon (420 ms) and the star dust (every 55 ms) of ribbon() and step() in board.js.
    }

    private func landed(_ ghost: GhostNode?, jar: Int, index: Int) {
        guard let ghost = ghost else { return }
        ghost.isFlying = false
        ghost.squash(0.24)
        output?.boardPlay(.button, volume: 0.3)
        for k in 1...2 where ghosts[jar].indices.contains(index - k) {
            let below = ghosts[jar][index - k]
            if !below.isFlying { below.squash(0.13 / CGFloat(k)) }
        }
        sparkle(at: ghost.position, color: ghost.family.glow, count: 4)
    }

    private func swapTop(_ jar: Int) {
        let n = ghosts[jar].count
        guard n > 1 else { return }
        ghosts[jar].swapAt(n - 1, n - 2)
        ghosts[jar][n - 2].setShy(false)
        output?.boardPlay(SoundName("giggle"), volume: 0.65)
        output?.boardHaptic(.light)
        for i in [n - 1, n - 2] {
            let ghost = ghosts[jar][i]
            let target = layout.ghostPosition(jar: jar, index: i)
            let side = (i == n - 1 ? 1 : -1) * layout.w * 0.30
            let middle = CGPoint(x: target.x + side, y: (ghost.position.y + target.y) / 2)
            ghost.zPosition = depth(of: i)
            ghost.run(.sequence([
                .move(to: middle, duration: 0.18).eased(.easeIn),
                .move(to: target, duration: 0.18).eased(.easeOut),
                .run { [weak ghost] in ghost?.squash(0.14) }
            ]), withKey: "place")
        }
    }

    private func wake(_ jar: Int, _ slots: [Int], after delay: TimeInterval) {
        for (i, slot) in slots.enumerated() where ghosts[jar].indices.contains(slot) {
            let ghost = ghosts[jar][slot]
            run(.sequence([.wait(forDuration: delay + Double(i) * 0.11), .run { [weak self, weak ghost] in
                guard let self = self, let ghost = ghost else { return }
                ghost.wakeUp()
                self.sparkle(at: ghost.position, color: ghost.family.glow, count: 7)
                self.output?.boardPlay(SoundName("boo_soft"), volume: 0.65)
            }]))
        }
    }

    /// Melt 460 ms, then cork, big ghost 1150 ms to the counter row, and the jar becomes a lantern.
    private func setFree(_ jar: Int, color: Int, after delay: TimeInterval) {
        guard let family = GhostFamily(rawValue: color) else { return }
        let group = ghosts[jar]
        ghosts[jar] = []
        let slot = layout.slots[jar]
        let middle = CGPoint(x: slot.foot.x, y: slot.foot.y + slot.height * 0.42)
        for ghost in group {
            // A ghost of the group can still be in the air: wait for the landing.
            ghost.run(.sequence([
                .wait(forDuration: delay + 0.06),
                .run { [weak ghost] in ghost?.show("happy", for: 1) },
                .group([.move(to: middle, duration: 0.46).eased(.easeInEaseOut), .rotate(byAngle: 0.5, duration: 0.46)]),
                .removeFromParent()
            ]), withKey: "melt")
        }
        jars[jar].lightLantern(color: family.glow, after: delay + 0.52)

        let freed = state.freed.count
        let total = families
        run(.sequence([.wait(forDuration: delay + 0.06), .run { [weak self] in
            self?.output?.boardPlay(SoundName("giggle"), volume: 0.65)
        }, .wait(forDuration: 0.46), .run { [weak self] in
            self?.releaseBigGhost(family, jar: jar, freed: freed, total: total)
        }]), withKey: "free-\(color)")
    }

    private func releaseBigGhost(_ family: GhostFamily, jar: Int, freed: Int, total: Int) {
        let slot = layout.slots[jar]
        let w = layout.w
        output?.boardPlay(SoundName("cork_pop"), volume: 0.7)
        output?.boardPlay(SoundName("whoosh_free"), volume: 0.75)
        output?.boardHaptic(.medium)
        // Family word 1 to 5: round(freed / families x 5).
        let word = min(5, max(1, Int((Double(freed) / Double(max(1, total)) * 5 + 0.5).rounded(.down))))
        output?.boardPlay(.combo(word), volume: 0.7)
        // PORT: the word itself, shock ring (480 ms) and flying cork (900 ms), see flight() in board.js.
        let rim = CGPoint(x: slot.foot.x, y: slot.foot.y + slot.height)
        sparkle(at: rim, color: family.glow, count: 22)

        let big = GhostNode(ghost: family.rawValue, width: w * 1.75)
        big.isFlying = true
        big.setPose(.free)
        big.show("happy", for: 3)
        big.zPosition = 70
        big.name = "big-\(family.rawValue)"
        big.position = CGPoint(x: slot.foot.x, y: slot.foot.y + slot.height * 0.5)
        // Breathing also writes yScale and would fight with the scale actions below.
        big.removeAction(forKey: "breath")
        big.setScale(0.35)
        addChild(big)
        let hover = CGPoint(
            x: min(size.width - w * 1.1, max(w * 1.1, slot.foot.x)),
            y: min(size.height - 76, layout.mouth(jar).y + w * 0.35))
        // PORT: fly to this family's place in the counter row. The top center is a stand-in.
        let goal = CGPoint(x: size.width / 2, y: size.height - 19)
        big.run(.sequence([
            .group([.move(to: hover, duration: 0.345).eased(.easeOut), .scale(to: 1, duration: 0.345).eased(.easeOut)]),
            .rotate(toAngle: 0.22, duration: 0.09), .rotate(toAngle: -0.22, duration: 0.17), .rotate(toAngle: 0, duration: 0.085),
            .group([.move(to: goal, duration: 0.46).eased(.easeInEaseOut), .scale(to: 0.24, duration: 0.46).eased(.easeIn)]),
            .run { [weak self] in
                guard let self = self else { return }
                self.sparkle(at: goal, color: family.glow, count: 10)
                self.output?.boardPlay(.coin, volume: 0.7)
                self.output?.boardDidFree(color: family.rawValue, freed: freed, families: total)
            },
            .removeFromParent()
        ]))
    }

    private func unlock(_ jar: Int, after delay: TimeInterval) {
        run(.sequence([.wait(forDuration: delay), .run { [weak self] in
            guard let self = self, self.state.jars.indices.contains(jar) else { return }
            self.jars[jar].rebuildExtras(for: self.state.jars[jar])
            let slot = self.layout.slots[jar]
            self.sparkle(at: CGPoint(x: slot.foot.x, y: slot.foot.y + slot.height / 2), color: UIColor(rgb: 0xFFC860), count: 18)
            self.output?.boardPlay(SoundName("candle_light"), volume: 0.7)
        }]))
    }

    private func sparkle(at point: CGPoint, color: UIColor, count: Int) {
        // PORT: use one pooled SKEmitterNode per kind once the effects agent has delivered the .sks files.
        let amount = isCalm ? max(1, count / 3) : count
        for _ in 0..<amount {
            let star = SKSpriteNode(imageNamed: "fx_spark")
            star.color = color
            star.colorBlendFactor = 0.6
            star.blendMode = .add
            star.size = CGSize(width: layout.w * 0.24, height: layout.w * 0.24)
            star.position = point
            star.zPosition = 75
            addChild(star)
            let angle = CGFloat.random(in: 0...(2 * .pi))
            let reach = layout.w * CGFloat.random(in: 0.4...1.3)
            let life = TimeInterval.random(in: 0.45...0.95)
            let drift = CGVector(dx: cos(angle) * reach, dy: sin(angle) * reach)
            star.run(.sequence([
                .group([.move(by: drift, duration: life).eased(.easeOut), .fadeOut(withDuration: life), .scale(to: 0.3, duration: life)]),
                .removeFromParent()
            ]))
        }
    }

    // MARK: Win and stuck

    private func judge(after landing: TimeInterval) {
        stuckCheck?.cancel()
        if BooEngine.isWin(state) {
            isOver = true
            let moves = state.moves
            // The last ghost needs 1.75 s to fly home. Then the ad slot, then the win screen.
            run(.sequence([.wait(forDuration: landing + 1.75), .run { [weak self] in self?.output?.boardDidWin(moves: moves) }]))
            return
        }
        guard BooEngine.isStuck(state) else { return }
        let at = state.moves
        let check = DispatchWorkItem { [weak self] in
            guard let self = self, self.state.moves == at, !self.isOver else { return }
            self.output?.boardIsStuck()
        }
        stuckCheck = check
        DispatchQueue.main.asyncAfter(deadline: .now() + landing + 0.9, execute: check)
    }

    // MARK: Boosters

    /// Takes one move back. Free of charge here; the shell counts the 3 free undos.
    @discardableResult
    func undo() -> Bool {
        guard !isOver, var previous = history.popLast() else { return false }
        stuckCheck?.cancel()
        selected = nil
        combo = 0
        // A family that comes back must not be counted as freed.
        for color in state.freed where !previous.freed.contains(color) {
            removeAction(forKey: "free-\(color)")
            childNode(withName: "big-\(color)")?.removeFromParent()
        }
        // A ghost that was seen stays awake.
        let awake = Set(ghosts.joined().filter { !$0.isAsleep }.map { ObjectIdentifier($0) })
        var pool: [Int: [GhostNode]] = [:]
        for ghost in ghosts.joined() { pool[ghost.family.rawValue, default: []].append(ghost) }
        var rebuilt: [[GhostNode]] = []
        for j in previous.jars.indices {
            var row: [GhostNode] = []
            for i in previous.jars[j].g.indices {
                let value = previous.jars[j].g[i]
                let color = value & 15
                let ghost = takeGhost(color, near: layout.ghostPosition(jar: j, index: i), from: &pool)
                    ?? makeGhost(color, jar: j, index: i)
                if value & BooEngine.asleep != 0, awake.contains(ObjectIdentifier(ghost)) || !ghost.isAsleep {
                    previous.jars[j].g[i] = value & ~BooEngine.asleep
                }
                ghost.setShy(value & BooEngine.shy != 0)
                ghost.isFlying = false
                ghost.removeAction(forKey: "melt")
                ghost.setPose(.stack)
                ghost.zRotation = 0
                ghost.zPosition = depth(of: i)
                ghost.run(.move(to: layout.ghostPosition(jar: j, index: i), duration: 0.26).eased(.easeInEaseOut), withKey: "place")
                row.append(ghost)
            }
            rebuilt.append(row)
        }
        state = previous
        ghosts = rebuilt
        for (j, jar) in state.jars.enumerated() {
            jars[j].rebuildExtras(for: jar)
            if !jar.done { jars[j].putOut() }
        }
        output?.boardPlay(SoundName("ghost_swirl"), volume: 0.6)
        return true
    }

    private func takeGhost(_ color: Int, near point: CGPoint, from pool: inout [Int: [GhostNode]]) -> GhostNode? {
        guard var candidates = pool[color], !candidates.isEmpty else { return nil }
        var best = 0
        var bestDistance = CGFloat.greatestFiniteMagnitude
        for (i, ghost) in candidates.enumerated() {
            let d = hypot(ghost.position.x - point.x, ghost.position.y - point.y)
            if d < bestDistance {
                bestDistance = d
                best = i
            }
        }
        let ghost = candidates.remove(at: best)
        pool[color] = candidates
        return ghost
    }

    /// For a family that was free already and comes back.
    private func makeGhost(_ color: Int, jar: Int, index: Int) -> GhostNode {
        let ghost = GhostNode(ghost: color, width: layout.w)
        ghost.position = layout.ghostPosition(jar: jar, index: index)
        addChild(ghost)
        return ghost
    }

    /// Booster and revive: one more empty jar. It is added to the history too, so undo keeps it.
    func addJar() {
        let extra = BooJar()
        state.jars.append(extra)
        for i in history.indices { history[i].jars.append(extra) }
        let node = JarNode(jar: extra, style: jarStyle, width: layout.w)
        node.add(to: self)
        jars.append(node)
        ghosts.append([])
        stuckCheck?.cancel()
        relayout(animated: true)
        output?.boardPlay(.unlock, volume: 0.75)
        output?.boardHaptic(.medium)
    }

    /// Outline of both jars, a dotted arc and the hand.
    func showHint(_ move: BooMove) {
        putDown()
        // PORT: drawHint() in board.js. Until then both jars shake their lids a little.
        jars[move.from].shake()
        if move.to != move.from { jars[move.to].shake() }
        output?.boardPlay(.hint, volume: 0.7)
    }

    // MARK: VoiceOver

    /// "Jar 3 of 9. From the top: Dot, Dot, asleep, Ember. Can pour."
    func spokenText(jar j: Int, names: (Int) -> String) -> String {
        let jar = state.jars[j]
        var parts = ["Jar \(j + 1) of \(state.jars.count)."]
        if jar.done {
            parts.append("Free.")
        } else if jar.g.isEmpty {
            parts.append("Empty.")
        } else {
            let list = jar.g.reversed().map { $0 & BooEngine.asleep != 0 ? "asleep" : names($0 & 15) }
            parts.append("From the top: \(list.joined(separator: ", ")).")
        }
        switch jar.type {
        case .normal: break
        case .lid: parts.append("Pumpkin lid, out only.")
        case .lock: parts.append("Locked until \(names(jar.key)) is free.")
        case .only: parts.append("Only for \(names(jar.key)).")
        }
        if let from = selected, from != j, BooEngine.canPour(state, from, j) { parts.append("Can pour.") }
        return parts.joined(separator: " ")
    }
}
