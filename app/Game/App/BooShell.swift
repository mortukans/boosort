import SwiftUI

/// The screenshot hook. Launch with `-preview -shot <name>` (names: Resources/shot-list.txt).
/// BooShell opens the right route and sheet; screens that show a panel inside play (pause, win, fail,
/// endless-over, new-twist) read `BooShot.current` and open it themselves. Set it to nil once used,
/// so "Next" or "Try again" behave normally afterwards.
enum BooShot {
    static var current: String? = BooShot.argument()

    static func has(_ argument: String) -> Bool {
        return ProcessInfo.processInfo.arguments.contains(argument)
    }

    /// UI tests: every jar is an accessibility element, so a test can find it. Touches still go to the real board.
    static let isUITest = BooShot.has("-uitest")

    /// "level-101" opens that journey level.
    static func level(in shot: String) -> Int? {
        guard shot.hasPrefix("level-"), let n = Int(shot.dropFirst(6)), (1...300).contains(n) else { return nil }
        return n
    }

    /// UI tests that close and reopen the app: `-testSave` keeps one save between launches (mock ads, never the
    /// player's save), `-fresh` empties it first, `-atLevel 3` starts it with levels 1 and 2 finished.
    static func testSaveFolder() -> URL? {
        guard has("-testSave") else { return nil }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("uitest-save")
        if has("-fresh") { try? FileManager.default.removeItem(at: folder) }
        return folder
    }

    @MainActor
    static func fillTestSave(_ services: GameServices) {
        let arguments = ProcessInfo.processInfo.arguments
        guard has("-testSave"), has("-fresh"), let index = arguments.firstIndex(of: "-atLevel"),
              index + 1 < arguments.count, let level = Int(arguments[index + 1]), level > 1 else { return }
        services.save.update { data in
            data.highestLevelFinished = level - 1
            for n in 1..<level { data.stars[n] = 3 }
            data.tutorialDone = true
        }
    }

    static let all: [String] = [
        "splash", "home", "map", "play", "play-late", "new-twist", "pause", "how-to-play", "win", "fail",
        "need-more", "daily", "endless", "endless-play", "endless-over", "house", "families", "family-card",
        "gift", "shop", "pass", "settings"
    ]

