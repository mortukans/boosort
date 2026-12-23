import StoreKit
import SwiftUI

// ─────────────────────────────────────────────────────────────────────────────
// Play screen (07, 08, 17) and its flow: twist card → board → celebration →
// interstitial (AdDirector) → win panel; fail panel with revive; endless over.
// Owner: agent B. Panels live in PanelsPlay.swift.
// ─────────────────────────────────────────────────────────────────────────────

// MARK: - Bridges to the board (agent C)

/// What the header shows that only the board knows. The board writes it (BooPlayHUD.shared.moves = ...);
/// the play screen resets it when a session starts. Every value is optional: nil hides that part of the header.
@MainActor
final class BooPlayHUD: ObservableObject {
    static let shared = BooPlayHUD()

    @Published var moves: Int?
    /// Endless only.
    @Published var score: Int?
    @Published var boardNumber: Int?
    @Published var wax: Int?
    /// Families freed in this run (endless "You freed {n} families tonight").
    @Published var familiesFreed: Int?
    /// Level 1 only: the guided tutorial step 0...5 (6 or more = done), for BooCoachOverlay.
    @Published var coachStep: Int = 0
    /// The room shade fades from 1 to 0.4 as families go free.
    @Published var shade: Double = 1
    /// The board sets this to true once it listens to `.booTakeBackOneMove`. The fail panel shows its X only then.
    var supportsTakeBack = false

    func reset() {
        moves = nil
        score = nil
        boardNumber = nil
        wax = nil
        familiesFreed = nil
        coachStep = 0
        shade = 1
    }
}

extension Notification.Name {
    /// Posted by the fail panel's X, object = the PlaySession. The board takes one move back and lets play go on.
    static let booTakeBackOneMove = Notification.Name("booTakeBackOneMove")
    /// Posted by "Need more?" for undo after a rewarded video. object = nil, userInfo["count"] = Int (3).
    static let booGrantUndos = Notification.Name("booGrantUndos")
}

/// Text with a fallback for keys that are not (yet) in strings.en.json. Listed in the report as missing keys.
enum BooPlayCopy {
    static func text(_ key: String, _ fallback: String, _ args: [String: String] = [:]) -> String {
        if BooStrings.table[key] != nil { return L(key, args) }
        var text = fallback
        for (name, value) in args {
            text = text.replacingOccurrences(of: "{\(name)}", with: value)
        }
        return text
    }

    static var noVideo: String { return text("play.novideo", "No video right now") }
    static var closedEarly: String { return text("play.closedearly", "The video was closed early, so there is no reward.") }
}

// MARK: - Panel data

struct BooWinInfo: Equatable {
    var isDaily: Bool
    var level: Int
    var stars: Int
    var moves: Int?
    var best: Int?
    var coins: Int
    var streak: Int
    var roomLine: String
    /// 0...1 for the bar to the next room.
    var roomProgress: Double
    /// Win on 3, 15, 35, 70, 120, 200 (first time): Next leads Home, where the room lights up.
    var nextGoesHome: Bool
    /// Up to three family ids for the ghosts above the panel ("ember").
    var families: [String]
}

struct BooOverInfo: Equatable {
    var score: Int
    var best: Int
    var isNewBest: Bool
    var families: Int
}

enum BooPlayOverlay: Equatable {
    case none
    case pause
    case twist(String)
    case win(BooWinInfo)
    case reminder(BooWinInfo)
    case fail
    case over(BooOverInfo)
}

// MARK: - Screen

/// 07 / 08 / 17. BooShell shows it for `.play(request)`.
struct BooPlayScreen: View {
    @EnvironmentObject var nav: BooNav
    @EnvironmentObject var services: GameServices

    private let request: BooPlayRequest
    @State private var session: PlaySession

    @MainActor
    init(request: BooPlayRequest) {
        self.request = request
        _session = State(initialValue: BooPlayScreen.makeSession(request))
    }

