import QuartzCore
import SpriteKit
import UIKit

@MainActor
protocol BooBoardDelegate: AnyObject {
    /// A jar was picked up (the coach of level 1 counts this as a step).
    func boardDidSelect(_ jar: Int)
    /// A move was accepted. `landing`: seconds until the last ghost of it has landed.
    func boardDidMove(_ move: BooMove, events: [BooEvent], landing: TimeInterval)
    /// The big ghost of a family reached the counter row.
    func boardDidFree(color: Int, freed: Int, families: Int)
    /// The winning move was made. `landing`: seconds until its last ghost has landed.
    func boardDidWin(moves: Int, landing: TimeInterval)
    func boardIsStuck()
    func boardRefused(_ reason: BooBoardScene.Refusal)
    func boardFeel(_ event: BooFeel)
}

/// The play field: board.js Board in SpriteKit.
/// The rules state changes at touch time and the sprites catch up, so a flight never blocks the player: a ghost
/// that is still in the air belongs to its new jar already and can be sent on.
@MainActor
final class BooBoardScene: SKScene {
    enum Refusal: Equatable {
        case locked(family: Int), lid, crystal(family: Int), wrongFamily
    }

    weak var output: BooBoardDelegate?
    /// iOS Reduce Motion or the game's own "Less motion" switch: no spiral, flights 240 ms, a third of the particles.
    var isCalm = false {
        didSet {
            fx.isCalm = isCalm
            jars.forEach { $0.isCalm = isCalm }
            ghosts.joined().forEach { $0.isCalm = isCalm }
        }
    }
    /// "Shape helper": a white shape on every ghost.
    var showsHelper = false {
        didSet { ghosts.joined().forEach { $0.helper = showsHelper } }
    }
    /// Level 1: only this jar answers. Nil means free play.
    var guidedJar: Int?
    /// Level 1: the pointing hand over this jar.
    var handJar: Int? {
        didSet { coachHand.isHidden = handJar == nil }
    }
    /// The twist card's live mini board: no touches, no counter row, no intro, no sounds.
    let isDemo: Bool

    private(set) var state: BooState
    private(set) var history: [BooState]
    private(set) var selected: Int?
    private(set) var isOver = false
    /// See BoardLayout: the height of the tutorial bubble below the board.
    private let spareHeight: CGFloat
    /// The families of this board in the order they join the game (the counter row).
    let families: [Int]
    /// Which family lights each finished jar, so a restored board shows the same lanterns.
    private(set) var lanternColors: [Int: Int] = [:]

    private let jarStyle: String
    private let shelfName: String
    private var layout: BoardLayout
    private var jars: [JarNode] = []
    private var ghosts: [[GhostNode]] = []
    private var melting: [Int: [GhostNode]] = [:]
    private var flyers: [GhostNode] = []
    private var shelves: [SKSpriteNode] = []
    private let fx = BoardFX()
    private var combo = 0
    private var touchStart: Int?
    /// The second tap of a double tap on Next must not reach the board.
    private var openedAt: TimeInterval = 0
    private let deafTime: TimeInterval = 0.38
    private var selectedAt: TimeInterval = 0
    private var lastTick: TimeInterval = 0
    private var snoreAt: TimeInterval = 0
    private var introStart: TimeInterval?
    private var bornAt: [Int: TimeInterval] = [:]

    // Counter row (track() in board.js).
    private let counterLayer = SKNode()
    private var counterHolders: [Int: SKNode] = [:]
    private var counterLit: [Int: SKSpriteNode] = [:]
    private var counterGlow: [Int: SKSpriteNode] = [:]
    private var counterFace: [Int: SKSpriteNode] = [:]
    private var litColors: Set<Int> = []

    // Hint (drawHint() in board.js) and the coach hand.
    private var hintMove: BooMove?
    private var hintStart: TimeInterval = 0
    private var hintOutlines: [SKShapeNode] = []
    private var hintDots: [SKSpriteNode] = []
    private let hintHand = SKSpriteNode(texture: BooArt.shared.image("hand"))
    private let coachHand = SKSpriteNode(texture: BooArt.shared.image("hand"))

    init(size: CGSize, level: BooLevel, restored: BooState?, history: [BooState] = [], lanterns: [Int: Int] = [:],
         jarStyle: String, room: String, demo: Bool = false, spareHeight: CGFloat = 0) {
        let start = restored ?? BooState(level: level)
        state = start
        self.history = restored == nil ? [] : history
        families = level.families
        isDemo = demo
        self.spareHeight = spareHeight
        self.jarStyle = jarStyle
        shelfName = "shelf_\(room)"
        layout = BoardLayout(size: size, caps: start.jars.map { $0.cap }, top: demo ? 22 : 40, spare: spareHeight)
        super.init(size: size)
        scaleMode = .resizeFill
        backgroundColor = .clear
        lanternColors = BooBoardScene.lanterns(for: start, known: lanterns)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("BooBoardScene is only made in code")
    }

    /// Finished jars of a restored board get their family back; unknown ones take the freed families in order.
    private static func lanterns(for state: BooState, known: [Int: Int]) -> [Int: Int] {
        var result: [Int: Int] = [:]
        var left = state.freed.filter { color in !known.values.contains(color) }
        for (j, jar) in state.jars.enumerated() where jar.done {
            if let color = known[j], state.freed.contains(color) {
                result[j] = color
            } else if !left.isEmpty {
                result[j] = left.removeFirst()
            }
        }
        return result
    }

    /// Set by BooSceneView. The pause starts only after the board is on screen: a board that is paused
    /// before its first frames would stay empty.
    var wantsPause = false {
        didSet { applyPause() }
    }
    private(set) var drawnFrames = 0
    /// Called once, when the board is really on screen.
    var onFirstDraw: (() -> Void)?

    private func applyPause() {
        let pause = wantsPause && drawnFrames >= 3 && introStart == nil
        if isPaused != pause { isPaused = pause }
    }

    override func didFinishUpdate() {
        super.didFinishUpdate()
        if drawnFrames < 3 {
            drawnFrames += 1
            // The jars drop in from the first drawn frame, however long loading took.
            if introStart != nil { introStart = CACurrentMediaTime() + 0.06 }
            if drawnFrames == 3 {
                onFirstDraw?()
                onFirstDraw = nil
            }
        }
        if wantsPause { applyPause() }
    }

    override func didMove(to view: SKView) {
        openedAt = CACurrentMediaTime()
        if jars.isEmpty { build() }
    }

    override func didChangeSize(_ oldSize: CGSize) {
        super.didChangeSize(oldSize)
        guard size != oldSize else { return }
        if jars.isEmpty {
            // The scene was shown before it had a size: build it now.
            if view != nil { build() }
            return
        }
        relayout(animated: false)
    }

    // MARK: Building

    private func build() {
        GhostTextures.shared.preload(families: families) {}
        layout = BoardLayout(size: size, caps: state.jars.map { $0.cap }, top: isDemo ? 22 : 40, spare: spareHeight)
        guard !layout.slots.isEmpty else { return }
        fx.w = layout.w
        fx.isCalm = isCalm
        addChild(fx.layer)
        counterLayer.zPosition = 85
        addChild(counterLayer)
        for (j, jar) in state.jars.enumerated() {
            let node = JarNode(jar: jar, style: jarStyle, width: layout.w, index: j)
            node.isCalm = isCalm
            node.add(to: self)
            jars.append(node)
            let row = jar.g.map { makeGhost($0) }
            ghosts.append(row)
        }
        buildHint()
        relayout(animated: false)
        for (j, color) in lanternColors {
            guard let family = GhostFamily(rawValue: color), jars.indices.contains(j) else { continue }
            jars[j].lightNow(color: family.glow)
        }
        for color in state.freed { lightCounter(color, animated: false) }
        snoreAt = CACurrentMediaTime() + 13
        if !isDemo {
            introStart = CACurrentMediaTime() + 0.06
            stepIntro(now: CACurrentMediaTime())
        }
    }

