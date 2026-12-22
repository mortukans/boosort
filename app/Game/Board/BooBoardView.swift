import Combine
import SpriteKit
import SwiftUI
import UIKit

/// What the board saves next to BooProgress.openBoard, so a killed app comes back with the same jars, moves,
/// undo stack and undo count. Only journey boards are kept.
struct BooBoardSave: Codable, Equatable {
    static let key = "boosort.board"
    static let historyLimit = 60

    var level: Int
    var state: BooState
    var history: [BooState]
    var undosLeft: Int
    var usedExtraJar: Bool
    /// Finished jar -> family, for the lanterns.
    var lanterns: [Int: Int]
}

/// Connects the board with the play screen: sounds, haptics, boosters, win, stuck, revive, save, tutorial, header.
@MainActor
final class BooBoardModel: ObservableObject, BooBoardDelegate {
    @Published private(set) var scene: BooBoardScene?
    @Published private(set) var moves = 0
    @Published private(set) var undosLeft = BooRules.freeUndos
    @Published private(set) var usedExtraJar = false
    /// The hint solver is running.
    @Published private(set) var isThinking = false
    /// A short line over the board (why a move was refused, "Nothing to undo" ...). Cleared after 1.5 s.
    @Published private(set) var toast: String?
    /// The board cannot be won any more: offer to take this many moves back for free.
    @Published private(set) var stuckOffer: Int?
    /// Set when a booster ran out; the view opens "Need more?" ("hints", "jars" or "undo").
    @Published var needMore: String?
    /// Endless only: wax left on the candle, score, board number.
    @Published private(set) var wax = BooRules.waxStart
    @Published private(set) var score = 0
    @Published private(set) var boardNumber = 1
    /// Families freed on this board, and how many it has (the room shade brightens with them).
    @Published private(set) var freedOnBoard = 0
    @Published private(set) var familiesOnBoard = 1
    /// Level 1: guided step 0...5, 6 and more = done.
    @Published private(set) var coachStep = 99
    /// Goes up after every change, so the VoiceOver labels are read again.
    @Published private(set) var revision = 0

    let session: PlaySession
    private weak var services: GameServices?
    private var level: BooLevel?
    /// Endless: families freed in the whole run.
    private var familiesInRun = 0
    /// Families of this board that were already added to the album. An undo takes them out again.
    private var counted: Set<Int> = []
    /// Endless only: what each move changed, so an undo gives exactly that back.
    private var steps: [(wax: Int, score: Int, families: Int)] = []
    private var toastToken = 0

    init(session: PlaySession) {
        self.session = session
        boardNumber = max(1, session.mode == .endless ? session.level : 1)
    }

    var isEndless: Bool { return session.mode == .endless }
    var isCoaching: Bool { return coachStep < BooCoach.level1.count }

    func start(services: GameServices, size: CGSize) {
        guard scene == nil, size.width > 40, size.height > 80 else { return }
        self.services = services
        BooPlayHUD.shared.supportsTakeBack = true
        load(size: size)
    }

    private func load(size: CGSize) {
        guard let services = services, let level = makeLevel() else {
            showToast(BooPlayCopy.text("board.error", "This board could not be loaded."))
            return
        }
        self.level = level
        let progress = BooProgress.load(services)
        var restored: BooState?
        var history: [BooState] = []
        var lanterns: [Int: Int] = [:]
        undosLeft = BooRules.freeUndos
        usedExtraJar = false
        if session.mode == .journey, let open = BooProgress.openBoard(level: session.level, services) {
            restored = open.state
            if let extra = services.save.value(BooBoardSave.self, key: BooBoardSave.key),
               extra.level == session.level, extra.state == open.state {
                history = extra.history
                undosLeft = extra.undosLeft
                usedExtraJar = extra.usedExtraJar
                lanterns = extra.lanterns
            }
        }
        let styles = ["classic", "honey", "rose", "mint", "silver", "gold", "opal"]
        let style = styles.contains(progress.jarStyle) ? progress.jarStyle : "classic"
        let scene = BooBoardScene(
            size: size, level: level, restored: restored, history: history, lanterns: lanterns,
            jarStyle: style, room: BooRules.room(level: session.level, mode: session.mode))
        scene.isCalm = progress.lessMotion || UIAccessibility.isReduceMotionEnabled
        scene.showsHelper = progress.showsShapeHelper
        scene.output = self
        moves = scene.state.moves
        familiesOnBoard = max(1, level.families.count)
        freedOnBoard = scene.state.freed.count
        counted = Set(scene.state.freed)
        steps = []
        coachStep = BooCoach.isGuided(level: session.level, mode: session.mode) && restored == nil ? 0 : 99
        applyCoach(scene)
        self.scene = scene
        publishHUD()
        // The play screen resets the header when it appears, which may come after this: write it again next turn.
        Task { @MainActor [weak self] in self?.publishHUD() }
        services.haptics.prepare()
        services.feel(.candle)
        #if DEBUG
        if BooShot.has("-autoplay") { autoplay(scene) }
        #endif
    }

