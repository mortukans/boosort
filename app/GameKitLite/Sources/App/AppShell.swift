import StoreKit
import SwiftUI

// NOT COMPILED. Boo Sort uses Game/App/BooShell.swift (routes, sheets, services.start, scene phase).
// This old example stays as a reading reference for the order of calls (ads, consent, revive, coins,
// reminder, review). Its screens would clash with nothing now, but they use kit APIs that other agents
// may change, so the whole file is switched off.
#if false

/// EXAMPLE WIRING. It shows the right order of calls for ads, consent, revive, coins, reminder and rating.
/// Replace the looks with the game's own screens from the prototype and keep the order of the calls.
///
///     AppShell(services: services, title: "Slurp!", levelCount: 300) { session, isPaused in
///         SlurpBoard(session: session, isPaused: isPaused)
///     }
struct AppShell<Board: View>: View {
    private enum Route {
        case splash, home, play(PlaySession), shop, settings
    }

    @Environment(\.scenePhase) private var scenePhase
    @State private var route: Route = .splash
    @State private var showsPaywall = false

    private let services: GameServices
    private let title: String
    private let levelCount: Int
    private let board: (PlaySession, Bool) -> Board

    init(
        services: GameServices,
        title: String,
        levelCount: Int,
        @ViewBuilder board: @escaping (PlaySession, Bool) -> Board
    ) {
        self.services = services
        self.title = title
        self.levelCount = levelCount
        self.board = board
    }

    var body: some View {
        ZStack {
            services.theme.color(.background).ignoresSafeArea()
            screen
        }
        .environment(\.theme, services.theme)
        .environmentObject(services)
        .environmentObject(services.economy)
        .environmentObject(services.store)
        .environmentObject(services.director)
        .environmentObject(services.consent)
        .environmentObject(services.save)
        .fullScreenCover(isPresented: $showsPaywall) {
            PaywallView(termsURL: services.appConfig.termsURL, privacyURL: services.appConfig.privacyURL)
                .environment(\.theme, services.theme)
                .environmentObject(services.store)
        }
        .task {
            await services.start()
        }
        .onChange(of: scenePhase) { _, newPhase in
            services.scenePhaseChanged(to: newPhase)
        }
    }

    @ViewBuilder
    private var screen: some View {
        switch route {
        case .splash:
            SplashScreen(title: title) { route = .home }
        case .home:
            HomeScreen(
                title: title,
                levelCount: levelCount,
                play: { mode in route = .play(makeSession(mode)) },
                openShop: { route = .shop },
                openSettings: { route = .settings },
                openPaywall: { openPaywall(from: "home") }
            )
        case .play(let session):
            PlayScreen(
                session: session,
                board: board,
                next: { route = .play(makeSession(session.mode)) },
                retry: { route = .play(PlaySession(mode: session.mode, level: session.level, seed: session.seed)) },
                goHome: { route = .home }
            )
            .id(ObjectIdentifier(session))
        case .shop:
            ShopScreen(openPaywall: { openPaywall(from: "shop") }, close: { route = .home })
        case .settings:
            SettingsScreen(close: { route = .home })
        }
    }

    private func openPaywall(from place: String) {
        services.analytics.log(.paywallShown(from: place))
        showsPaywall = true
    }

    private func makeSession(_ mode: GameMode) -> PlaySession {
        switch mode {
        case .journey:
            let next = min(levelCount, services.save.data.highestLevelFinished + 1)
            return PlaySession(mode: .journey, level: next, seed: UInt32(clamping: next))
        case .daily:
            return PlaySession(mode: .daily, level: 0, seed: DayClock.seed(for: Date()))
        case .endless:
            return PlaySession(mode: .endless, level: 0, seed: UInt32.random(in: 1...UInt32.max))
        }
    }
}

// MARK: - Splash

struct SplashScreen: View {
    @Environment(\.theme) private var theme
    private let title: String
    private let finished: () -> Void

    init(title: String, finished: @escaping () -> Void) {
        self.title = title
        self.finished = finished
    }