    private func makeGhost(_ value: Ghost) -> GhostNode {
        let ghost = GhostNode(ghost: value, width: layout.w)
        ghost.isCalm = isCalm
        ghost.helper = showsHelper
        addChild(ghost)
        return ghost
    }

    private func buildHint() {
        for color in [UIColor(rgb: 0xFFD45A), UIColor(rgb: 0x6FF7F0)] {
            let outline = SKShapeNode()
            outline.strokeColor = color
            outline.lineWidth = 3.5
            outline.fillColor = .clear
            outline.zPosition = 80
            outline.isHidden = true
            addChild(outline)
            hintOutlines.append(outline)
        }
        for _ in 1..<14 {
            let dot = SKSpriteNode(texture: BooArt.shared.dot)
            dot.size = CGSize(width: 6.5, height: 6.5)
            dot.zPosition = 80
            dot.isHidden = true
            addChild(dot)
            hintDots.append(dot)
        }
        for hand in [hintHand, coachHand] {
            hand.anchorPoint = CGPoint(x: 0.3, y: 0.94)
            hand.zPosition = 82
            hand.isHidden = true
            addChild(hand)
        }
        hintHand.size = CGSize(width: 46, height: 46)
        coachHand.size = CGSize(width: 57.5, height: 57.5)
    }

    private func relayout(animated: Bool) {
        layout = BoardLayout(size: size, caps: state.jars.map { $0.cap }, top: isDemo ? 22 : 40, spare: spareHeight)
        guard layout.slots.count == jars.count else { return }
        fx.w = layout.w
        shelves.forEach { $0.removeFromParent() }
        shelves = layout.shelves.map { (shelf: BoardLayout.Shelf) -> SKSpriteNode in
            let node = SKSpriteNode(texture: BooArt.shared.image(self.shelfName))
            // 9-slice: 60 px ends of the 1200 px plank. The anchor is the top of the plank, where the jars stand.
            node.centerRect = CGRect(x: 0.05, y: 0, width: 0.9, height: 1)
            node.anchorPoint = CGPoint(x: 0.5, y: 0.87)
            node.size = CGSize(width: shelf.width, height: self.layout.shelfHeight * 2.4)
            node.position = CGPoint(x: shelf.center.x, y: shelf.top)
            node.zPosition = 0
            self.addChild(node)
            return node
        }
        for (j, node) in jars.enumerated() {
            node.place(layout.slots[j], jar: state.jars[j], width: layout.w, animated: animated)
            for (i, ghost) in ghosts[j].enumerated() {
                ghost.resize(to: layout.w)
                if ghost.isFlying { continue }
                ghost.zPosition = depth(of: i)
                let target = layout.ghostPosition(jar: j, index: i)
                if animated {
                    ghost.stretch(x: 1, y: 1)
                    ghost.run(.move(to: target, duration: 0.32).eased(.easeOut), withKey: "place")
                } else {
                    ghost.removeAction(forKey: "place")
                    ghost.position = target
                }
            }
            refreshGlows(j)
        }
        if let jar = selected { applySelectionPose(jar) }
        buildCounter()
        if let move = hintMove { placeHint(move) }
    }

    /// The top slot is drawn first, so a hat covers the ghost above it. Ghosts 26 to 30.
    private func depth(of index: Int) -> CGFloat {
        return 30 - CGFloat(min(4, index))
    }

    /// intro() of board.js: jars drop in, 420 ms each, 45 ms apart, back out, fading in during the first half.
    private func stepIntro(now: TimeInterval) {
        guard let start = introStart else { return }
        var done = true
        let w = layout.w
        for (i, jar) in jars.enumerated() {
            let q = Ease.clamp(CGFloat((now - start - Double(i) * 0.045) / 0.42), 0, 1)
            if q < 1 { done = false }
            let drop = (1 - Ease.back(q)) * w * 1.1
            jar.offset = CGPoint(x: 0, y: drop)
            jar.setAppearance(alpha: min(1, q * 2), scale: 1)
            for (k, ghost) in ghosts[i].enumerated() where ghost.action(forKey: "place") == nil && !ghost.isFlying {
                let p = layout.ghostPosition(jar: i, index: k)
                ghost.position = CGPoint(x: p.x, y: p.y + drop)
                ghost.alpha = min(1, q * 2)
            }
        }
        if done {
            introStart = nil
            for (i, jar) in jars.enumerated() {
                jar.offset = .zero
                for (k, ghost) in ghosts[i].enumerated() where ghost.action(forKey: "place") == nil && !ghost.isFlying {
                    ghost.position = layout.ghostPosition(jar: i, index: k)
                    ghost.alpha = 1
                }
            }
        }
    }

    // MARK: Frame

    override func update(_ currentTime: TimeInterval) {
        let now = currentTime
        let dt = lastTick == 0 ? CGFloat(1.0 / 60.0) : CGFloat(min(0.05, max(0, now - lastTick)))
        lastTick = now
        if introStart != nil { stepIntro(now: now) }
        if !bornAt.isEmpty {
            for (j, start) in bornAt where jars.indices.contains(j) {
                let q = Ease.clamp(CGFloat((now - start) / 0.38), 0, 1)
                jars[j].setAppearance(alpha: 1, scale: q >= 1 ? 1 : max(0.01, Ease.back(q)))
                if q >= 1 { bornAt[j] = nil }
            }
        }
        for row in ghosts {
            for ghost in row { ghost.tick(now: now) }
        }
        for jar in jars { jar.tick(now: now) }

        // Light ribbon and star dust behind everything in flight.
        let w = layout.w
        for ghost in flyers where ghost.leavesTrail && ghost.parent != nil {
            let isBig = ghost.trailScale != 1
            let point = isBig ? ghost.position : CGPoint(x: ghost.position.x, y: ghost.position.y - w * 0.16)
            if let last = ghost.trailLast {
                fx.ribbon(from: last, to: point, color: ghost.family.glow, scale: ghost.trailScale, now: now)
            }
            ghost.trailLast = point
            if !isBig, now - ghost.dustAt > 0.055 {
                ghost.dustAt = now
                fx.dust(at: ghost.position, color: ghost.family.glow)
            }
        }
        fx.update(now: now, dt: dt)
        if let move = hintMove { stepHint(move, now: now) }
        if let jar = handJar, layout.slots.indices.contains(jar), !isOver {
            let slot = layout.slots[jar]
            let bob = isCalm ? 0 : abs(CGFloat(sin(now / 0.3))) * 9
            coachHand.isHidden = false
            coachHand.position = CGPoint(x: slot.foot.x + w * 0.06, y: slot.foot.y + slot.height * 0.52 - bob)
        } else {
            coachHand.isHidden = true
        }
        if now > snoreAt {
            snoreAt = now + 13
            if !isOver, !isDemo, state.jars.contains(where: { jar in jar.g.contains { $0 & BooEngine.asleep != 0 } }) {
                output?.boardFeel(.snore)
            }
        }
    }