    #if DEBUG
    /// UI tests: plays the board to the end with the solver's moves, through the same tap() as a finger.
    private func autoplay(_ scene: BooBoardScene) {
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            for move in BooEngine.solve(scene.state).moves ?? [] {
                guard let self = self, self.scene === scene, !scene.isOver else { return }
                scene.tap(move.from)
                try? await Task.sleep(nanoseconds: 250_000_000)
                scene.tap(move.to)
                try? await Task.sleep(nanoseconds: 450_000_000)
            }
        }
    }
    #endif

    private func makeLevel() -> BooLevel? {
        switch session.mode {
        case .journey: return BooLibrary.shared.level(number: session.level)
        case .daily: return BoardFactory.dailyLevel(seed: session.seed)
        case .endless: return BoardFactory.endlessLevel(seed: session.seed, board: boardNumber)
        }
    }

    private func publishHUD() {
        let hud = BooPlayHUD.shared
        hud.moves = moves
        hud.coachStep = coachStep
        if isEndless {
            hud.score = score
            hud.wax = wax
            hud.boardNumber = boardNumber
            hud.familiesFreed = familiesInRun
        }
        revision += 1
    }

    private func applyCoach(_ scene: BooBoardScene) {
        let jar = BooCoach.guidedJar(level: session.level, step: coachStep, mode: session.mode)
        scene.guidedJar = jar
        scene.handJar = jar
    }

    private func advanceCoach() {
        guard isCoaching, let scene = scene else { return }
        coachStep += 1
        applyCoach(scene)
        BooPlayHUD.shared.coachStep = coachStep
    }

    func showToast(_ text: String) {
        toastToken += 1
        let token = toastToken
        toast = text
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard let self = self, self.toastToken == token else { return }
            self.toast = nil
        }
    }

    // MARK: Boosters

    func undo() {
        guard let scene = scene, !isCoaching else { return }
        guard !scene.history.isEmpty else {
            showToast(L("toast.undo"))
            return
        }
        guard undosLeft > 0 else {
            needMore = "undo"
            return
        }
        if takeBackOne() { undosLeft -= 1 }
        saveOpenBoard()
    }

    /// One move back without counting it (the free take-backs). Also gives back endless wax and score.
    @discardableResult
    private func takeBackOne() -> Bool {
        guard let scene = scene, scene.undo() else { return false }
        if isEndless, let step = steps.popLast() {
            wax = min(BooRules.waxMax, wax - step.wax)
            score -= step.score
            familiesInRun -= step.families
        }
        moves = scene.state.moves
        freedOnBoard = scene.state.freed.count
        uncountReturnedFamilies(freed: scene.state.freed)
        publishHUD()
        return true
    }

    /// Free take-backs: the stuck offer of the hint, the fail panel's X, revive.
    func takeBack(_ count: Int) {
        var left = count
        while left > 0, takeBackOne() { left -= 1 }
        saveOpenBoard()
    }

    /// "Need more?" paid for three undos with a video.
    func addUndos(_ count: Int) {
        undosLeft += max(0, count)
        saveOpenBoard()
    }

    private func uncountReturnedFamilies(freed: [Int]) {
        guard let services = services else { return }
        let returned = counted.filter { !freed.contains($0) }
        for color in returned {
            counted.remove(color)
            BooProgress.undoFree(family: color, services: services)
        }
    }

    /// Hint: the first move of a way to win (solver off the main thread). Nothing is spent when there is no way;
    /// then the board offers to take back exactly as many moves as needed, for free.
    func hint() {
        guard let scene = scene, let services = services, !isThinking, !scene.isOver, !isCoaching else { return }
        isThinking = true
        let state = scene.state
        let history = scene.history
        let level = session.level
        Task { @MainActor [weak self] in
            let move = await Task.detached(priority: .userInitiated) { BooEngine.hint(state) }.value
            guard let self = self else { return }
            guard let current = self.scene, current === scene, current.state == state else {
                self.isThinking = false
                return
            }
            if let move = move {
                self.isThinking = false
                let isPass = services.store.isPass
                let hasHint = services.economy.freeHintsLeft(isPass: isPass) > 0 || services.economy.count(of: Economy.hintKey) > 0
                // useHint() would spend coins when the player has no hint: never let it.
                guard hasHint, services.economy.useHint(level: level, isPass: isPass) != nil else {
                    self.needMore = "hints"
                    return
                }
                current.showHint(move)
            } else {
                let back = await Task.detached(priority: .userInitiated) {
                    BooEngine.stepsBackToWinnable(history: history)
                }.value
                self.isThinking = false
                guard current.state == state else { return }
                if back > 0 {
                    self.stuckOffer = back
                    services.feel(.panel)
                } else {
                    self.showToast(L("hint.none"))
                }
            }
        }
    }

    func acceptStuckOffer() {
        guard let back = stuckOffer else { return }
        stuckOffer = nil
        takeBack(back)
    }

    func dismissStuckOffer() {
        stuckOffer = nil
    }

    func extraJar() {
        guard let scene = scene, let services = services, !scene.isOver, !isCoaching else { return }
        guard !usedExtraJar else {
            showToast(L("toast.jarused"))
            return
        }
        guard services.economy.useBooster(BooRules.jarBooster, level: session.level) else {
            needMore = "jars"
            return
        }
        usedExtraJar = true
        scene.addJar()
        saveOpenBoard()
    }

    /// The session was revived (rewarded video or coins). Journey and daily: an extra jar, then moves back until the
    /// board can be won (main.js revive()). Endless: +12 wax, and an extra jar if the board is stuck.
    func revive() {
        guard let scene = scene else { return }
        if isEndless {
            wax = min(BooRules.waxMax, wax + BooRules.waxRevive)
            scene.resumePlay()
            if BooEngine.isStuck(scene.state) { scene.addJar() }
            publishHUD()
            return
        }
        scene.addJar()
        scene.resumePlay()
        let state = scene.state
        let history = scene.history
        isThinking = true
        Task { @MainActor [weak self] in
            let back = await Task.detached(priority: .userInitiated) {
                BooEngine.undosForRevive(current: state, history: history)
            }.value
            guard let self = self else { return }
            self.isThinking = false
            guard let current = self.scene, current === scene, current.state == state else { return }
            self.takeBack(back)
        }
    }

    /// The fail panel's X: one move back, and play goes on.
    func takeBackAfterFail() {
        takeBack(1)
        scene?.resumePlay()
        session.resume()
    }

    /// Writes the open journey board (after every move, and when the app goes to the background).
    func saveOpenBoard() {
        guard session.mode == .journey, let services = services, let scene = scene else { return }
        let keep = !scene.isOver && scene.state.moves > 0
        let state = scene.state
        let level = session.level
        BooProgress.update(services) { progress in
            progress.openBoard = keep ? BooProgress.OpenBoard(level: level, state: state) : nil
        }
        if keep {
            let save = BooBoardSave(
                level: level, state: state, history: Array(scene.history.suffix(BooBoardSave.historyLimit)),
                undosLeft: undosLeft, usedExtraJar: usedExtraJar, lanterns: scene.lanternColors)
            services.save.setValue(save, key: BooBoardSave.key)
        }
    }

    // MARK: BooBoardDelegate

    func boardDidSelect(_ jar: Int) {
        advanceCoach()
    }

    func boardDidMove(_ move: BooMove, events: [BooEvent], landing: TimeInterval) {
        session.reportMove()
        advanceCoach()
        guard let scene = scene else { return }
        moves = scene.state.moves
        freedOnBoard = scene.state.freed.count
        if isEndless {
            let waxBefore = wax
            let scoreBefore = score
            let familiesBefore = familiesInRun
            wax -= 1
            for event in events {
                if case .free = event {
                    wax = min(BooRules.waxMax, wax + BooRules.waxPerFamily)
                    familiesInRun += 1
                    score += 10 * (1 + min(5, scene.state.freed.count - 1))
                }
            }
            steps.append((wax: wax - waxBefore, score: score - scoreBefore, families: familiesInRun - familiesBefore))
            if wax <= 0, !BooEngine.isWin(scene.state) {
                scene.stopPlay()
                let finalScore = score
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: UInt64((landing + 0.9) * 1_000_000_000))
                    guard let self = self, self.scene === scene, self.wax <= 0 else { return }
                    self.session.reportFail(score: finalScore)
                }
            }
        }
        publishHUD()
        saveOpenBoard()
    }

    func boardDidFree(color: Int, freed: Int, families: Int) {
        guard let services = services, let family = GhostFamily(rawValue: color) else { return }
        if !counted.contains(color) {
            counted.insert(color)
            BooProgress.recordFree(family: color, services: services)
        }
        UIAccessibility.post(notification: .announcement, argument: L("free.toast", ["name": L("ghost.\(family.id)")]))
        revision += 1
    }

    func boardDidWin(moves: Int) {
        guard let level = level, let services = services else { return }
        UIAccessibility.post(notification: .announcement, argument: L("win.title"))
        if isEndless {
            score += 25 * boardNumber
            boardNumber += 1
            wax = min(BooRules.waxMax, wax + BooRules.waxPerBoard)
            usedExtraJar = false
            publishHUD()
            scene?.popWord(L("win.perfect").replacingOccurrences(of: "Perfect", with: "Boo-m"))
            let size = scene?.size ?? .zero
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 900_000_000)
                guard let self = self else { return }
                self.scene = nil
                self.load(size: size)
            }
            return
        }
        if session.mode == .journey {
            BooProgress.clearOpenBoard(services)
        }
        session.reportWin(stars: BooEngine.stars(moves: moves, best: level.best))
    }

    func boardIsStuck() {
        session.reportFail(score: score)
    }

    func boardRefused(_ reason: BooBoardScene.Refusal) {
        switch reason {
        case .locked(let family): showToast(L("toast.lock", ["name": familyName(family)]))
        case .lid: showToast(L("toast.lid"))
        case .crystal(let family): showToast(L("toast.only", ["name": familyName(family)]))
        case .wrongFamily: break
        }
    }

    private func familyName(_ color: Int) -> String {
        guard let family = GhostFamily(rawValue: color) else { return "" }
        return L("ghost.\(family.id)")
    }

    func boardFeel(_ event: BooFeel) {
        services?.feel(event)
    }
}

