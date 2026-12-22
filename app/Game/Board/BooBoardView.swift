import Combine
import SpriteKit
import SwiftUI
import UIKit

/// Connects the board with the shared shell: sounds, haptics, boosters, win, stuck, revive, save.
@MainActor
final class BooBoardModel: ObservableObject, BooBoardDelegate {
    @Published private(set) var moves = 0
    @Published private(set) var undosLeft = BooRules.freeUndos
    @Published private(set) var usedExtraJar = false
    @Published private(set) var isThinking = false
    @Published var message: String?
    /// Endless only: wax left on the candle.
    @Published private(set) var wax = BooRules.waxStart
    @Published private(set) var score = 0
    @Published private(set) var boardNumber = 1

    @Published private(set) var scene: BooBoardScene?
    private let session: PlaySession
    private weak var services: GameServices?
    private var level: BooLevel?
    /// Families of this board that were already added to the album. An undo takes them out again.
    private var counted: Set<Int> = []
    /// Endless only: what each move changed, so an undo gives exactly that back.
    private var steps: [(wax: Int, score: Int)] = []

    init(session: PlaySession) {
        self.session = session
    }

    var isEndless: Bool { return session.mode == .endless }

    func start(services: GameServices, size: CGSize) {
        guard scene == nil, size.width > 40, size.height > 80 else { return }
        self.services = services
        load(size: size)
    }

    private func load(size: CGSize) {
        guard let services = services, let level = makeLevel() else {
            message = "This board could not be loaded."
            return
        }
        self.level = level
        let progress = services.save.value(BooProgress.self, key: BooProgress.key) ?? BooProgress()
        var restored: BooState?
        if session.mode == .journey, let open = progress.openBoard, open.level == session.level {
            restored = open.state
        }
        let scene = BooBoardScene(
            size: size, level: level, restored: restored,
            jarStyle: progress.jarStyle, room: BooRules.room(level: session.level, mode: session.mode))
        scene.isCalm = progress.lessMotion || UIAccessibility.isReduceMotionEnabled
        scene.output = self
        moves = restored?.moves ?? 0
        counted = []
        steps = []
        self.scene = scene
    }

    private func makeLevel() -> BooLevel? {
        switch session.mode {
        case .journey: return BooLibrary.shared.level(number: session.level)
        case .daily: return BoardFactory.dailyLevel(seed: session.seed)
        case .endless: return BoardFactory.endlessLevel(seed: session.seed, board: boardNumber)
        }
    }

    // MARK: Boosters

    func undo() {
        guard let scene = scene else { return }
        guard undosLeft > 0 else {
            message = "Out of undos"        // PORT: open the "Need more?" panel with the rewarded offer for 3 undos.
            return
        }
        if scene.undo() {
            undosLeft -= 1
            moves = scene.state.moves
            if isEndless, let step = steps.popLast() {
                wax = min(BooRules.waxMax, wax - step.wax)
                score -= step.score
            }
            uncountReturnedFamilies(freed: scene.state.freed)
        }
    }

    private func uncountReturnedFamilies(freed: [Int]) {
        let returned = counted.filter { !freed.contains($0) }
        guard !returned.isEmpty, let services = services else { return }
        counted.subtract(returned)
        var progress = services.save.value(BooProgress.self, key: BooProgress.key) ?? BooProgress()
        for color in returned {
            guard let family = GhostFamily(rawValue: color) else { continue }
            progress.freed[family.id] = max(0, (progress.freed[family.id] ?? 0) - 1)
        }
        services.save.setValue(progress, key: BooProgress.key)
    }

    func hint() {
        guard let scene = scene, let services = services, !isThinking, !scene.isOver else { return }
        let isPass = services.store.isPass
        guard services.economy.freeHintsLeft(isPass: isPass) > 0 || services.economy.count(of: Economy.hintKey) > 0 else {
            message = "Out of hints"        // PORT: open the "Need more?" panel. Never let useHint() spend coins by itself.
            return
        }
        isThinking = true
        let state = scene.state
        Task {
            let answer = await Task.detached(priority: .userInitiated) { BooEngine.solve(state) }.value
            isThinking = false
            guard scene.state == state else { return }
            if let move = answer.moves?.first {
                _ = services.economy.useHint(level: session.level, isPass: isPass)
                scene.showHint(move)
            } else {
                // PORT: count how many undos bring the board back to a winnable state and offer them for free.
                message = "No way out from here. Take a few moves back."
            }
        }
    }

    func extraJar() {
        guard let scene = scene, let services = services, !usedExtraJar, !scene.isOver else { return }
        guard services.economy.useBooster(BooRules.jarBooster, level: session.level) else {
            message = "Out of jars"         // PORT: open the "Need more?" panel.
            return
        }
        usedExtraJar = true
        scene.addJar()
    }

    /// Called when the session was revived after a rewarded ad.
    func revive() {
        guard let scene = scene else { return }
        if isEndless { wax = min(BooRules.waxMax, wax + BooRules.waxRevive) }
        if !isEndless || BooEngine.isStuck(scene.state) { scene.addJar() }
        // PORT: if the board still cannot be won, take moves back until it can. See revive() in main.js.
        moves = scene.state.moves
    }