    #if DEBUG
    /// For the random-play test: what on the screen does not fit the rules' state. Nil while something moves.
    func mismatch() -> String? {
        guard drawnFrames >= 3, introStart == nil, !isDemo, !jars.isEmpty, selected == nil, bornAt.isEmpty else { return nil }
        guard ghosts.count == state.jars.count, jars.count == state.jars.count else {
            return "jars \(ghosts.count)/\(jars.count), state \(state.jars.count)"
        }
        if ghosts.joined().contains(where: { $0.isFlying || $0.action(forKey: "place") != nil }) || !flyers.isEmpty { return nil }
        for (j, jar) in state.jars.enumerated() {
            let wanted = jar.done ? [] : jar.g
            guard ghosts[j].count == wanted.count else { return "jar \(j): \(ghosts[j].count) ghosts, state \(wanted.count), done \(jar.done)" }
            for (i, ghost) in ghosts[j].enumerated() {
                if ghost.family.rawValue != BooEngine.color(wanted[i]) { return "jar \(j) slot \(i): wrong family" }
                if ghost.isAsleep != (wanted[i] & BooEngine.asleep != 0) { return "jar \(j) slot \(i): asleep \(ghost.isAsleep)" }
                if ghost.isShy != (wanted[i] & BooEngine.shy != 0) { return "jar \(j) slot \(i): shy \(ghost.isShy)" }
                let place = layout.ghostPosition(jar: j, index: i)
                if hypot(ghost.position.x - place.x, ghost.position.y - place.y) > layout.w * 0.2 { return "jar \(j) slot \(i): off its place" }
                if ghost.alpha < 0.95 || ghost.isHidden || ghost.parent == nil { return "jar \(j) slot \(i): not seen" }
                if abs(ghost.stretchX - 1) > 0.1 { return "jar \(j) slot \(i): narrow \(ghost.stretchX)" }
                if ghost.pose != .stack || ghost.leavesTrail { return "jar \(j) slot \(i): still in its flying look" }
            }
        }
        let known = Set(ghosts.joined().map { ObjectIdentifier($0) })
        let extra = children.compactMap { $0 as? GhostNode }.filter { !known.contains(ObjectIdentifier($0)) && $0.alpha > 0.05 && !$0.isHidden }
        return extra.isEmpty ? nil : "\(extra.count) ghost(s) on the screen that belong to no jar"
    }
    #endif