    var body: some View {
        Text(title)
            .font(theme.font(.display, size: 48))
            .foregroundStyle(theme.color(.text))
            .task {
                // Short on purpose. Never put an ad here.
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                finished()
            }
    }
}

// MARK: - Home

struct HomeScreen: View {
    @EnvironmentObject private var services: GameServices
    @EnvironmentObject private var economy: Economy
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var save: SaveStore
    @Environment(\.theme) private var theme

    private let title: String
    private let levelCount: Int
    private let play: (GameMode) -> Void
    private let openShop: () -> Void
    private let openSettings: () -> Void
    private let openPaywall: () -> Void

    init(
        title: String,
        levelCount: Int,
        play: @escaping (GameMode) -> Void,
        openShop: @escaping () -> Void,
        openSettings: @escaping () -> Void,
        openPaywall: @escaping () -> Void
    ) {
        self.title = title
        self.levelCount = levelCount
        self.play = play
        self.openShop = openShop
        self.openSettings = openSettings
        self.openPaywall = openPaywall
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text("Coins \(economy.coins)")
                Spacer()
                Button("Settings", action: openSettings).frame(minHeight: 44)
            }
            .font(theme.font(.bodyBold, size: 17))
            .foregroundStyle(theme.color(.text))

            Spacer()
            Text(title)
                .font(theme.font(.display, size: 44))
                .foregroundStyle(theme.color(.text))
            Spacer()

            Button("Level \(min(levelCount, save.data.highestLevelFinished + 1))") { tap { play(.journey) } }
            Button(economy.isDailyDone() ? "Daily done" : "Daily puzzle") { tap { play(.daily) } }
                .disabled(economy.isDailyDone())
            Button("Endless") { tap { play(.endless) } }
            if economy.isDailyGiftReady() {
                Button("Daily gift: \(economy.nextGiftCoins) coins") { tap { claimGift() } }
            }
            Button("Shop") { tap(openShop) }
            if !store.isPass {
                Button("Remove ads") { tap(openPaywall) }
            }
        }
        .buttonStyle(GlossyButtonStyle(theme: theme, height: 52))
        .padding(20)
        .onAppear {
            _ = economy.claimPassGift(isPass: store.isPass)
        }
    }

    private func claimGift() {
        guard economy.claimDailyGift() > 0 else { return }
        services.audio.play(.coin)
        // In the real screen, offer "Watch an ad for x2" here, with services.watchRewarded(.dailyGiftDouble).
    }

    private func tap(_ action: () -> Void) {
        services.audio.play(.button)
        services.haptics.tap()
        action()
    }
}

// MARK: - Play

struct PlayScreen<Board: View>: View {
    private struct EndInfo: Equatable {
        var didWin: Bool
        var stars: Int
        var coins: Int
        var score: Int
    }

    private enum Overlay: Equatable {
        case none, paused, failOffer, reminder(EndInfo), result(EndInfo)
    }

    @EnvironmentObject private var services: GameServices
    @EnvironmentObject private var director: AdDirector
    @EnvironmentObject private var economy: Economy
    @Environment(\.theme) private var theme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview

    @ObservedObject private var session: PlaySession
    @State private var overlay: Overlay = .none
    @State private var bannerHeight: CGFloat?
    @State private var isBusy = false
    @State private var didDouble = false
    @State private var note: String?

    private let board: (PlaySession, Bool) -> Board
    private let next: () -> Void
    private let retry: () -> Void
    private let goHome: () -> Void

    init(
        session: PlaySession,
        board: @escaping (PlaySession, Bool) -> Board,
        next: @escaping () -> Void,
        retry: @escaping () -> Void,
        goHome: @escaping () -> Void
    ) {
        _session = ObservedObject(wrappedValue: session)
        self.board = board
        self.next = next
        self.retry = retry
        self.goHome = goHome
    }

    /// The board stops for overlays, for ads and when the app is not in front.
    private var isBoardPaused: Bool {
        return overlay != .none || director.isShowingAd || scenePhase != .active
    }