    var body: some View {
        BooPlayRun(
            session: session,
            director: services.director,
            economy: services.economy,
            save: services.save,
            hud: BooPlayHUD.shared,
            restart: { restart() }
        )
        .id(ObjectIdentifier(session))
        .environment(\.theme, services.theme)
        .onChange(of: request) { _, newRequest in
            // Next level: the route changes but SwiftUI may keep this view, so start a new session here.
            session = BooPlayScreen.makeSession(newRequest)
        }
    }

    @MainActor
    static func makeSession(_ request: BooPlayRequest) -> PlaySession {
        switch request.mode {
        case .journey:
            let level = min(300, max(1, request.level))
            return PlaySession(mode: .journey, level: level, seed: UInt32(clamping: level))
        case .daily:
            // One board per date, the same for everyone. request.level = day number since 2026-01-01.
            let date = BooMeta.dailyDate(dayNumber: max(0, request.level))
            return PlaySession(mode: .daily, level: max(0, request.level), seed: DayClock.seed(for: date))
        case .endless:
            return PlaySession(mode: .endless, level: max(1, request.level), seed: UInt32.random(in: 1...UInt32.max))
        }
    }

    /// Restart and "Try again": the same level from the start (endless: a new run).
    private func restart() {
        if session.mode == .journey {
            // Without this the board would restore the half-played board it saved for this level.
            BooProgress.clearOpenBoard(services)
        }
        session = BooPlayScreen.makeSession(BooPlayRequest(mode: session.mode, level: session.level))
    }

}

// MARK: - One session on screen

struct BooPlayRun: View {
    @EnvironmentObject private var nav: BooNav
    @EnvironmentObject private var services: GameServices
    @Environment(\.theme) private var theme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview

    @ObservedObject private var session: PlaySession
    @ObservedObject private var director: AdDirector
    @ObservedObject private var economy: Economy
    @ObservedObject private var save: SaveStore
    @ObservedObject private var hud: BooPlayHUD
    private let restart: () -> Void

    @State private var overlay: BooPlayOverlay = .none
    @State private var isGuarding = true
    @State private var isBusy = false
    @State private var note: String?
    @State private var didDouble = false
    @State private var bannerHeight: CGFloat?
    @State private var didBegin = false
    @State private var endlessRecorded = false
    @State private var level: BooLevel?

    @MainActor
    init(
        session: PlaySession,
        director: AdDirector,
        economy: Economy,
        save: SaveStore,
        hud: BooPlayHUD,
        restart: @escaping () -> Void
    ) {
        _session = ObservedObject(wrappedValue: session)
        _director = ObservedObject(wrappedValue: director)
        _economy = ObservedObject(wrappedValue: economy)
        _save = ObservedObject(wrappedValue: save)
        _hud = ObservedObject(wrappedValue: hud)
        self.restart = restart
    }

    /// Read once in begin(): the daily board is generated, so not on every render.
    private func loadLevel() -> BooLevel? {
        switch session.mode {
        case .journey: return BooLibrary.shared.level(number: session.level)
        case .daily: return BoardFactory.dailyLevel(seed: session.seed)
        case .endless: return nil
        }
    }

    /// The board stops for panels, ads, sheets (Need more?, pass, how to play) and the background.
    /// The 380 ms after opening only block touches (allowsHitTesting below): the jars drop in during that time.
    private var isBoardPaused: Bool {
        return overlay != .none || director.isShowingAd || scenePhase != .active || nav.sheet != nil
    }

    private var isWinShown: Bool {
        if case .win = overlay { return true }
        return false
    }