    // MARK: Touch

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard !isDemo, CACurrentMediaTime() - openedAt > deafTime, let touch = touches.first else { return }
        touchStart = layout.jar(at: touch.location(in: self))
        tap(touchStart)
    }

    /// Dragging: press on one jar, lift on another.
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        defer { touchStart = nil }
        guard !isDemo, !isOver, let start = touchStart, selected == start, let touch = touches.first,
              let end = layout.jar(at: touch.location(in: self)), end != start,
              BooEngine.canPour(state, start, end) else { return }
        tap(end)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        touchStart = nil
    }

    /// tap() of board.js. Public so VoiceOver actions and UI tests can use it.
    func tap(_ jar: Int?) {
        // Level 1: also a tap beside the jars does nothing, or the ghosts go down and the guide is stuck (R01 B-004).
        if let guide = guidedJar, guide != jar, !isOver {
            if jars.indices.contains(guide) { jars[guide].pulse() }
            return
        }
        guard let j = jar, !isOver, state.jars.indices.contains(j) else {
            if selected != nil { putDown(quiet: false) }
            return
        }
        let target = state.jars[j]
        guard let from = selected else {
            if target.done { return }
            if target.type == .lock {
                refuse(j, .locked(family: target.key))
                return
            }
            if target.g.isEmpty {
                jars[j].pulse()
                return
            }
            select(j)
            return
        }
        if from == j {
            if BooEngine.canSwap(target) { perform(BooMove(j, j)) } else { putDown(quiet: false) }
        } else if BooEngine.canPour(state, from, j) {
            perform(BooMove(from, j))
        } else {
            refuseTarget(j, from: from)
        }
    }

    private func select(_ jar: Int) {
        selected = jar
        selectedAt = CACurrentMediaTime()
        clearHint()
        output?.boardFeel(.select)
        let run = BooEngine.topRun(state.jars[jar])
        let row = ghosts[jar]
        for k in 0..<min(run, row.count) {
            let ghost = row[row.count - 1 - k]
            ghost.show("wow", for: 0.42)
            if k > 0 { ghost.squash(0.12) }
        }
        applySelectionPose(jar)
        output?.boardDidSelect(jar)
    }

    /// The top ghost hovers above the rim (back out 170 ms, then a 5% W bob), the rest of its run hops and looks up.
    /// A ghost that is still landing joins in when it lands.
    private func applySelectionPose(_ jar: Int) {
        guard selected == jar, ghosts.indices.contains(jar) else { return }
        let row = ghosts[jar]
        let n = row.count
        let run = min(n, BooEngine.topRun(state.jars[jar]))
        let start = selectedAt
        let calm = isCalm
        let w = layout.w
        for k in 0..<run {
            let index = n - 1 - k
            let ghost = row[index]
            if ghost.isFlying { continue }
            // A shy swap that is cut short here left the ghost narrow (R01 B-052).
            ghost.stretch(x: 1, y: 1)
            // Picked up while the jars still drop in: the intro leaves this ghost alone from now on (R03-21).
            ghost.alpha = 1
            let rest = layout.ghostPosition(jar: jar, index: index)
            let x0 = ghost.position.x
            if k == 0 {
                let hover = layout.mouth(jar).y - w * 0.02
                ghost.zPosition = 60
                ghost.setGlow(.selected)
                ghost.run(.customAction(withDuration: 36_000) { node, _ in
                    let e = CGFloat(CACurrentMediaTime() - start)
                    let t = Ease.clamp(e / 0.17, 0, 1)
                    let bob = calm ? 0 : sin(e / 0.26) * w * 0.05 * t
                    node.position = CGPoint(x: Ease.lerp(x0, rest.x, Ease.out(t)), y: Ease.lerp(rest.y, hover, Ease.back(t)) + bob)
                }, withKey: "place")
            } else {
                let lift = CGFloat(run - k)
                let phase = CGFloat(k)
                ghost.run(.customAction(withDuration: 36_000) { node, _ in
                    let e = CGFloat(CACurrentMediaTime() - start)
                    let t = Ease.clamp(e / 0.17, 0, 1)
                    let hop = calm ? 0 : abs(sin(e / 0.22 + phase)) * w * 0.03
                    node.position = CGPoint(x: Ease.lerp(x0, rest.x, Ease.out(t)), y: rest.y + w * 0.10 * Ease.back(t) * lift + hop)
                }, withKey: "place")
            }
        }
    }

    private func putDown(quiet: Bool) {
        guard let jar = selected else { return }
        selected = nil
        let row = ghosts[jar]
        let n = row.count
        let run = min(n, BooEngine.topRun(state.jars[jar]))
        for k in 0..<run {
            let index = n - 1 - k
            let ghost = row[index]
            if ghost.isFlying { continue }
            let target = layout.ghostPosition(jar: jar, index: index)
            if k == 0 {
                let z = depth(of: index)
                ghost.run(.sequence([
                    .move(to: target, duration: 0.16).eased(.easeOut),
                    .run { [weak ghost] in
                        ghost?.zPosition = z
                        ghost?.setGlow(.band)
                        ghost?.squash(0.14)
                    }
                ]), withKey: "place")
            } else {
                ghost.run(.move(to: target, duration: 0.12).eased(.easeOut), withKey: "place")
            }
        }
        if !quiet { output?.boardFeel(.land) }
    }

    /// Every resting ghost of a jar back to its slot (120 ms).
    private func settle(_ jar: Int) {
        guard ghosts.indices.contains(jar) else { return }
        for (i, ghost) in ghosts[jar].enumerated() where !ghost.isFlying && ghost.action(forKey: "place") != nil {
            ghost.zPosition = depth(of: i)
            ghost.stretch(x: 1, y: 1)
            ghost.run(.move(to: layout.ghostPosition(jar: jar, index: i), duration: 0.12).eased(.easeOut), withKey: "place")
        }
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
            putDown(quiet: true)
            select(jar)
        } else if target.type == .lock {
            refuse(jar, .locked(family: target.key))
        } else {
            refuse(jar, .wrongFamily)
        }
    }

    private func refuse(_ jar: Int, _ reason: Refusal) {
        jars[jar].shake()
        ghosts[jar].forEach { $0.show("worried", for: 0.5) }
        output?.boardFeel(.refused)
        output?.boardRefused(reason)
    }

    // MARK: Moves

    /// Public for VoiceOver and tests: plays one allowed move as if it was tapped.
    @discardableResult
    func play(_ move: BooMove) -> Bool {
        guard !isOver, BooEngine.canPour(state, move.from, move.to) else { return false }
        if selected != nil { putDown(quiet: true) }
        perform(move)
        return true
    }

    private func perform(_ move: BooMove) {
        guard let result = BooEngine.apply(state, move) else { return }
        // The rest of a hopping run goes back to rest; the ghosts that leave take over from where they are.
        if let jar = selected { settle(jar) }
        history.append(state)
        state = result.state
        selected = nil
        clearHint()
        var end: TimeInterval = 0
        for event in result.events {
            switch event {
            case .pour(let from, let to, let count):
                end = max(end, pour(from: from, to: to, count: count))
            case .swap(let jar):
                swapTop(jar)
                end = max(end, 0.38)
                combo = 0
            case .wake(let jar, let slots):
                let base = jar == move.to && move.from != move.to ? end : 0.15
                for (i, slot) in slots.enumerated() where ghosts[jar].indices.contains(slot) {
                    scheduleWake(ghosts[jar][slot], after: base + Double(i) * 0.11)
                }
            case .free(let jar, let color):
                free(jar, color: color, after: end)
            case .unlock(let jar, _):
                scheduleUnlock(jar, after: end + 0.9)
            }
        }
        refreshGlows(move.from)
        refreshGlows(move.to)
        output?.boardDidMove(move, events: result.events, landing: end)
        judge(after: end)
    }

    /// Leave 120 ms, spiral flight 330 ms + 0.22 ms per point, dive 130 to 184 ms. The next ghost starts 60 ms later.
    private func pour(from: Int, to: Int, count: Int) -> TimeInterval {
        let joins = ghosts[to].count > 0
        combo = joins ? combo + 1 : 0
        output?.boardFeel(.pour(step: min(6, combo)))
        let a = layout.slots[from].foot
        let b = layout.slots[to].foot
        let distance = hypot(b.x - a.x, b.y - a.y)
        let fly = isCalm ? 0.24 : 0.33 + Double(distance) * 0.00022
        let sideways = b.x - a.x
        var last: TimeInterval = 0
        var topColor = UIColor.white

        for k in 0..<count {
            guard let ghost = ghosts[from].popLast() else { break }
            ghosts[to].append(ghost)
            let index = ghosts[to].count - 1
            let direction: CGFloat = sideways > 0.5 ? 1 : (sideways < -0.5 ? -1 : (k % 2 == 1 ? 1 : -1))
            let wait = Double(k) * 0.06
            // A ghost that already hovers above its rim leaves at once; one that is still flying somewhere is led back.
            let mouth = layout.mouth(from)
            let aboveRim = ghost.position.y > layout.slots[from].foot.y + layout.slots[from].height + layout.w * 0.1
            let near = hypot(ghost.position.x - mouth.x, ghost.position.y - mouth.y) < layout.w
            let rise = aboveRim && near ? 0.001 : 0.12
            let dive = 0.13 + Double(3 - min(3, index)) * 0.018
            last = max(last, wait + rise + fly + dive)
            topColor = ghost.family.glow
            launch(ghost, from: from, to: to, index: index, order: k, count: count, wait: wait,
                   rise: rise, fly: fly, dive: dive, direction: direction)
        }
        for ghost in ghosts[to].suffix(count) { ghost.show("happy", for: last + 0.26) }
        if combo >= 3, !isCalm, !isDemo {
            let m = layout.mouth(to)
            fx.word("x\(combo)", at: CGPoint(x: m.x, y: m.y + layout.w * 0.2), size: 24, color: topColor,
                    delay: max(0, last - 0.06), duration: 0.9, sceneWidth: size.width)
        }
        return last
    }

    private func launch(_ ghost: GhostNode, from: Int, to: Int, index: Int, order k: Int, count: Int,
                        wait: TimeInterval, rise: TimeInterval, fly: TimeInterval, dive: TimeInterval, direction: CGFloat) {
        ghost.removeAction(forKey: "place")
        ghost.alpha = 1
        ghost.isFlying = true
        ghost.leavesTrail = false
        ghost.zPosition = 60 + CGFloat(count - k)
        ghost.setGlow(.flying)
        let x0 = ghost.position
        let phase = CGFloat(k) * 1.25
        let calm = isCalm
        let lastTime = FlightClock(CACurrentMediaTime())

        let leave = SKAction.tween(rise) { [weak self, weak ghost] q in
            guard let self = self, let ghost = ghost, self.layout.slots.indices.contains(from) else { return }
            let m0 = self.layout.mouth(from)
            let u = Ease.cubicIn(q) * 0.35 + Ease.out(q) * 0.65
            ghost.position = CGPoint(x: Ease.lerp(x0.x, m0.x, u), y: Ease.lerp(x0.y, m0.y, u))
            let s = sin(u * .pi)
            ghost.stretch(x: 1 - 0.24 * s, y: 1 + 0.22 * s)
        }
        let startFlight = SKAction.run { [weak self, weak ghost] in
            guard let self = self, let ghost = ghost else { return }
            ghost.setPose(.free)
            ghost.trailLast = nil
            ghost.trailScale = 1
            ghost.leavesTrail = true
            lastTime.value = CACurrentMediaTime()
            self.addFlyer(ghost)
        }
        let flight = SKAction.tween(fly) { [weak self, weak ghost] q in
            guard let self = self, let ghost = ghost,
                  self.layout.slots.indices.contains(from), self.layout.slots.indices.contains(to) else { return }
            let a = self.layout.mouth(from)
            let b = self.layout.mouth(to)
            let u = Ease.sine(q)
            let arc = min(130, 34 + hypot(b.x - a.x, b.y - a.y) * 0.28)
            let cx = (a.x + b.x) / 2
            let cy = min(self.size.height - 30, max(a.y, b.y) + arc)
            let v = 1 - u
            let bx = v * v * a.x + 2 * v * u * cx + u * u * b.x
            let by = v * v * a.y + 2 * v * u * cy + u * u * b.y
            let radius = calm ? 0 : self.layout.w * 0.52 * sin(q * .pi)
            let angle = direction * q * 2 * .pi * 1.35 + phase
            let point = CGPoint(x: bx + cos(angle) * radius, y: by - sin(angle) * radius * 0.8)
            // Lean into the turn and stretch with the speed, measured per 60 Hz frame.
            let now = CACurrentMediaTime()
            let perFrame = CGFloat((1.0 / 60.0) / max(1.0 / 240.0, now - lastTime.value))
            lastTime.value = now
            let vx = (point.x - ghost.position.x) * perFrame
            let vy = (point.y - ghost.position.y) * perFrame
            let lean = -Ease.clamp(atan2(vx, max(vy, 1.2)) * 0.55, -0.9, 0.9)
            ghost.zRotation += (lean - ghost.zRotation) * 0.25
            let speed = Ease.clamp(hypot(vx, vy) / 14, 0, 0.22)
            let s = 0.82 + 0.18 * sin(q * .pi)
            ghost.stretch(x: (1 - speed * 0.6) * s, y: (1 + speed) * s)
            ghost.position = point
        }
        let enter = SKAction.run { [weak self, weak ghost] in
            guard let self = self, let ghost = ghost else { return }
            ghost.leavesTrail = false
            ghost.setPose(.stack)
            ghost.zRotation = 0
            // Behind the front glass from here on.
            ghost.zPosition = self.depth(of: index)
        }
        let diveAction = SKAction.tween(dive) { [weak self, weak ghost] q in
            guard let self = self, let ghost = ghost, self.layout.slots.indices.contains(to) else { return }
            let m1 = self.layout.mouth(to)
            let target = self.layout.ghostPosition(jar: to, index: index)
            let u = Ease.cubicIn(q) * 0.5 + q * 0.5
            ghost.position = CGPoint(x: Ease.lerp(m1.x, target.x, u), y: Ease.lerp(m1.y, target.y, u))
            let s = sin(u * .pi)
            ghost.stretch(x: 1 - 0.2 * s, y: 1 + 0.22 * s)
        }
        let land = SKAction.run { [weak self, weak ghost] in
            self?.landed(ghost, jar: to, index: index)
        }
        ghost.run(.sequence([.wait(forDuration: wait), leave, startFlight, flight, enter, diveAction, land]), withKey: "place")
    }

    /// The time of the last flight frame, shared by the closures of one flight (a class, so no captured var is mutated).
    private final class FlightClock {
        var value: TimeInterval
        init(_ value: TimeInterval) { self.value = value }
    }

    private func addFlyer(_ ghost: GhostNode) {
        if !flyers.contains(where: { $0 === ghost }) { flyers.append(ghost) }
    }

    private func removeFlyer(_ ghost: GhostNode) {
        flyers.removeAll { $0 === ghost || $0.parent == nil }
    }

    private func landed(_ ghost: GhostNode?, jar: Int, index: Int) {
        guard let ghost = ghost else { return }
        ghost.isFlying = false
        ghost.leavesTrail = false
        removeFlyer(ghost)
        ghost.stretch(x: 1, y: 1)
        ghost.zRotation = 0
        ghost.squash(0.24)
        output?.boardFeel(.land)
        fx.burst(at: CGPoint(x: ghost.position.x, y: ghost.position.y - layout.w * 0.2), color: ghost.family.glow,
                 count: 4, speed: 0.6)
        // A ghost of a family that is melting already only lands; the melt takes it from here.
        guard ghosts.indices.contains(jar), ghosts[jar].indices.contains(index), ghosts[jar][index] === ghost else { return }
        ghost.position = layout.ghostPosition(jar: jar, index: index)
        ghost.zPosition = depth(of: index)
        ghost.setGlow(state.jars[jar].type == .lock ? .none : .band)
        for k in 1...2 where ghosts[jar].indices.contains(index - k) {
            let below = ghosts[jar][index - k]
            if !below.isFlying { below.squash(0.13 / CGFloat(k)) }
        }
        refreshGlows(jar)
        if selected == jar { applySelectionPose(jar) }
    }

    /// Shy swap, 360 ms cubic in-out with a side step of 0.3 W.
    private func swapTop(_ jar: Int) {
        let n = ghosts[jar].count
        guard n > 1 else { return }
        ghosts[jar].swapAt(n - 1, n - 2)
        ghosts[jar][n - 2].setShy(false)
        output?.boardFeel(.giggle)
        for (order, i) in [n - 1, n - 2].enumerated() {
            let ghost = ghosts[jar][i]
            // The jar was tapped while this ghost was still in the air: out of its flying look (R03-22).
            ghost.isFlying = false
            ghost.leavesTrail = false
            removeFlyer(ghost)
            ghost.setPose(.stack)
            ghost.zRotation = 0
            ghost.alpha = 1
            ghost.show(order == 0 ? "happy" : "wow", for: 0.7)
            let from = ghost.position
            let target = layout.ghostPosition(jar: jar, index: i)
            let side: CGFloat = (order == 1 ? 1 : -1) * layout.w * 0.30
            ghost.zPosition = depth(of: i)
            ghost.setGlow(.band)
            ghost.run(.sequence([
                .tween(0.36) { [weak ghost] q in
                    guard let ghost = ghost else { return }
                    let u = Ease.inOut(q)
                    ghost.position = CGPoint(x: Ease.lerp(from.x, target.x, u) + sin(q * .pi) * side,
                                             y: Ease.lerp(from.y, target.y, u))
                    ghost.stretch(x: q >= 1 ? 1 : 0.8, y: 1)
                },
                .run { [weak ghost] in ghost?.squash(0.14) }
            ]), withKey: "place")
        }
    }

    private func scheduleWake(_ ghost: GhostNode, after delay: TimeInterval) {
        run(.sequence([.wait(forDuration: delay), .run { [weak self, weak ghost] in
            guard let self = self, let ghost = ghost else { return }
            self.wake(ghost)
        }]))
    }

    /// Wake up: squash .3, star burst, wow face. Only if the rules still say this ghost is awake (an undo may have
    /// taken the waking move back).
    private func wake(_ ghost: GhostNode) {
        guard ghost.isAsleep else { return }
        for (j, row) in ghosts.enumerated() {
            guard let i = row.firstIndex(where: { $0 === ghost }) else { continue }
            guard state.jars[j].g.indices.contains(i), state.jars[j].g[i] & BooEngine.asleep == 0 else { return }
            ghost.wakeUp()
            fx.burst(at: ghost.position, color: ghost.family.glow, count: 7, speed: 0.9, star: true)
            output?.boardFeel(.sleeperWakes)
            refreshGlows(j)
            return
        }
    }

    // MARK: Free

    /// Melt 460 ms, then cork, big ghost 1150 ms to the counter row, and the jar becomes a lantern.
    private func free(_ jar: Int, color: Int, after delay: TimeInterval) {
        guard let family = GhostFamily(rawValue: color) else { return }
        let group = ghosts[jar]
        ghosts[jar] = []
        melting[color] = group
        lanternColors[jar] = color
        if selected == jar { selected = nil }
        let start = delay + 0.06
        for (i, ghost) in group.reversed().enumerated() {
            let k = group.count - 1 - i
            ghost.run(.sequence([
                .wait(forDuration: start),
                .run { [weak self, weak ghost] in
                    guard let ghost = ghost else { return }
                    // A ghost of the group may still be in the air: it melts from where it is.
                    ghost.removeAction(forKey: "place")
                    ghost.isFlying = true
                    ghost.leavesTrail = false
                    self?.removeFlyer(ghost)
                    ghost.setPose(.stack)
                    // Woke up in this same move: show who it is before it melts (R01 B-053).
                    ghost.wakeUp()
                    ghost.zPosition = 33
                    ghost.setGlow(.none)
                    ghost.show("happy", for: 1.2)
                },
                .tween(0.46) { [weak self, weak ghost] q in
                    guard let self = self, let ghost = ghost, self.layout.slots.indices.contains(jar) else { return }
                    // Read every time: an extra jar moves this jar while its ghosts melt (R03-24).
                    let slot = self.layout.slots[jar]
                    let w = self.layout.w
                    let x = slot.foot.x
                    let y0 = self.layout.ghostPosition(jar: jar, index: k).y
                    let cy = slot.foot.y + slot.height * 0.42
                    let u = Ease.inOut(q)
                    let a = u * .pi * 2 * 1.5 + CGFloat(k) * .pi / 2
                    let r = sin(q * .pi) * w * 0.16
                    ghost.position = CGPoint(x: x + cos(a) * r, y: Ease.lerp(y0, cy, u) - sin(a) * r)
                    ghost.stretch(x: 1 - 0.15 * u, y: 1 - 0.1 * u + 0.08 * sin(q * 20))
                    ghost.zRotation = -sin(q * 18 + CGFloat(k)) * 0.12
                },
                .hide()
            ]), withKey: "melt")
        }
        let freedAt = state.freed.count
        run(.sequence([
            .wait(forDuration: start),
            .run { [weak self] in self?.output?.boardFeel(.giggle) },
            .tween(0.46) { [weak self] q in
                self?.jars[jar].setMergeGlow(color: family.glow, q: q)
            },
            .run { [weak self] in
                guard let self = self, self.jars.indices.contains(jar) else { return }
                self.jars[jar].lightLantern(color: family.glow, at: CACurrentMediaTime())
                self.releaseBigGhost(family, jar: jar, freedCount: freedAt)
            }
        ]), withKey: "free-\(color)")
    }

    /// The big free ghost: 0-30% rise (back out), 30-60% wiggle, 60-100% swoop to its circle in the counter row.
    private func releaseBigGhost(_ family: GhostFamily, jar: Int, freedCount: Int) {
        let slot = layout.slots[jar]
        let w = layout.w
        let rim = CGPoint(x: slot.foot.x, y: slot.foot.y + slot.height)
        let mouth = layout.mouth(jar)
        output?.boardFeel(.cork)
        run(.sequence([.wait(forDuration: 0.08), .run { [weak self] in self?.output?.boardFeel(.bigGhostFlies) }]))
        fx.burst(at: rim, color: family.glow, count: 22, speed: 1.7, star: true)
        fx.ring(at: rim, color: family.glow)
        fx.flyCork(from: rim, towardCenter: true, sceneWidth: size.width)

        // Family word 1 to 5: round(n / families x 5).
        let n = (state.freed.firstIndex(of: family.rawValue) ?? max(0, freedCount - 1)) + 1
        let step = min(5, max(1, Int((Double(n) / Double(max(1, families.count)) * 5 + 0.5).rounded(.down))))
        output?.boardFeel(.familyWord(step: step))
        if !isDemo {
            let up = mouth.y + w * 1.95
            let y = up < size.height - 58 ? up : mouth.y - w * 1.75
            fx.word(L("combo.\(step)"), at: CGPoint(x: Ease.clamp(slot.foot.x, 90, size.width - 90), y: y), size: 36,
                    color: family.glow, delay: 0.09, duration: 1.05, sceneWidth: size.width)
        }

        let big = GhostNode(ghost: family.rawValue, width: w)
        big.isFlying = true
        big.isCalm = true
        big.setPose(.free)
        big.makeBig()
        big.show("happy", for: 5)
        big.zPosition = 70
        big.name = "big-\(family.rawValue)"
        big.position = CGPoint(x: slot.foot.x, y: slot.foot.y + slot.height * 0.5)
        big.setScale(0.6)
        addChild(big)
        let hx = Ease.clamp(slot.foot.x, w * 1.1, size.width - w * 1.1)
        let hy = min(size.height - 76, mouth.y + w * 0.35)
        let goal = counterTarget(family.rawValue)
        let x0 = big.position
        let side: CGFloat = hx > goal.x ? 1 : -1
        big.run(.sequence([
            .tween(1.15) { [weak self, weak big] q in
                guard let self = self, let big = big else { return }
                var x: CGFloat
                var y: CGFloat
                var sc: CGFloat
                var rot: CGFloat = 0
                if q < 0.30 {
                    let u = Ease.back(q / 0.30)
                    x = Ease.lerp(x0.x, hx, u)
                    y = Ease.lerp(x0.y, hy, u)
                    sc = Ease.lerp(0.6, 1.75, u)
                } else if q < 0.60 {
                    let u = (q - 0.30) / 0.30
                    x = hx + sin(u * 2 * .pi) * w * 0.16
                    y = hy + abs(sin(u * 2 * .pi)) * w * 0.12
                    sc = 1.75
                    rot = -sin(u * 2 * .pi) * 0.22
                } else {
                    let u = Ease.inOut((q - 0.60) / 0.40)
                    x = Ease.lerp(hx, goal.x, u) + sin(u * .pi) * w * 0.8 * side
                    y = Ease.lerp(hy, goal.y, u)
                    sc = Ease.lerp(1.75, 0.42, u)
                    rot = sin(u * .pi) * 0.6 * side
                    if !big.leavesTrail {
                        big.trailLast = nil
                        big.leavesTrail = true
                        self.addFlyer(big)
                    }
                    big.trailScale = sc
                }
                big.position = CGPoint(x: x, y: y)
                big.setScale(sc)
                big.zRotation = rot
            },
            .run { [weak self, weak big] in
                guard let self = self else { return }
                if let big = big { self.removeFlyer(big) }
                self.lightCounter(family.rawValue, animated: true)
                self.fx.burst(at: goal, color: family.glow, count: 10, speed: 0.9, star: true)
                self.output?.boardFeel(.coin)
                self.output?.boardDidFree(color: family.rawValue, freed: self.state.freed.count, families: self.families.count)
            },
            .removeFromParent()
        ]))
    }

    private func scheduleUnlock(_ jar: Int, after delay: TimeInterval) {
        run(.sequence([.wait(forDuration: delay), .run { [weak self] in
            guard let self = self, self.state.jars.indices.contains(jar) else { return }
            self.jars[jar].rebuildExtras(for: self.state.jars[jar])
            self.jars[jar].pulse()
            let slot = self.layout.slots[jar]
            self.fx.burst(at: CGPoint(x: slot.foot.x, y: slot.foot.y + slot.height / 2), color: UIColor(rgb: 0xFFC860),
                          count: 18, speed: 1.2, star: true)
            self.output?.boardFeel(.candle)
            self.refreshGlows(jar)
        }]), withKey: "unlock-\(jar)")
    }

    // MARK: Glows

    /// The additive light behind a jar: one glow per run of awake, resting ghosts of a family, and one on the shelf.
    private func refreshGlows(_ j: Int) {
        guard jars.indices.contains(j), state.jars.indices.contains(j), ghosts.indices.contains(j) else { return }
        let jar = state.jars[j]
        let row = ghosts[j]
        for (i, ghost) in row.enumerated() where !ghost.isFlying && !(selected == j && i == row.count - 1) {
            ghost.setGlow(jar.type == .lock ? .none : .band)
        }
        if jar.done {
            jars[j].setGlows(runs: [], bottom: nil)
            return
        }
        var runs: [(color: UIColor, y: CGFloat, count: Int)] = []
        let foot = layout.slots[j].foot.y
        var k = 0
        while k < row.count {
            var n = 1
            while k + n < row.count, row[k + n].family == row[k].family, !row[k + n].isAsleep, !row[k].isAsleep { n += 1 }
            let first = row[k]
            let top = row[k + n - 1]
            if !first.isAsleep, !first.isFlying, !top.isFlying, runs.count < 5 {
                let y = (layout.ghostPosition(jar: j, index: k).y + layout.ghostPosition(jar: j, index: k + n - 1).y) / 2
                runs.append((color: first.family.glow, y: y - foot, count: n))
            }
            k += n
        }
        var bottom: UIColor?
        if let first = row.first, !first.isAsleep, !first.isFlying { bottom = first.family.glow }
        jars[j].setGlows(runs: runs, bottom: bottom)
    }

    // MARK: Counter row

    private func buildCounter() {
        counterLayer.removeAllChildren()
        counterHolders = [:]
        counterLit = [:]
        counterGlow = [:]
        counterFace = [:]
        guard !isDemo, !families.isEmpty else { return }
        let n = families.count
        let first = layout.counterPosition(index: 0, count: n)
        let last = layout.counterPosition(index: n - 1, count: n)
        let r = first.radius
        let pillWidth = last.center.x - first.center.x + r * 2 + 12
        let pillHeight = r * 2 + 8
        let pill = SKSpriteNode(texture: BooArt.shared.counterPill(width: pillWidth, height: pillHeight))
        pill.size = CGSize(width: pillWidth + 2, height: pillHeight + 2)
        pill.position = CGPoint(x: (first.center.x + last.center.x) / 2, y: first.center.y)
        counterLayer.addChild(pill)
        for (i, color) in families.enumerated() {
            guard let family = GhostFamily(rawValue: color) else { continue }
            let spot = layout.counterPosition(index: i, count: n)
            let holder = SKNode()
            holder.position = spot.center
            holder.zPosition = 1
            let glow = SKSpriteNode(texture: BooArt.shared.image("fx_glow"))
            glow.color = family.glow
            glow.colorBlendFactor = 1
            glow.blendMode = .add
            glow.size = CGSize(width: spot.radius * 4.2, height: spot.radius * 4.2)
            glow.alpha = 0.8
            glow.isHidden = true
            holder.addChild(glow)
            let disc = SKSpriteNode(texture: BooArt.shared.counterDisc)
            let d = spot.radius * 2 * 64 / 58
            disc.size = CGSize(width: d, height: d)
            disc.zPosition = 1
            holder.addChild(disc)
            let lit = SKSpriteNode(texture: BooArt.shared.counterDiscLit)
            lit.size = disc.size
            lit.color = family.glow
            lit.colorBlendFactor = 1
            lit.zPosition = 2
            lit.isHidden = true
            holder.addChild(lit)
            let face = SKSpriteNode(texture: GhostTextures.shared.texture("ghost_\(family.id)_stack_idle"))
            face.anchorPoint = CGPoint(x: 0.5, y: 0.455)
            let pixels = GhostTextures.shared.pixelSize("ghost_\(family.id)_stack_idle")
            let scale = spot.radius * 1.42 / JarGeometry.ghostPictureBody
            face.size = CGSize(width: pixels.width * scale, height: pixels.height * scale)
            face.position = CGPoint(x: 0, y: -spot.radius * 0.10)
            face.alpha = 0.55
            face.zPosition = 3
            holder.addChild(face)
            counterLayer.addChild(holder)
            counterHolders[color] = holder
            counterLit[color] = lit
            counterGlow[color] = glow
            counterFace[color] = face
        }
        for color in litColors { lightCounter(color, animated: false) }
    }

    private func counterTarget(_ color: Int) -> CGPoint {
        let index = families.firstIndex(of: color) ?? 0
        return layout.counterPosition(index: index, count: max(1, families.count)).center
    }

    private func lightCounter(_ color: Int, animated: Bool) {
        litColors.insert(color)
        guard let holder = counterHolders[color], let family = GhostFamily(rawValue: color) else { return }
        counterLit[color]?.isHidden = false
        counterGlow[color]?.isHidden = false
        counterFace[color]?.texture = GhostTextures.shared.texture("ghost_\(family.id)_stack_happy")
        counterFace[color]?.alpha = 1
        guard animated else { return }
        holder.run(.tween(0.38) { [weak holder] q in
            holder?.setScale(q >= 1 ? 1 : 1 + 0.35 * sin(q * .pi))
        }, withKey: "lit")
    }

    private func unlightCounter(_ color: Int) {
        litColors.remove(color)
        guard let family = GhostFamily(rawValue: color) else { return }
        counterLit[color]?.isHidden = true
        counterGlow[color]?.isHidden = true
        counterFace[color]?.texture = GhostTextures.shared.texture("ghost_\(family.id)_stack_idle")
        counterFace[color]?.alpha = 0.55
        counterHolders[color]?.removeAction(forKey: "lit")
        counterHolders[color]?.setScale(1)
    }

    // MARK: Win and stuck

    private func judge(after landing: TimeInterval) {
        removeAction(forKey: "judge")
        guard !isDemo else { return }
        if BooEngine.isWin(state) {
            isOver = true
            putDown(quiet: true)
            // R01 B-002: told at once, not from a scene action that a pause can stop. The play screen waits for the last
            // big ghost (it needs 1.67 s to the counter) before it celebrates.
            output?.boardDidWin(moves: state.moves, landing: landing)
            return
        }
        guard BooEngine.isStuck(state) else { return }
        let at = state.moves
        run(.sequence([.wait(forDuration: landing + 0.9), .run { [weak self] in
            guard let self = self, self.state.moves == at, !self.isOver else { return }
            self.output?.boardIsStuck()
        }]), withKey: "judge")
    }

    /// Endless: the candle burnt out. Input stops until a continue.
    func stopPlay() {
        isOver = true
        removeAction(forKey: "judge")
        putDown(quiet: true)
        clearHint()
    }

    /// After a revive or a continue.
    func resumePlay() {
        guard !BooEngine.isWin(state) else { return }
        isOver = false
    }

    /// A big word in the middle of the board (endless "Boo-m!" after a cleared board).
    func popWord(_ text: String) {
        fx.word(text, at: CGPoint(x: size.width / 2, y: size.height * 0.55), size: 40, color: UIColor(rgb: 0xFFD45A),
                delay: 0, duration: 0.9, sceneWidth: size.width)
    }

    // MARK: Boosters

    /// Takes one move back: 260 ms cubic in-out on a small arc. A family that comes back leaves its lantern and the
    /// counter, a ghost that was seen stays awake, a shy ghost gets its swap back.
    @discardableResult
    func undo() -> Bool {
        guard !isOver || !BooEngine.isWin(state), let undone = history.popLast() else { return false }
        var previous = undone
        isOver = false
        removeAction(forKey: "judge")
        clearHint()
        selected = nil
        combo = 0
        let current = state
        var pool: [Int: [GhostNode]] = [:]
        for color in current.freed where !previous.freed.contains(color) {
            removeAction(forKey: "free-\(color)")
            childNode(withName: "big-\(color)")?.removeFromParent()
            unlightCounter(color)
            if let group = melting[color] {
                for ghost in group {
                    ghost.removeAction(forKey: "melt")
                    ghost.isHidden = false
                    pool[ghost.family.rawValue, default: []].append(ghost)
                }
                melting[color] = nil
            }
            for (j, lantern) in lanternColors where lantern == color {
                lanternColors[j] = nil
                if jars.indices.contains(j) {
                    jars[j].putOut()
                    jars[j].setMergeGlow(color: .white, q: 1)
                }
            }
        }
        for j in previous.jars.indices where previous.jars[j].type == .lock {
            removeAction(forKey: "unlock-\(j)")
        }
        flyers.removeAll { $0.name == nil }

        // Ghosts that keep their place stay; the others come from the pool, nearest first.
        let old = ghosts
        var used: Set<ObjectIdentifier> = []
        var next: [[GhostNode?]] = previous.jars.map { Array(repeating: nil, count: $0.g.count) }
        for j in previous.jars.indices where j < old.count {
            for k in previous.jars[j].g.indices where k < old[j].count {
                let ghost = old[j][k]
                if ghost.family.rawValue == BooEngine.color(previous.jars[j].g[k]) && !ghost.isFlying {
                    next[j][k] = ghost
                    used.insert(ObjectIdentifier(ghost))
                }
            }
        }
        for ghost in old.joined() where !used.contains(ObjectIdentifier(ghost)) {
            pool[ghost.family.rawValue, default: []].append(ghost)
        }
        var rebuilt: [[GhostNode]] = []
        for j in previous.jars.indices {
            var row: [GhostNode] = []
            for k in previous.jars[j].g.indices {
                let value = previous.jars[j].g[k]
                let target = layout.ghostPosition(jar: j, index: k)
                var ghost: GhostNode
                var moves = false
                if let kept = next[j][k] {
                    ghost = kept
                    moves = hypot(kept.position.x - target.x, kept.position.y - target.y) > 0.5
                } else if let taken = takeGhost(BooEngine.color(value), near: target, from: &pool) {
                    ghost = taken
                    moves = true
                } else {
                    ghost = makeGhost(value)
                    ghost.position = target
                    ghost.setScale(0.01)
                    ghost.run(.tween(0.26) { [weak ghost] q in ghost?.setScale(max(0.01, Ease.back(q))) })
                }
                if value & BooEngine.asleep != 0, !ghost.isAsleep {
                    previous.jars[j].g[k] = value & ~BooEngine.asleep
                }
                ghost.setShy(value & BooEngine.shy != 0)
                ghost.isFlying = false
                ghost.leavesTrail = false
                ghost.removeAction(forKey: "melt")
                ghost.setPose(.stack)
                ghost.zRotation = 0
                ghost.stretch(x: 1, y: 1)
                ghost.alpha = 1
                ghost.isHidden = false
                ghost.zPosition = depth(of: k)
                if moves {
                    let from = ghost.position
                    let lift = layout.w * 0.7
                    ghost.run(.sequence([
                        .tween(0.26) { [weak ghost] q in
                            let u = Ease.inOut(q)
                            ghost?.position = CGPoint(x: Ease.lerp(from.x, target.x, u),
                                                      y: Ease.lerp(from.y, target.y, u) + sin(q * .pi) * lift)
                        },
                        .run { [weak ghost] in ghost?.squash(0.14) }
                    ]), withKey: "place")
                } else {
                    ghost.removeAction(forKey: "place")
                    ghost.position = target
                }
                row.append(ghost)
            }
            rebuilt.append(row)
        }
        // Whoever is left over (cannot happen with a correct history) is put away.
        for ghost in pool.values.joined() {
            ghost.removeAllActions()
            ghost.removeFromParent()
        }
        state = previous
        ghosts = rebuilt
        for (j, jar) in state.jars.enumerated() where jars.indices.contains(j) {
            jars[j].rebuildExtras(for: jar)
            if !jar.done {
                jars[j].putOut()
            } else if let color = lanternColors[j], let family = GhostFamily(rawValue: color), jars[j].lanternStart == nil,
                      // Still melting: its lantern lights by itself (R03-25).
                      action(forKey: "free-\(color)") == nil {
                jars[j].lightNow(color: family.glow)
            }
            refreshGlows(j)
        }
        output?.boardFeel(.pour(step: 0))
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

    /// Booster and revive: one more empty jar. It is added to the history too, so undo keeps it.
    func addJar() {
        state = BooEngine.addingJar(state)
        history = history.map { BooEngine.addingJar($0) }
        guard let extra = state.jars.last else { return }
        let index = state.jars.count - 1
        let node = JarNode(jar: extra, style: jarStyle, width: layout.w, index: index)
        node.isCalm = isCalm
        node.add(to: self)
        jars.append(node)
        ghosts.append([])
        removeAction(forKey: "judge")
        clearHint()
        relayout(animated: true)
        node.place(layout.slots[index], jar: extra, width: layout.w, animated: false)
        node.setAppearance(alpha: 1, scale: 0.01)
        bornAt[index] = CACurrentMediaTime()
        output?.boardFeel(.unlock)
    }

    // MARK: Hint

    /// Both jars outlined (yellow from, cyan to), a dotted arc that fills in every 1.3 s, and the pointing hand.
    func showHint(_ move: BooMove) {
        guard state.jars.indices.contains(move.from), state.jars.indices.contains(move.to) else { return }
        putDown(quiet: true)
        hintMove = move
        hintStart = CACurrentMediaTime()
        placeHint(move)
        output?.boardFeel(.hint)
    }

    private func placeHint(_ move: BooMove) {
        let w = layout.w
        for (i, jar) in [move.from, move.to].enumerated() {
            let outline = hintOutlines[i]
            guard layout.slots.indices.contains(jar), !(i == 1 && move.from == move.to) else {
                outline.isHidden = true
                continue
            }
            let slot = layout.slots[jar]
            outline.path = JarGeometry.path(width: w, height: slot.height, inset: -w * 0.085)
            outline.position = slot.foot
            outline.isHidden = false
        }
        for dot in hintDots { dot.isHidden = move.from == move.to }
        hintHand.isHidden = false
    }

    /// A hint is on the board: another tap must not use up a second one (R01 B-021).
    var hasHint: Bool { return hintMove != nil }

    func clearHint() {
        hintMove = nil
        hintOutlines.forEach { $0.isHidden = true }
        hintDots.forEach { $0.isHidden = true }
        hintHand.isHidden = true
    }

    private func stepHint(_ move: BooMove, now: TimeInterval) {
        guard layout.slots.indices.contains(move.from), layout.slots.indices.contains(move.to) else { return }
        let p: CGFloat = isCalm ? 0.5 : (CGFloat(sin(now / 0.21)) + 1) / 2
        for outline in hintOutlines where !outline.isHidden {
            outline.alpha = 0.55 + p * 0.45
            outline.setScale(1 + p * 0.03)
        }
        let m0 = layout.mouth(move.from)
        let m1 = layout.mouth(move.to)
        if move.from == move.to {
            hintHand.position = CGPoint(x: m0.x, y: m0.y - layout.w * 0.5)
            return
        }
        let cycle: CGFloat = isCalm ? 0.55 : CGFloat((now - hintStart).truncatingRemainder(dividingBy: 1.3) / 1.3)
        let u = Ease.inOut(Ease.clamp(cycle * 1.25, 0, 1))
        let cy = min(size.height - 40, max(m0.y, m1.y) + 50)
        func point(_ i: CGFloat) -> CGPoint {
            let v = 1 - i
            return CGPoint(x: v * v * m0.x + 2 * v * i * (m0.x + m1.x) / 2 + i * i * m1.x,
                           y: v * v * m0.y + 2 * v * i * cy + i * i * m1.y)
        }
        for (k, dot) in hintDots.enumerated() {
            let i = CGFloat(k + 1) / 14
            dot.position = point(i)
            dot.alpha = 0.9 * (i < u ? 1 : 0.35)
        }
        let tip = point(u)
        hintHand.position = CGPoint(x: tip.x, y: tip.y - 4)
    }

    // MARK: VoiceOver

    /// "Jar 3 of 9. From the top: Dot, Dot, asleep, Ember. Can pour."
    func spokenText(jar j: Int) -> String {
        guard state.jars.indices.contains(j) else { return "" }
        let jar = state.jars[j]
        func name(_ color: Int) -> String {
            guard let family = GhostFamily(rawValue: color) else { return "" }
            return L("ghost.\(family.id)")
        }
        var parts = [BooPlayCopy.text("a11y.jar", "Jar {a} of {b}.", ["a": String(j + 1), "b": String(state.jars.count)])]
        if jar.done {
            parts.append(BooPlayCopy.text("a11y.free", "Free."))
        } else if jar.g.isEmpty {
            parts.append(BooPlayCopy.text("a11y.empty", "Empty."))
        } else {
            let asleep = BooPlayCopy.text("a11y.asleep", "asleep")
            let shy = BooPlayCopy.text("a11y.shy", "shy")
            let list = jar.g.reversed().map { ghost -> String in
                if ghost & BooEngine.asleep != 0 { return asleep }
                return ghost & BooEngine.shy != 0 ? "\(name(ghost & 15)) \(shy)" : name(ghost & 15)
            }
            parts.append(BooPlayCopy.text("a11y.top", "From the top: {list}.", ["list": list.joined(separator: ", ")]))
        }
        switch jar.type {
        case .normal: break
        case .lid: parts.append(BooPlayCopy.text("a11y.lid", "Pumpkin lid, ghosts can only leave."))
        case .lock: parts.append(BooPlayCopy.text("a11y.lock", "Locked until {name} is free.", ["name": name(jar.key)]))
        case .only: parts.append(BooPlayCopy.text("a11y.only", "Only {name} may move in.", ["name": name(jar.key)]))
        }
        if jar.cap > 4 { parts.append(BooPlayCopy.text("a11y.tall", "Room for five.")) }
        if selected == j {
            parts.append(BooPlayCopy.text("a11y.selected", "Picked up."))
            if BooEngine.canSwap(jar) { parts.append(BooPlayCopy.text("a11y.swap", "Tap again to swap the top two.")) }
        } else if let from = selected, BooEngine.canPour(state, from, j) {
            parts.append(BooPlayCopy.text("a11y.pour", "Can pour."))
        }
        // The guided first level: say which jar the hand points at.
        if guidedJar == j { parts.append(BooPlayCopy.text("a11y.guided", "Tap this one.")) }
        return parts.joined(separator: " ")
    }

    /// Touch rectangles of the jars in scene coordinates (y up), for the VoiceOver elements.
    var jarRects: [CGRect] {
        return layout.slots.indices.map { layout.touchRect($0) }
    }

    /// Distance from the top of the board to just below the lowest shelf (for bubbles).
    var lowestShelfFromTop: CGFloat {
        return layout.lowestShelfFromTop
    }
}