    /// Call when the app goes to the background.
    func saveOpenBoard() {
        guard session.mode == .journey, let services = services, let scene = scene else { return }
        var progress = services.save.value(BooProgress.self, key: BooProgress.key) ?? BooProgress()
        progress.openBoard = scene.isOver || scene.state.moves == 0
            ? nil : BooProgress.OpenBoard(level: session.level, state: scene.state)
        services.save.setValue(progress, key: BooProgress.key)
    }

    // MARK: BooBoardDelegate

    func boardDidMove(_ move: BooMove, events: [BooEvent]) {
        session.reportMove()
        guard let scene = scene else { return }
        moves = scene.state.moves
        guard isEndless else { return }
        let waxBefore = wax
        let scoreBefore = score
        wax -= 1
        for event in events {
            if case .free = event {
                wax = min(BooRules.waxMax, wax + BooRules.waxPerFamily)
                score += 10 * (1 + min(5, scene.state.freed.count - 1))
            }
        }
        steps.append((wax: wax - waxBefore, score: score - scoreBefore))
        if wax <= 0, !BooEngine.isWin(scene.state) { session.reportFail(score: score) }
    }

    func boardDidFree(color: Int, freed: Int, families: Int) {
        guard let services = services, let family = GhostFamily(rawValue: color) else { return }
        var progress = services.save.value(BooProgress.self, key: BooProgress.key) ?? BooProgress()
        progress.freed[family.id, default: 0] += 1
        counted.insert(color)
        services.save.setValue(progress, key: BooProgress.key)
    }

    func boardDidWin(moves: Int) {
        guard let level = level else { return }
        if isEndless {
            score += 25 * boardNumber
            boardNumber += 1
            wax = min(BooRules.waxMax, wax + BooRules.waxPerBoard)
            usedExtraJar = false
            let size = scene?.size ?? .zero
            scene = nil
            load(size: size)
            return
        }
        saveOpenBoard()
        session.reportWin(stars: BooEngine.stars(moves: moves, best: level.best))
    }

    func boardIsStuck() {
        session.reportFail(score: score)
    }

    func boardRefused(_ reason: BooBoardScene.Refusal) {
        switch reason {
        case .locked(let family): message = "Free \(BooRules.name(family)) to open this jar"
        case .lid: message = "Nobody can get into this jar"
        case .crystal(let family): message = "Only \(BooRules.name(family)) may move in here"
        case .wrongFamily: message = nil
        }
    }

    func boardPlay(_ sound: SoundName, volume: Float) {
        services?.audio.play(sound, volume: volume)
    }

    func boardHaptic(_ kind: BooBoardScene.Tap) {
        guard let haptics = services?.haptics else { return }
        switch kind {
        case .select: haptics.tick()
        case .light: haptics.tap()
        case .medium: haptics.thump()
        case .warning: haptics.mistake()
        }
    }
}

/// The board with its room picture and the three boosters. The shell draws the bar above and the banner below.
struct BooBoardView: View {
    @EnvironmentObject private var services: GameServices
    @EnvironmentObject private var economy: Economy
    @EnvironmentObject private var store: Store
    @Environment(\.theme) private var theme
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var session: PlaySession
    @StateObject private var model: BooBoardModel
    private let isPaused: Bool

    init(session: PlaySession, isPaused: Bool) {
        _session = ObservedObject(wrappedValue: session)
        _model = StateObject(wrappedValue: BooBoardModel(session: session))
        self.isPaused = isPaused
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(model.message ?? (model.isEndless ? "Score \(model.score), wax \(model.wax)" : "\(model.moves) moves"))
                .font(theme.font(.bodyBold, size: 15))
                .foregroundStyle(theme.color(.textSoft))
                .frame(height: 24)
            GeometryReader { geometry in
                Group {
                    if let scene = model.scene {
                        SpriteView(scene: scene, isPaused: isPaused, options: [.allowsTransparency])
                            .id(ObjectIdentifier(scene))
                    } else {
                        Color.clear
                    }
                }
                .onAppear { model.start(services: services, size: geometry.size) }
            }
            HStack(spacing: 14) {
                booster("Undo", icon: "icon_undo", count: model.undosLeft) { model.undo() }
                booster("Hint", icon: "icon_bulb", count: hintCount) { model.hint() }
                booster("Extra jar", icon: "icon_jar_plus", count: jarCount) { model.extraJar() }
                    .opacity(model.usedExtraJar ? 0.45 : 1)
            }
            .padding(.top, 11)
            .frame(height: 92, alignment: .top)   // leaves 14 pt above the banner
        }
        .background {
            Image("bg_\(BooRules.room(level: session.level, mode: session.mode))")
                .resizable()
                .scaledToFill()
                .ignoresSafeArea()
        }
        .onChange(of: session.revives) { _, _ in model.revive() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { model.saveOpenBoard() }
        }
    }

    private var hintCount: Int {
        return economy.count(of: Economy.hintKey) + economy.freeHintsLeft(isPass: store.isPass)
    }

    private var jarCount: Int {
        return model.usedExtraJar ? 0 : economy.count(of: BooRules.jarBooster)
    }

    private func booster(_ title: String, icon: String, count: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 0) {
                Image(icon).resizable().scaledToFit().frame(width: 34, height: 34)
                Text("\(title) \(count)").font(theme.font(.bodyBold, size: 14))
            }
            .frame(width: 58, height: 62)   // the button style adds 22 pt on each side
        }
        .buttonStyle(GlossyButtonStyle(theme: theme, height: 62))
        .accessibilityLabel("\(title), \(count) left")
    }
}