/// The board with the family counter row on top and the three boosters below. The play screen draws the header
/// above and the banner below; it also draws the room picture behind everything.
struct BooBoardView: View {
    @EnvironmentObject private var services: GameServices
    @EnvironmentObject private var economy: Economy
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var nav: BooNav
    @Environment(\.theme) private var theme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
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
            GeometryReader { geometry in
                ZStack {
                    if let scene = model.scene {
                        boardScene(scene)
                            .id(ObjectIdentifier(scene))
                            .accessibilityHidden(voiceOver)
                        if voiceOver || BooShot.isUITest {
                            jarElements(scene: scene, size: geometry.size)
                                // UI tests touch the real board under these elements.
                                .allowsHitTesting(voiceOver)
                        }
                    } else {
                        Color.clear
                    }
                    if let text = model.toast {
                        VStack {
                            BooBoardToast(text: text)
                                .padding(.top, 44)
                            Spacer()
                        }
                        .allowsHitTesting(false)
                        .transition(.opacity)
                    }
                }
                .animation(.easeOut(duration: 0.2), value: model.toast)
                .onAppear { model.start(services: services, size: geometry.size) }
                .onChange(of: geometry.size) { _, size in model.start(services: services, size: size) }
            }
            boosterBar
        }
        .background { shade.ignoresSafeArea() }
        .overlay {
            if let back = model.stuckOffer {
                BooStuckOffer(count: back, onBack: { model.acceptStuckOffer() }, onClose: { model.dismissStuckOffer() })
                    .transition(.opacity)
            }
        }
        .animation(.spring(response: 0.36, dampingFraction: 0.8), value: model.stuckOffer)
        .onChange(of: session.revives) { _, _ in model.revive() }
        .onChange(of: model.needMore) { _, what in
            guard let what = what else { return }
            model.needMore = nil
            nav.show(.needMore(what))
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { model.saveOpenBoard() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .booGrantUndos)) { note in
            let count = (note.userInfo?["count"] as? Int) ?? 3
            model.addUndos(count)
        }
        .onReceive(NotificationCenter.default.publisher(for: .booTakeBackOneMove)) { note in
            if let from = note.object as? PlaySession, from !== session { return }
            model.takeBackAfterFail()
        }
    }

    @ViewBuilder
    private func boardScene(_ scene: BooBoardScene) -> some View {
        #if DEBUG
        if BooShot.has("-legacyBoard") {
            SpriteView(scene: scene, isPaused: isPaused, options: [.allowsTransparency])
        } else {
            BooSceneView(scene: scene, isPaused: isPaused)
        }
        #else
        BooSceneView(scene: scene, isPaused: isPaused)
        #endif
    }

    // MARK: Room shade

    /// The prototype's #shade: dark at the top and the bottom, it fades from 100% to 40% as families go free (800 ms).
    private var shade: some View {
        let night = Color(red: 14 / 255, green: 6 / 255, blue: 42 / 255)
        let amount = 1 - 0.6 * Double(model.freedOnBoard) / Double(max(1, model.familiesOnBoard))
        return LinearGradient(
            stops: [
                .init(color: night.opacity(0.22), location: 0),
                .init(color: night.opacity(0.10), location: 0.35),
                .init(color: night.opacity(0.12), location: 0.7),
                .init(color: night.opacity(0.5), location: 1)
            ],
            startPoint: .top, endPoint: .bottom)
            .opacity(amount)
            .animation(.easeInOut(duration: 0.8), value: model.freedOnBoard)
            .allowsHitTesting(false)
    }

    // MARK: VoiceOver

    /// One element per jar in reading order. Double tap selects or pours.
    private func jarElements(scene: BooBoardScene, size: CGSize) -> some View {
        let rects = scene.jarRects
        return ZStack(alignment: .topLeading) {
            ForEach(0..<rects.count, id: \.self) { j in
                let rect = rects[j]
                Color.clear
                    .contentShape(Rectangle())
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: size.height - rect.midY)
                    .accessibilityElement()
                    .accessibilityLabel(Text(scene.spokenText(jar: j)))
                    .accessibilityIdentifier("jar-\(j)")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction {
                        scene.tap(j)
                        model.objectWillChange.send()
                    }
                    .accessibilitySortPriority(Double(rects.count - j))
            }
        }
        .frame(width: size.width, height: size.height)
        .id(model.revision)
    }

    // MARK: Boosters (92 pt: buttons start 11 pt down, 14 pt stay free above the banner)

    private var hintCount: Int {
        return economy.count(of: Economy.hintKey) + economy.freeHintsLeft(isPass: store.isPass)
    }

    private var jarCount: Int {
        return model.usedExtraJar ? 0 : economy.count(of: BooRules.jarBooster)
    }

    private var boosterBar: some View {
        HStack(spacing: 14) {
            BooBoosterButton(title: L("play.undo"), icon: "icon_undo", count: model.undosLeft, theme: theme) {
                services.feel(.button)
                model.undo()
            }
            BooBoosterButton(title: L("play.hint"), icon: "icon_bulb", count: hintCount, theme: theme, isBusy: model.isThinking) {
                services.feel(.button)
                model.hint()
            }
            BooBoosterButton(title: L("play.jar"), icon: "icon_jar_plus", count: jarCount, theme: theme) {
                services.feel(.button)
                model.extraJar()
            }
            .opacity(model.usedExtraJar ? 0.45 : 1)
        }
        .opacity(model.isCoaching ? 0.5 : 1)
        .allowsHitTesting(!model.isCoaching)
        .padding(.top, 11)
        .frame(maxWidth: .infinity)
        .frame(height: 92, alignment: .top)
    }
}