    /// The word after "-shot" in the launch arguments.
    static func argument() -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-shot"), index + 1 < arguments.count else { return nil }
        let name = arguments[index + 1]
        return name.isEmpty ? nil : name
    }

    /// The number or word after a launch argument.
    static func value(after argument: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: argument), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    /// `-shot level-24 -panel win`: that panel over that level (win, fail, pause, new-twist, endless-over).
    static let panel: String? = value(after: "-panel")

    /// Where a shot starts.
    static func route(for shot: String?) -> BooRoute {
        guard let shot = shot else { return .splash }
        if let n = level(in: shot) { return .play(BooPlayRequest(mode: .journey, level: n)) }
        switch shot {
        case "splash": return .splash
        case "home", "how-to-play", "gift": return .home
        case "map": return .map
        case "play", "pause", "win", "fail", "need-more":
            return .play(BooPlayRequest(mode: .journey, level: 12))
        case "play-late": return .play(BooPlayRequest(mode: .journey, level: 230))
        case "new-twist": return .play(BooPlayRequest(mode: .journey, level: 11))
        case "daily": return .daily
        case "endless": return .endless
        case "endless-play", "endless-over": return .play(BooPlayRequest(mode: .endless, level: 8))
        case "house": return .house
        case "families", "family-card", "family-unknown": return .families
        case "shop", "pass", "need-coins": return .shop
        case "need-jars", "need-undo": return .play(BooPlayRequest(mode: .journey, level: 12))
        case "settings": return .settings
        default: return .home
        }
    }

    /// The sheet a shot opens over its route.
    static func sheet(for shot: String?) -> BooSheet? {
        guard let shot = shot else { return nil }
        switch shot {
        case "how-to-play": return .howToPlay
        case "gift": return .gift
        case "family-card": return .familyCard(7)
        case "pass": return .pass(from: "shop")
        case "need-more": return .needMore("hints")
        case "need-jars": return .needMore("jars")
        case "need-undo": return .needMore("undo")
        case "need-coins": return .needMore("coins")
        case "family-unknown": return .familyCard(11)
        default: return nil
        }
    }

    /// Believable progress for store screenshots: level 84 next, 4 of 6 rooms lit, 1240 coins, families met.
    /// Only with -preview (a throw-away save), never on a player's save.
    @MainActor
    static func fillPreviewSave(_ services: GameServices) {
        guard current != nil, ProcessInfo.processInfo.arguments.contains("-preview") else { return }
        let shot = current ?? ""
        let finished: Int
        switch shot {
        case "play-late": finished = 229
        case "new-twist": finished = 10
        case "play", "pause", "win", "fail", "need-more": finished = 30
        default: finished = value(after: "-finished").flatMap { Int($0) } ?? level(in: shot).map { $0 - 1 } ?? 83
        }
        let now = DayClock.now
        services.save.update { data in
            data.highestLevelFinished = finished
            data.coins = value(after: "-coins").flatMap { Int($0) } ?? 1240
            var stars: [Int: Int] = [:]
            if finished > 0 {
                for n in 1...finished {
                    stars[n] = (n % 7 == 0) ? 2 : 3
                }
            }
            data.stars = stars
            data.dailyStreak = 3
            data.dailyDoneKeys = [DayClock.yesterdayKey(before: now)]
            if has("-dailySolved") { data.dailyDoneKeys.append(DayClock.key(for: now)) }
            data.bestScores["endless"] = 1240
            data.tutorialDone = true
        }
        var progress = services.save.value(BooProgress.self, key: BooProgress.key) ?? BooProgress()
        let freed: [String: Int] = [
            "ember": 14, "pip": 11, "merlo": 9, "fizz": 7, "moss": 6, "dot": 8,
            "nap": 5, "rex": 6, "rosie": 4, "cocoa": 2
        ]
        progress.freed = freed
        progress.familyGifts = ["ember": 1, "pip": 1, "merlo": 1, "fizz": 1, "moss": 1, "dot": 1, "rex": 1]
        progress.houseItems = ["bed", "lamp", "pumpkins", "books", "chair", "cake"]
        progress.seenTwists = shot == "new-twist" || panel == "new-twist" ? [] : ["sleep", "lock", "lid", "shy", "tall", "only"]
        services.save.setValue(progress, key: BooProgress.key)
    }
}

/// The root view: one route on screen, one sheet over it, the services lifecycle around it.
struct BooShell: View {
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var services: GameServices
    @StateObject private var nav: BooNav
    @State private var didSetUp = false
    /// Measured once in setUp. Never read the window's safe area inside `body`: that starts a layout in the middle of
    /// the update, SwiftUI then drops the update, and the app stays on the splash screen (R02).
    @State private var topGap: CGFloat = 0

    init(services: GameServices) {
        _services = ObservedObject(wrappedValue: services)
        _nav = StateObject(wrappedValue: BooNav(start: BooShot.route(for: BooShot.current)))
    }

    var body: some View {
        ZStack {
            ShellArt.night.ignoresSafeArea()
            screen
                .transition(.opacity)
                .accessibilityHidden(nav.sheet != nil)
            sheetLayer
            if let text = nav.note {
                ShellToast(text: text)
                    .zIndex(20)
            }
        }
        // iPhone SE: no safe area at the top once the status bar is hidden. The design asks for 20 points (R01 B-042).
        .safeAreaInset(edge: .top, spacing: 0) {
            Color.clear.frame(height: topGap)
        }
        // Text follows the iOS size up to one step (SCREENS.md). More made panels taller than the screen (R01 B-007).
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .modifier(BooCalmSwitch(save: services.save))
        .animation(.easeInOut(duration: 0.2), value: nav.note)
        .animation(.easeInOut(duration: 0.22), value: nav.route)
        .animation(.spring(response: 0.38, dampingFraction: 0.72), value: nav.sheet)
        .environment(\.theme, services.theme)
        .environmentObject(nav)
        .environmentObject(services)
        .environmentObject(services.economy)
        .environmentObject(services.store)
        .environmentObject(services.director)
        .environmentObject(services.consent)
        .environmentObject(services.save)
        .onAppear(perform: setUp)
        #if DEBUG
        .onChange(of: nav.route) { _, route in BooReview.event("route \(route)") }
        .onChange(of: nav.sheet) { _, sheet in BooReview.event("sheet \(sheet?.id ?? "none")") }
        #endif
        .onChange(of: nav.sheet) { _, sheet in
            // Every panel springs in with its sound. The pass is a screen, not a panel (R01 B-060).
            if let sheet = sheet, !isFullScreen(sheet) { services.feel(.panel) }
        }
        // Not only when Home appears: it may stay open over midnight, or the pass is bought from it (R03-01).
        .onChange(of: services.today) { if nav.route != .splash { nav.payPassCoins(services) } }
        .onReceive(services.store.$isPass.removeDuplicates().dropFirst()) { isPass in
            if nav.route != .splash { nav.payPassCoins(services, isPass: isPass) }
        }
        .task {
            await services.start()
        }
        .onChange(of: scenePhase) { _, newPhase in
            services.scenePhaseChanged(to: newPhase)
        }
    }