    var body: some View {
        GeometryReader { geometry in
            // Fixed when the screen opens, so buying "Remove ads" in the middle of a level moves nothing.
            let reserved: CGFloat = bannerHeight ?? director.reservedBannerHeight(width: geometry.size.width)
            ZStack {
                VStack(spacing: 0) {
                    topBar
                    if session.mode == .endless {
                        waxRow
                    }
                    BooBoardView(session: session, isPaused: isBoardPaused)
                        .environmentObject(services.economy)
                        .environmentObject(services.store)
                        .allowsHitTesting(!isGuarding && overlay == .none)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    BannerSlot(level: session.journeyLevel, width: geometry.size.width, height: reserved)
                        .environmentObject(director)
                }

                // Tutorial bubbles (levels 1–3), between the lowest shelf and the boosters (92 pt + banner).
                if session.mode == .journey, session.level <= 3, overlay == .none {
                    VStack {
                        Spacer()
                        BooCoachOverlay(level: session.level, step: hud.coachStep, moves: hud.moves ?? 0, mode: session.mode)
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 14)
                            .padding(.bottom, reserved + 92 + 8)
                    }
                    .allowsHitTesting(false)
                }

                if overlay != .none {
                    Color(red: 10 / 255, green: 3 / 255, blue: 32 / 255).opacity(0.68)
                        .ignoresSafeArea()
                        .transition(.opacity)
                    panel
                        .transition(.scale(scale: 0.86).combined(with: .opacity))
                        .zIndex(2)
                }

                if isWinShown && session.mode == .journey {
                    VStack {
                        HStack {
                            BPIconButton(systemName: nil, imageName: "icon_house", label: L("btn.home")) {
                                tap { nav.go(.home) }
                            }
                            .disabled(isBusy)
                            Spacer()
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 2)
                    .zIndex(3)
                }
            }
            .animation(.spring(response: 0.36, dampingFraction: 0.8), value: overlay)
            .onAppear {
                if geometry.size.width > 0 { bannerHeight = reserved }
            }
        }
        .background {
            Image("bg_\(BooRules.room(level: session.level, mode: session.mode))")
                .resizable()
                .scaledToFill()
                .overlay {
                    BooRoomShade()
                        .opacity(hud.shade)
                        .animation(.easeInOut(duration: 0.8), value: hud.shade)
                }
                .ignoresSafeArea()
        }
        .onAppear(perform: begin)
        #if DEBUG
        .onChange(of: overlay) { _, panel in
            BooReview.event("panel \(String(describing: panel).prefix(60))")
        }
        #endif
        .onChange(of: session.report) { _, report in
            if let report = report {
                Task { await handle(report) }
            } else if overlay == .fail || isOverShown {
                // Revived, or the board took a move back.
                overlay = .none
                startGuard()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background, overlay == .none, session.report == nil {
                overlay = .pause
            }
        }
    }

    private var isOverShown: Bool {
        if case .over = overlay { return true }
        return false
    }

    // MARK: Header (52 pt)

    private var titleText: String {
        switch session.mode {
        case .journey: return L("play.level", n: session.level)
        case .daily: return L("play.daily")
        case .endless: return L("play.endless", n: hud.boardNumber ?? session.level)
        }
    }

    private var topBar: some View {
        ZStack {
            VStack(spacing: 0) {
                Text(titleText)
                    .font(theme.font(.display, size: 22))
                    .foregroundStyle(theme.color(.text))
                    .shadow(color: Color(red: 27 / 255, green: 10 / 255, blue: 74 / 255), radius: 0, x: 0, y: 2)
                    .shadow(color: Color(red: 20 / 255, green: 8 / 255, blue: 60 / 255).opacity(0.9), radius: 7)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                subtitle
                    .shadow(color: Color(red: 20 / 255, green: 7 / 255, blue: 47 / 255), radius: 1.5, x: 0, y: 1)
            }
            .frame(maxWidth: 200)

            HStack(spacing: 8) {
                BPIconButton(systemName: nil, imageName: nil, label: L("pause.title"), drawsPause: true) {
                    tap { openPause() }
                }
                Spacer()
                if session.mode != .endless {
                    BPIconButton(systemName: "arrow.counterclockwise", imageName: nil, label: L("btn.restart")) {
                        tap { restartFromBar() }
                    }
                }
            }
        }
        .frame(height: 52)
        .padding(.horizontal, 14)
        .padding(.top, 4)
    }

    @ViewBuilder
    private var subtitle: some View {
        if session.mode == .endless {
            Text(L("play.score", n: hud.score ?? 0))
                .font(theme.font(.bodyBold, size: 15))
                .foregroundStyle(theme.color(.textSoft))
        } else if level?.isHard == true {
            Text(L("play.hard"))
                .font(theme.font(.bodyBold, size: 13))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 1)
                .background(
                    Capsule().fill(LinearGradient(
                        colors: [theme.bpColor("colors.hard.top", .pink), theme.bpColor("colors.hard.bottom", .red)],
                        startPoint: .top, endPoint: .bottom))
                )
        } else {
            Text(L("play.moves", n: hud.moves ?? 0))
                .font(theme.font(.bodyBold, size: 15))
                .foregroundStyle(theme.color(.textSoft))
        }
    }