/// .boost of the prototype: 100 x 62, violet gradient with a 5 pt lip, the picture sticking out at the top,
/// the count in a cream badge (or a teal video badge when it is 0).
struct BooBoosterButton: View {
    let title: String
    let icon: String
    let count: Int
    let theme: Theme
    var isBusy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .bottom) {
                Text(title)
                    .font(theme.font(.bodyBold, size: 14))
                    .foregroundStyle(Color.white)
                    .shadow(color: Color(red: 45 / 255, green: 21 / 255, blue: 128 / 255), radius: 0, x: 0, y: 1)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.bottom, 5)
                    .frame(width: 100, height: 62, alignment: .bottom)
            }
            .overlay(alignment: .top) {
                Image(icon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 48, height: 48)
                    .shadow(color: Color(red: 20 / 255, green: 5 / 255, blue: 50 / 255).opacity(0.45), radius: 3, x: 0, y: 3)
                    .offset(y: -9)
                    .opacity(isBusy ? 0.5 : 1)
            }
            .overlay(alignment: .topTrailing) { badge.offset(x: 6, y: -7) }
        }
        .buttonStyle(BooBoosterStyle())
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(L("play.free", n: count)))
    }

    @ViewBuilder
    private var badge: some View {
        if count > 0 {
            Text("\(count)")
                .font(theme.font(.display, size: 15))
                .foregroundStyle(Color(red: 74 / 255, green: 31 / 255, blue: 168 / 255))
                .padding(.horizontal, 6)
                .frame(minWidth: 27, minHeight: 27)
                .background(
                    Capsule()
                        .fill(Color(red: 1, green: 246 / 255, blue: 230 / 255))
                        .shadow(color: Color(red: 181 / 255, green: 154 / 255, blue: 232 / 255), radius: 0, x: 0, y: 2)
                )
        } else {
            Image("icon_video")
                .resizable()
                .scaledToFit()
                .frame(width: 19)
                .frame(width: 27, height: 27)
                .background(
                    Capsule()
                        .fill(LinearGradient(colors: [Color(red: 166 / 255, green: 1, blue: 240 / 255),
                                                      Color(red: 38 / 255, green: 195 / 255, blue: 176 / 255)],
                                             startPoint: .top, endPoint: .bottom))
                        .shadow(color: Color(red: 10 / 255, green: 106 / 255, blue: 100 / 255), radius: 0, x: 0, y: 2)
                )
        }
    }
}