    // MARK: Routes

    @ViewBuilder
    private var screen: some View {
        switch nav.route {
        case .splash:
            BooSplashScreen()
        case .home:
            BooHomeScreen()
        case .map:
            BooMapScreen()
        case .play(let request):
            // A new request (next level, endless board) is a fresh screen with fresh state.
            BooPlayScreen(request: request)
                .id(request)
        case .daily:
            BooDailyScreen()
        case .endless:
            BooEndlessScreen()
        case .house:
            BooHouseScreen()
        case .families:
            BooFamiliesScreen()
        case .shop:
            BooShopScreen()
        case .settings:
            BooSettingsScreen()
        }
    }

    // MARK: Sheets

    /// Panels sit on a dark scrim over the route, so closing one shows exactly what was there before.
    /// The pass is a full screen of its own.
    @ViewBuilder
    private var sheetLayer: some View {
        if let sheet = nav.sheet {
            ZStack {
                if isFullScreen(sheet) {
                    ShellArt.night.ignoresSafeArea()
                } else {
                    ShellArt.scrim
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture { }
                }
                sheetView(sheet)
                    .accessibilityAddTraits(.isModal)
                    .transition(.scale(scale: 0.86).combined(with: .opacity))
            }
            .id(sheet.id)
            .transition(.opacity)
            .zIndex(10)
        }
    }

    private func isFullScreen(_ sheet: BooSheet) -> Bool {
        if case .pass = sheet { return true }
        return false
    }

    @ViewBuilder
    private func sheetView(_ sheet: BooSheet) -> some View {
        switch sheet {
        case .howToPlay:
            BooHowToPlaySheet()
        case .familyCard(let index):
            BooFamilyCardSheet(family: index)
        case .gift:
            BooGiftSheet()
        case .pass(let from):
            BooPassScreen(from: from)
        case .needMore(let what):
            BooNeedMorePanel(what: what)
        }
    }

    // MARK: Start

    private func setUp() {
        guard !didSetUp else { return }
        didSetUp = true
        topGap = BooPhone.topGap()
        #if DEBUG
        BooReview.start()
        #endif
        BooShot.fillPreviewSave(services)
        services.notifications.title = L("reminder.push.title")
        services.notifications.body = L("reminder.push.body")
        if let sheet = BooShot.sheet(for: BooShot.current) {
            nav.show(sheet)
        }
    }
}

// MARK: - Calm mode and phone size

private struct BooCalmKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// "Less motion" in the game's Settings, or Reduce Motion in iOS (R01 B-033).
    var booIsCalm: Bool {
        get { self[BooCalmKey.self] }
        set { self[BooCalmKey.self] = newValue }
    }
}

private struct BooCalmSwitch: ViewModifier {
    @ObservedObject var save: SaveStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.environment(\.booIsCalm, reduceMotion || BooPerks.progress(save).lessMotion)
    }
}

@MainActor
enum BooPhone {
    /// iPhone SE and other phones without a notch.
    static var isShort: Bool { return UIScreen.main.bounds.height < 700 }

    /// What is missing to the design's 20 points at the top. Not for use inside a view's `body`.
    static func topGap() -> CGFloat {
        guard isShort else { return 0 }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let top: CGFloat = scenes.flatMap { $0.windows }.map { $0.safeAreaInsets.top }.max() ?? 0
        return top < 20 ? 14 : 0
    }
}