    var body: some View {
        GeometryReader { geometry in
            // Fixed when the screen opens, so buying "Remove ads" in the middle of a level moves nothing.
            let reserved = bannerHeight ?? director.reservedBannerHeight(width: geometry.size.width)
            ZStack {
                VStack(spacing: 0) {
                    topBar
                    board(session, isBoardPaused)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    BannerSlot(level: session.journeyLevel, width: geometry.size.width, height: reserved)
                }
                if overlay != .none {
                    Color.black.opacity(0.55).ignoresSafeArea()
                    panel
                }
            }
            .onAppear {
                if geometry.size.width > 0 { bannerHeight = reserved }
            }
        }
        .onAppear(perform: begin)
        .onChange(of: session.report) { _, report in
            guard let report = report else { return }
            Task { await handle(report) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background, overlay == .none, session.report == nil {
                overlay = .paused
            }
        }
    }

    private var topBar: some View {
        HStack {
            Button("Pause") {
                if overlay == .none, session.report == nil { overlay = .paused }
            }
            .frame(minWidth: 64, minHeight: 44)
            Spacer()
            Text(session.mode == .journey ? "Level \(session.level)" : session.mode.rawValue.capitalized)
        }
        .font(theme.font(.bodyBold, size: 18))
        .foregroundStyle(theme.color(.text))
        .padding(.horizontal, 16)
    }

    // MARK: Panels

    private var panel: some View {
        VStack(spacing: 14) {
            switch overlay {
            case .none:
                EmptyView()
            case .paused:
                heading("Paused")
                Button("Continue") { overlay = .none }
                Button("Try again") { retry() }
                Button("Home") { goHome() }
            case .failOffer:
                heading("Out of luck!")
                // Say exactly what the player gets.
                Button("Watch an ad, keep playing") { Task { await revive() } }
                Button("No thanks") { Task { await finishFail() } }
            case .reminder(let info):
                heading("Want a reminder when tomorrow's puzzle is ready?")
                Button("Yes, please") {
                    Task {
                        await services.notifications.turnOn()
                        overlay = .result(info)
                    }
                }
                Button("No thanks") {
                    services.notifications.declineReminder()
                    overlay = .result(info)
                }
            case .result(let info):
                resultPanel(info)
            }
            if let note = note {
                Text(note)
                    .font(theme.font(.body, size: 15))
                    .foregroundStyle(theme.color(.text))
            }
        }
        .buttonStyle(GlossyButtonStyle(theme: theme, height: 54))
        .disabled(isBusy)
        .padding(24)
        .background(RoundedRectangle(cornerRadius: theme.radius, style: .continuous).fill(theme.color(.card)))
        .padding(24)
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(theme.font(.display, size: 28))
            .foregroundStyle(theme.color(.text))
            .multilineTextAlignment(.center)
    }

    @ViewBuilder
    private func resultPanel(_ info: EndInfo) -> some View {
        heading(info.didWin ? "Well done!" : (session.mode == .endless ? "Score \(info.score)" : "So close!"))
        if info.didWin {
            Text("\(info.stars) of 3 stars, \(info.coins) coins")
                .font(theme.font(.bodyBold, size: 18))
                .foregroundStyle(theme.color(.text))
            if info.coins > 0, !didDouble {
                Button("Watch an ad for \(info.coins) more coins") { Task { await doubleCoins(info.coins) } }
            }
            if session.mode == .journey {
                Button("Next") { next() }
            }
        } else {
            Button("Try again") {
                if session.mode == .endless { next() } else { retry() }
            }
        }
        Button("Home") { goHome() }
    }

    // MARK: Flow

    private func begin() {
        let director = services.director
        session.onMove = { [weak director] in director?.notePlay() }
        director.notePlay()
        services.haptics.prepare()
        services.analytics.log(.levelStarted(mode: session.mode.rawValue, level: session.level))
    }

    private func handle(_ report: PlaySession.Report) async {
        switch report {
        case .won(let stars, let score):
            await finishWin(stars: stars, score: score)
        case .failed:
            services.audio.play(.fail)
            services.haptics.mistake()
            if canRevive {
                services.analytics.log(.rewardedOffered(placement: revivePlacement.rawValue))
                overlay = .failOffer
            } else {
                await finishFail()
            }
        }
    }

    private var revivePlacement: RewardedPlacement {
        return session.mode == .endless ? .endlessContinue : .revive
    }

    private var canRevive: Bool {
        switch session.mode {
        case .endless: return director.canOfferEndlessContinue(usedThisRun: session.revives)
        case .journey, .daily: return services.config.values.ads.rewardedEnabled
        }
    }

    private func finishWin(stars: Int, score: Int) async {
        services.audio.play(.win)
        services.haptics.success()
        services.analytics.log(.levelWon(
            mode: session.mode.rawValue, level: session.level, stars: stars, seconds: session.secondsPlayed))

        var coins = 0
        switch session.mode {
        case .journey:
            coins = economy.recordJourneyWin(level: session.level, stars: stars)
        case .daily:
            economy.recordDailyWin()
            services.notifications.reschedule()
        case .endless:
            economy.recordEndlessRun(mode: session.mode.rawValue, score: score)
        }

        // Let the board celebrate, then the ad (if the rules allow one), then the buttons.
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        let sawAd = await director.levelEnded(.levelWon, level: session.journeyLevel)
        await services.askConsentIfDue(currentLevel: session.journeyLevel)

        let info = EndInfo(didWin: true, stars: stars, coins: coins, score: score)
        if session.mode == .daily, services.notifications.shouldOfferReminder() {
            overlay = .reminder(info)
        } else {
            overlay = .result(info)
        }
        askForReviewIfRight(stars: stars, sawAd: sawAd)
    }

    private func finishFail() async {
        guard case .some(.failed(let score)) = session.report, !isBusy else { return }
        isBusy = true
        services.analytics.log(.levelFailed(
            mode: session.mode.rawValue, level: session.level, seconds: session.secondsPlayed))
        if session.mode == .endless {
            economy.recordEndlessRun(mode: session.mode.rawValue, score: score)
        }
        await director.levelEnded(session.mode == .endless ? .endlessGameOver : .levelFailed, level: session.journeyLevel)
        await services.askConsentIfDue(currentLevel: nil)
        note = nil
        overlay = .result(EndInfo(didWin: false, stars: 0, coins: 0, score: score))
        isBusy = false
    }

    private func revive() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        switch await services.watchRewarded(revivePlacement) {
        case .earned:
            services.analytics.log(.levelRevived(mode: session.mode.rawValue, level: session.level))
            note = nil
            overlay = .none
            session.revive()
        case .closedEarly:
            note = "The ad was closed early, so there is no reward."
        case .notAvailable:
            note = "No ad is available right now."
        }
    }