    /// 17: wax bar under the header.
    private var waxRow: some View {
        let wax = hud.wax ?? BooRules.waxStart
        let share = min(1, max(0, CGFloat(wax) / CGFloat(BooRules.waxMax)))
        return HStack(spacing: 10) {
            Image("icon_candle")
                .resizable()
                .scaledToFit()
                .frame(width: 30, height: 36)
            GeometryReader { bar in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.black.opacity(0.35))
                    Capsule()
                        .fill(LinearGradient(colors: [Color(red: 1, green: 0.88, blue: 0.48), Color(red: 1, green: 0.6, blue: 0.12)],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(width: max(8, bar.size.width * share))
                }
            }
            .frame(height: 14)
            Text("\(wax)")
                .font(theme.font(.display, size: 17))
                .foregroundStyle(theme.color(.text))
                .frame(minWidth: 28)
        }
        .padding(.horizontal, 24)
        .frame(height: 38)
        .accessibilityLabel(L("play.candle", n: wax))
    }

    // MARK: Panels

    @ViewBuilder
    private var panel: some View {
        switch overlay {
        case .none:
            EmptyView()
        case .pause:
            BooPausePanel(
                save: save,
                showsRestart: session.mode != .endless,
                onResume: { tap { closePause() } },
                onRestart: { tap { restartFromPause() } },
                onHome: { tap { leaveToHome() } },
                onRules: { tap { nav.show(.howToPlay) } }
            )
        case .twist(let twist):
            BooTwistPanel(twist: twist) { tap { closeTwist(twist) } }
        case .win(let info):
            BooWinPanel(
                info: info,
                didDouble: didDouble,
                isBusy: isBusy,
                note: note,
                onNext: { tap { goNext(info) } },
                onDouble: { Task { await doubleCoins(info.coins) } },
                onHome: { tap { nav.go(.home) } }
            )
        case .reminder(let info):
            BooReminderPanel(
                isBusy: isBusy,
                onYes: {
                    Task {
                        isBusy = true
                        _ = await services.notifications.turnOn()
                        isBusy = false
                        overlay = .win(info)
                    }
                },
                onNo: {
                    services.notifications.declineReminder()
                    overlay = .win(info)
                }
            )
        case .fail:
            BooFailPanel(
                families: failFamilies,
                canRevive: session.revives == 0,
                showsVideo: services.config.values.ads.rewardedEnabled,
                reviveCoins: BooRules.reviveCoins,
                canTakeBack: hud.supportsTakeBack,
                isBusy: isBusy,
                note: note,
                onVideo: { Task { await reviveWithVideo() } },
                onCoins: { tap { reviveWithCoins() } },
                onRetry: { Task { await tryAgain() } },
                onTakeBack: { takeBackOneMove() }
            )
        case .over(let info):
            BooEndlessOverPanel(
                info: info,
                canContinue: director.canOfferEndlessContinue(usedThisRun: session.revives)
                    && services.config.values.ads.rewardedEnabled,
                isBusy: isBusy,
                note: note,
                onContinue: { Task { await continueEndless() } },
                onAgain: { Task { await leaveEndless(toHome: false) } },
                onHome: { Task { await leaveEndless(toHome: true) } }
            )
        }
    }

    private var failFamilies: [String] {
        let ids = (level?.families ?? []).prefix(3).compactMap { GhostFamily(rawValue: $0)?.id }
        return ids.count == 3 ? Array(ids) : ["ember", "rex", "dot"]
    }