/// Pressed: down 4 pt, scale .985, 80 ms.
struct BooBoosterStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let isDown = configuration.isPressed
        return configuration.label
            .background(
                shape
                    .fill(LinearGradient(colors: [Color(red: 127 / 255, green: 92 / 255, blue: 240 / 255),
                                                  Color(red: 84 / 255, green: 50 / 255, blue: 194 / 255)],
                                         startPoint: .top, endPoint: .bottom))
                    .overlay(alignment: .top) {
                        shape.stroke(Color.white.opacity(0.45), lineWidth: 2).mask(
                            Rectangle().frame(height: 4).frame(maxHeight: .infinity, alignment: .top))
                    }
            )
            .background(
                shape.fill(Color(red: 45 / 255, green: 21 / 255, blue: 128 / 255))
                    .offset(y: isDown ? 1 : 5)
                    .shadow(color: Color(red: 8 / 255, green: 2 / 255, blue: 28 / 255).opacity(0.45), radius: 7, x: 0, y: 8)
            )
            .offset(y: isDown ? 4 : 0)
            .scaleEffect(isDown ? 0.985 : 1)
            .animation(.easeOut(duration: 0.08), value: isDown)
            .contentShape(Rectangle())
    }
}

/// The short message over the board (#toast of the prototype).
struct BooBoardToast: View {
    @Environment(\.theme) private var theme
    let text: String