    private func doubleCoins(_ amount: Int) async {
        guard !isBusy, !didDouble else { return }
        isBusy = true
        defer { isBusy = false }
        switch await services.watchRewarded(.doubleCoins) {
        case .earned:
            didDouble = true
            economy.addCoins(amount, source: "double_coins")
            services.audio.play(.coin)
            note = "You got \(amount) more coins."
        case .closedEarly:
            note = "The ad was closed early, so there is no reward."
        case .notAvailable:
            note = "No ad is available right now."
        }
    }

    private func askForReviewIfRight(stars: Int, sawAd: Bool) {
        guard session.mode == .journey else { return }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let save = services.save
        let facts = ReviewPrompt.Facts(
            didWin: true,
            stars: stars,
            level: session.level,
            dayNumber: DayClock.dayNumber(of: Date(), installedAt: save.data.installedAt),
            adWasJustShown: sawAd,
            lastAskedAt: save.data.lastReviewAskAt,
            lastAskedVersion: save.data.lastReviewVersion,
            currentVersion: version,
            now: Date()
        )
        guard ReviewPrompt.shouldAsk(facts, rules: services.config.values.review) else { return }
        save.update { data in
            data.lastReviewAskAt = Date()
            data.lastReviewVersion = version
        }
        services.analytics.log(.reviewAsked(level: session.level))
        requestReview()
    }
}

// MARK: - Shop