    // MARK: Start

    private func begin() {
        guard !didBegin else { return }
        didBegin = true
        let loaded = loadLevel()
        level = loaded
        hud.reset()
        let director = services.director
        session.onMove = { [weak director] in director?.notePlay() }
        director.notePlay()
        services.haptics.prepare()
        services.analytics.log(.levelStarted(mode: session.mode.rawValue, level: session.level))
        startGuard()

        if let shot = BooShot.current, openShot(BooShot.panel ?? shot, level: loaded) {
            // Used once, so Next or Try again behave normally afterwards.
            BooShot.current = nil
            return
        }
        if let twist = pendingTwist(level: loaded) {
            overlay = .twist(twist)
            services.audio.play(.popup)
        }
    }

    /// M5: a double tap on Next, Play or Try again never moves a ghost. The board ignores touches for 380 ms.
    private func startGuard() {
        isGuarding = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 380_000_000)
            isGuarding = false
        }
    }

    /// The twist card comes before levels 11, 31, 51, 101, 151, 201, once per twist.
    private func pendingTwist(level: BooLevel?) -> String? {
        guard session.mode == .journey else { return nil }
        let fixed: [Int: String] = [11: "sleep", 31: "lock", 51: "lid", 101: "shy", 151: "tall", 201: "only"]
        guard let twist = fixed[session.level] ?? level?.intro else { return nil }
        return BooProgress.load(services).seenTwists.contains(twist) ? nil : twist
    }

    private func closeTwist(_ twist: String) {
        BooProgress.update(services) { progress in
            if !progress.seenTwists.contains(twist) { progress.seenTwists.append(twist) }
        }
        overlay = .none
        startGuard()
    }

    /// `-preview -shot <name>`: open a panel at once with believable data.
    private func openShot(_ shot: String, level: BooLevel?) -> Bool {
        switch shot {
        case "win":
            let marks = BooRules.roomLevels
            let nx = marks.firstIndex(where: { $0 > 24 }) ?? 2
            overlay = .win(BooWinInfo(
                isDaily: false, level: session.mode == .journey ? session.level : 24, stars: 3, moves: 13, best: 13,
                coins: 25, streak: 0,
                roomLine: L("win.next", ["name": L("room.\(BooRules.rooms[nx])"), "n": String(marks[nx] + 1)]),
                roomProgress: 0.45, nextGoesHome: false, families: ["ember", "dot", "merlo"]))
        case "fail":
            overlay = .fail
        case "pause":
            overlay = .pause
        case "endless-over":
            overlay = .over(BooOverInfo(score: 1240, best: 1980, isNewBest: false, families: 17))
        case "new-twist":
            overlay = .twist(pendingTwist(level: level) ?? "lock")
        default:
            return false
        }
        return true
    }

    // MARK: Report

    private func handle(_ report: PlaySession.Report) async {
        switch report {
        case .won(let stars, let score):
            if session.mode == .endless {
                await showEndlessOver(score: score)
            } else {
                await finishWin(stars: stars)
            }
        case .failed(let score):
            services.audio.play(.fail)
            services.haptics.mistake()
            if session.mode == .endless {
                await showEndlessOver(score: score)
            } else {
                if session.revives == 0, services.config.values.ads.rewardedEnabled {
                    services.analytics.log(.rewardedOffered(placement: RewardedPlacement.revive.rawValue))
                }
                note = nil
                overlay = .fail
                services.audio.play(.popup)
            }
        }
    }

    private func finishWin(stars: Int) async {
        services.audio.play(.win)
        services.haptics.success()
        services.analytics.log(.levelWon(
            mode: session.mode.rawValue, level: session.level, stars: stars, seconds: session.secondsPlayed))
        let info = recordWin(stars: stars)

        // Celebration first (1.75 s), then consent / the ad if the rules allow one, then the panel with the buttons.
        try? await Task.sleep(nanoseconds: 1_750_000_000)
        guard session.report != nil else { return }
        let adBreak = await services.adBreakAfterWin(level: session.journeyLevel)
        let sawAd = adBreak.adWasShown

        note = nil
        if session.mode == .daily, services.notifications.shouldOfferReminder() {
            overlay = .reminder(info)
        } else {
            overlay = .win(info)
        }
        services.audio.play(.popup)
        if adBreak.opensPass {
            // Over the win panel, so closing the pass lands back on the panel with all its buttons.
            nav.show(.pass(from: "auto"))
        } else {
            askForReviewIfRight(stars: stars, sawAd: sawAd)
        }
    }

    /// Saves stars, progress, daily streak and coins through BooProgress (design formulas: replay pays a third,
    /// hard +15, daily 50 + 10 per night).
    private func recordWin(stars: Int) -> BooWinInfo {
        let number = session.level
        var families: [String] = (level?.families ?? []).prefix(3).compactMap { GhostFamily(rawValue: $0)?.id }
        while families.count < 3 { families.append(["pip", "dot", "merlo"][families.count]) }

        var info = BooWinInfo(
            isDaily: session.mode == .daily,
            level: number,
            stars: stars,
            moves: hud.moves,
            best: level?.best,
            coins: 0,
            streak: 0,
            roomLine: L("win.allrooms"),
            roomProgress: 1,
            nextGoesHome: false,
            families: families
        )

        switch session.mode {
        case .journey:
            let result = BooProgress.recordWin(level: number, stars: stars, services: services)
            info.coins = result.coins
            let highest = services.save.data.highestLevelFinished
            if let room = result.newRoom, BooRules.rooms.indices.contains(room) {
                info.nextGoesHome = true
                info.roomLine = L("win.room", ["name": L("room.\(BooRules.rooms[room])")])
            } else if let room = result.nextRoom, let unlock = result.nextRoomLevel, BooRules.rooms.indices.contains(room) {
                info.roomLine = L("win.next", ["name": L("room.\(BooRules.rooms[room])"), "n": String(unlock)])
                info.roomProgress = BooRules.roomProgress(highestWon: highest)
            }
        case .daily:
            let result = BooProgress.recordDailyWin(services: services)
            info.coins = result.coins
            info.streak = result.streak
            services.notifications.reschedule()
        case .endless:
            break
        }
        return info
    }

    // MARK: Win buttons

    private func goNext(_ info: BooWinInfo) {
        guard !isBusy else { return }
        if info.isDaily || info.nextGoesHome {
            nav.go(.home)
        } else if session.level >= 300 {
            nav.go(.endless)
        } else {
            nav.replace(with: .play(BooPlayRequest(mode: .journey, level: session.level + 1)))
        }
    }

    private func doubleCoins(_ amount: Int) async {
        guard !isBusy, !didDouble, amount > 0 else { return }
        isBusy = true
        defer { isBusy = false }
        switch await services.watchRewarded(.doubleCoins) {
        case .earned:
            didDouble = true
            economy.addCoins(amount, source: "double_coins")
            services.audio.play(.coin)
            note = nil
        case .closedEarly:
            note = BooPlayCopy.closedEarly
        case .notAvailable:
            note = BooPlayCopy.noVideo
        }
    }

    // MARK: Fail buttons

    private func reviveWithVideo() async {
        guard !isBusy, session.revives == 0 else { return }
        isBusy = true
        defer { isBusy = false }
        switch await services.watchRewarded(.revive) {
        case .earned:
            revived()
        case .closedEarly:
            note = BooPlayCopy.closedEarly
        case .notAvailable:
            note = BooPlayCopy.noVideo
        }
    }

    private func reviveWithCoins() {
        guard !isBusy, session.revives == 0 else { return }
        if economy.spendCoins(BooRules.reviveCoins, item: "revive") {
            revived()
        } else {
            // The fail panel stays under the sheet, so closing "Need more?" lands back here.
            nav.show(.needMore("coins"))
        }
    }

    private func revived() {
        services.analytics.log(.levelRevived(mode: session.mode.rawValue, level: session.level))
        note = nil
        overlay = .none
        session.revive()
        startGuard()
    }

    /// The fail panel's X. Needs the board (see BooPlayHUD.supportsTakeBack).
    private func takeBackOneMove() {
        guard !isBusy else { return }
        NotificationCenter.default.post(name: .booTakeBackOneMove, object: session)
    }

    /// "Try again" after a fail that was not revived: interstitial by the same rules, then the level starts again.
    private func tryAgain() async {
        guard !isBusy else { return }
        isBusy = true
        services.analytics.log(.levelFailed(
            mode: session.mode.rawValue, level: session.level, seconds: session.secondsPlayed))
        await services.adBreakBeforeRetry(level: session.journeyLevel)
        isBusy = false
        restart()
    }

    // MARK: Endless

    private func showEndlessOver(score: Int) async {
        let best = BooProgress.endlessBest(services)
        let info = BooOverInfo(
            score: score,
            best: max(best, score),
            isNewBest: score > best,
            families: hud.familiesFreed ?? 0
        )
        if director.canOfferEndlessContinue(usedThisRun: session.revives) {
            services.analytics.log(.rewardedOffered(placement: RewardedPlacement.endlessContinue.rawValue))
        }
        note = nil
        overlay = .over(info)
        services.audio.play(.popup)
    }

    private func continueEndless() async {
        guard !isBusy, director.canOfferEndlessContinue(usedThisRun: session.revives) else { return }
        isBusy = true
        defer { isBusy = false }
        switch await services.watchRewarded(.endlessContinue) {
        case .earned:
            revived()
        case .closedEarly:
            note = BooPlayCopy.closedEarly
        case .notAvailable:
            note = BooPlayCopy.noVideo
        }
    }

    /// Saves the run first (AdDirector asks for that), then the interstitial, then a new run or Home.
    private func leaveEndless(toHome: Bool) async {
        guard !isBusy else { return }
        isBusy = true
        recordEndlessRun()
        services.analytics.log(.levelFailed(
            mode: session.mode.rawValue, level: session.level, seconds: session.secondsPlayed))
        await services.adBreakAfterEndlessRun()
        isBusy = false
        if toHome {
            nav.go(.home)
        } else {
            restart()
        }
    }

    private func recordEndlessRun() {
        guard session.mode == .endless, !endlessRecorded else { return }
        endlessRecorded = true
        var score = hud.score ?? 0
        if case .some(.failed(let reported)) = session.report { score = reported }
        BooProgress.recordEndless(score: score, services: services)
    }

    // MARK: Pause

    private func openPause() {
        guard overlay == .none, session.report == nil else { return }
        overlay = .pause
        services.audio.play(.popup)
    }

    private func closePause() {
        overlay = .none
        startGuard()
    }

    private func restartFromBar() {
        guard overlay == .none, session.mode != .endless else { return }
        restart()
    }

    private func restartFromPause() {
        guard session.mode != .endless else { return }
        restart()
    }

    /// Leaving All Night Long through Pause keeps the best score.
    private func leaveToHome() {
        if session.mode == .endless, session.report == nil, (hud.score ?? 0) > 0 {
            recordEndlessRun()
        }
        nav.go(.home)
    }

    // MARK: Review

    private func askForReviewIfRight(stars: Int, sawAd: Bool) {
        guard session.mode == .journey else { return }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let store = services.save
        let facts = ReviewPrompt.Facts(
            didWin: true,
            stars: stars,
            level: session.level,
            dayNumber: DayClock.dayNumber(of: Date(), installedAt: store.data.installedAt),
            adWasJustShown: sawAd,
            lastAskedAt: store.data.lastReviewAskAt,
            lastAskedVersion: store.data.lastReviewVersion,
            currentVersion: version,
            now: Date()
        )
        guard ReviewPrompt.shouldAsk(facts, rules: services.config.values.review) else { return }
        store.update { data in
            data.lastReviewAskAt = Date()
            data.lastReviewVersion = version
        }
        services.analytics.log(.reviewAsked(level: session.level))
        requestReview()
    }

    private func tap(_ action: () -> Void) {
        services.audio.play(.button)
        services.haptics.tap()
        action()
    }
}