    var body: some View {
        Text(text)
            .font(theme.font(.bodyBold, size: 16))
            .foregroundStyle(Color(red: 1, green: 246 / 255, blue: 230 / 255))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Capsule().fill(Color(red: 24 / 255, green: 9 / 255, blue: 68 / 255).opacity(0.88)))
            .overlay(Capsule().stroke(Color(red: 154 / 255, green: 124 / 255, blue: 247 / 255).opacity(0.6), lineWidth: 1.5))
            .padding(.horizontal, 24)
            .accessibilityAddTraits(.updatesFrequently)
    }
}

/// hint() of main.js when no way is left: "No way out from here. Take back {n} moves?" with a worried Dot.
struct BooStuckOffer: View {
    @Environment(\.theme) private var theme
    let count: Int
    let onBack: () -> Void
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Color(red: 10 / 255, green: 3 / 255, blue: 32 / 255).opacity(0.68)
                .ignoresSafeArea()
                .onTapGesture(perform: onClose)
            VStack(spacing: 14) {
                Text(L("play.hint"))
                    .font(theme.font(.display, size: 25))
                    .foregroundStyle(theme.color(.text))
                Image("ghost_dot_free_worried")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 120)
                    .accessibilityHidden(true)
                Text(count == 1 ? L("hint.stuck1") : L("hint.stuck", n: count))
                    .font(theme.font(.body, size: 17))
                    .foregroundStyle(theme.color(.text))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: onBack) {
                    Text(L("hint.back")).padding(.horizontal, 8)
                }
                .buttonStyle(GlossyButtonStyle(theme: theme, height: 58))
            }
            .padding(22)
            .frame(maxWidth: 340)
            .background(
                RoundedRectangle(cornerRadius: 34, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 106 / 255, green: 71 / 255, blue: 216 / 255),
                                                  Color(red: 45 / 255, green: 25 / 255, blue: 116 / 255)],
                                         startPoint: .top, endPoint: .bottom))
                    .overlay(RoundedRectangle(cornerRadius: 34, style: .continuous)
                        .stroke(Color(red: 154 / 255, green: 124 / 255, blue: 247 / 255), lineWidth: 3))
            )
            .overlay(alignment: .topTrailing) {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .heavy))
                        .foregroundStyle(Color.white)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(Text(L("btn.close")))
            }
            .padding(.horizontal, 20)
        }
    }
}