struct ShopScreen: View {
    @EnvironmentObject private var economy: Economy
    @EnvironmentObject private var store: Store
    @Environment(\.theme) private var theme
    @State private var note: String?

    private let openPaywall: () -> Void
    private let close: () -> Void

    init(openPaywall: @escaping () -> Void, close: @escaping () -> Void) {
        self.openPaywall = openPaywall
        self.close = close
    }

    private let packs: [ProductKind] = [.coinsSmall, .coinsMedium, .coinsLarge]

    var body: some View {
        VStack(spacing: 14) {
            Text("Coins \(economy.coins)")
                .font(theme.font(.display, size: 30))
                .foregroundStyle(theme.color(.text))
            ForEach(packs, id: \.self) { kind in
                if let product = store.products[kind] {
                    Button("\(product.displayName)  \(product.displayPrice)") { Task { await buy(kind) } }
                }
            }
            if store.products.isEmpty {
                Button("Try again") { Task { await store.loadProducts() } }
            }
            if !store.isPass {
                Button("Remove ads", action: openPaywall)
            }
            if let note = note {
                Text(note).font(theme.font(.body, size: 15)).foregroundStyle(theme.color(.text))
            }
            Spacer()
            Button("Back", action: close)
        }
        .buttonStyle(GlossyButtonStyle(theme: theme, height: 54))
        .disabled(store.isPurchasing)
        .padding(20)
    }

    private func buy(_ kind: ProductKind) async {
        switch await store.buy(kind) {
        case .success: note = "Thank you! Your coins are here."
        case .pending: note = "Your purchase is waiting for approval."
        case .cancelled: note = nil
        case .failed: note = "The purchase did not go through. You can try again."
        }
    }
}

// MARK: - Settings

struct SettingsScreen: View {
    @EnvironmentObject private var services: GameServices
    @EnvironmentObject private var save: SaveStore
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var consent: ConsentManager
    @Environment(\.theme) private var theme
    @State private var showsSubscriptions = false
    @State private var note: String?

    private let close: () -> Void

    init(close: @escaping () -> Void) {
        self.close = close
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                Toggle("Music", isOn: setting(\.musicOn))
                Toggle("Sounds", isOn: setting(\.soundOn))
                Toggle("Vibration", isOn: setting(\.hapticsOn))
                Toggle("Daily puzzle reminder", isOn: Binding(
                    get: { save.data.settings.reminderOn },
                    set: { isOn in setReminder(isOn) }
                ))

                row("Restore purchases") {
                    Task {
                        let found = await store.restore()
                        note = found ? "Your purchase is active again." : "No earlier purchase was found."
                    }
                }
                if store.isPass {
                    row("Manage subscription") { showsSubscriptions = true }
                }
                if consent.needsPrivacyRow {
                    row("Privacy choices") { Task { await consent.showPrivacyOptions() } }
                }
                if let url = services.appConfig.termsURL {
                    Link("Terms", destination: url).frame(minHeight: 44)
                }
                if let url = services.appConfig.privacyURL {
                    Link("Privacy policy", destination: url).frame(minHeight: 44)
                }
                if let note = note {
                    Text(note)
                }
                Button("Back", action: close)
                    .buttonStyle(GlossyButtonStyle(theme: theme, height: 54))
            }
            .font(theme.font(.bodyBold, size: 18))
            .foregroundStyle(theme.color(.text))
            .tint(theme.color(.accent))
            .padding(20)
        }
        .manageSubscriptionsSheet(isPresented: $showsSubscriptions)
    }

    private func row(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }

    private func setting(_ path: WritableKeyPath<GameSettings, Bool>) -> Binding<Bool> {
        return Binding(
            get: { save.data.settings[keyPath: path] },
            set: { isOn in save.update { $0.settings[keyPath: path] = isOn } }
        )
    }

    private func setReminder(_ isOn: Bool) {
        if isOn {
            Task {
                let granted = await services.notifications.turnOn()
                if !granted { note = "Allow notifications for this game in the Settings app." }
            }
        } else {
            services.notifications.turnOff()
        }
    }
}
#endif