/// The live mini board of the "Something new" card (introCard() in main.js): two jars that show the twist.
/// It breathes and blinks but takes no touches. `twist`: sleep, lock, lid, shy, tall or only.
struct BooTwistDemoView: View {
    let twist: String
    var room = "attic"

    var body: some View {
        GeometryReader { geometry in
            BooTwistDemoScene(twist: twist, room: room, size: geometry.size)
        }
        .accessibilityHidden(true)
    }

    static func level(for twist: String) -> BooLevel {
        let jars: [BooJarSpec]
        switch twist {
        case "sleep": jars = [BooJarSpec(g: [16 + 3, 16 + 8, 5]), BooJarSpec(g: [5, 5])]
        case "lock": jars = [BooJarSpec(g: [0, 5, 8], t: "lock", k: 2), BooJarSpec(g: [2, 2, 2])]
        case "lid": jars = [BooJarSpec(g: [0, 5, 2], t: "lid"), BooJarSpec(g: [5])]
        case "shy": jars = [BooJarSpec(g: [0, 0, 5, 32]), BooJarSpec(g: [5, 5])]
        case "tall": jars = [BooJarSpec(g: [0, 0, 5, 5, 8], cap: 5), BooJarSpec(g: [8, 8, 2, 2])]
        default: jars = [BooJarSpec(g: [5, 5], t: "only", k: 5), BooJarSpec(g: [2, 0, 5])]
        }
        return BooLevel(jars: jars, best: 0)
    }
}

private struct BooTwistDemoScene: View {
    @StateObject private var holder = BooDemoHolder()
    let twist: String
    let room: String
    let size: CGSize

    var body: some View {
        Group {
            if let scene = holder.scene {
                BooSceneView(scene: scene)
            } else {
                Color.clear
            }
        }
        .onAppear {
            guard holder.scene == nil, size.width > 40, size.height > 80 else { return }
            let scene = BooBoardScene(size: size, level: BooTwistDemoView.level(for: twist), restored: nil,
                                      jarStyle: "classic", room: room, demo: true)
            scene.isCalm = UIAccessibility.isReduceMotionEnabled
            holder.scene = scene
        }
    }
}

@MainActor
private final class BooDemoHolder: ObservableObject {
    @Published var scene: BooBoardScene?
}
