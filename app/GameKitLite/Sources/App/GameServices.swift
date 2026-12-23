import Combine
import SwiftUI

/// Builds every service once and wires them together. Create one in the App struct and pass it to AppShell.
@MainActor
final class GameServices: ObservableObject {
    enum Mode {
        case live
        /// Mock ads, no consent windows, a throw-away save file. For previews, UI tests and store screenshots.
        case preview
    }

    let appConfig: AppConfig
    let config: RemoteConfig
    let save: SaveStore
    let analytics: AnalyticsLogging
    let economy: Economy
    let store: Store
    let director: AdDirector
    let consent: ConsentManager
    let audio: AudioManager
    let haptics: Haptics
    let notifications: Notifications
    let theme: Theme

    private let gameSounds: [SoundName]
    private var isStarted = false
    private var watchers: Set<AnyCancellable> = []

    init(mode: Mode = .live, gameSounds: [SoundName] = [], saveFolder: URL? = nil) {
        self.gameSounds = gameSounds
        let appConfig = AppConfig.load()
        let analytics: AnalyticsLogging = ConsoleAnalytics()
        let isLive = mode == .live

        let folder: URL? = isLive ? nil : saveFolder ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("preview-\(UUID().uuidString)")
        let save = SaveStore(folder: folder, usesCloud: isLive && appConfig.usesCloudSave)
        let config = RemoteConfig(hostedURL: isLive ? appConfig.remoteConfigURL : nil)
        let economy = Economy(save: save, config: config, analytics: analytics)
        let store = Store(productPrefix: appConfig.productPrefix, analytics: analytics)
        let ads: AdsManaging
        if isLive {
            ads = AdMobAdsManager(config: appConfig, analytics: analytics)
        } else {
            let mock = MockAdsManager()
            // `-noAds`: how rewarded buttons look without a video.
            mock.isAdAvailable = !ProcessInfo.processInfo.arguments.contains("-noAds")
            ads = mock
        }
        let director = AdDirector(ads: ads, store: store, config: config, save: save, analytics: analytics)
        let audio = AudioManager()
        let haptics = Haptics()

        self.appConfig = appConfig
        self.config = config
        self.save = save
        self.analytics = analytics
        self.economy = economy
        self.store = store
        self.director = director
        self.audio = audio
        self.haptics = haptics
        self.consent = ConsentManager(analytics: analytics, isEnabled: isLive, startAds: { ads.start() })
        self.notifications = Notifications(save: save, config: config, analytics: analytics)
        self.theme = Theme.load()

        ads.onFullScreenChange = { [weak director] isShowing in
            director?.setShowingAd(isShowing)
            if isShowing {
                audio.suspend()
            } else {
                audio.resume()
            }
        }

        store.onCoinPurchase = { kind, transactionID in
            let rules = config.values.economy
            let amount: Int
            switch kind {
            case .coinsSmall: amount = rules.coinPackSmall
            case .coinsMedium: amount = rules.coinPackMedium
            case .coinsLarge: amount = rules.coinPackLarge
            case .passMonthly, .passYearly, .removeAds: return true
            }
            return economy.grantPurchasedCoins(amount, transactionID: transactionID)
        }

        // Stop loading forced ads as soon as the pass or Remove Ads is active, and start again if a pass ends.
        store.$isPass.combineLatest(store.$hasRemoveAds)
            .map { isPass, hasRemoveAds in !isPass && !hasRemoveAds }
            .removeDuplicates()
            .sink { allowed in ads.setForcedAdsAllowed(allowed) }
            .store(in: &watchers)

        save.$data
            .map { $0.settings }
            .removeDuplicates()
            .sink { settings in
                audio.apply(musicOn: settings.musicOn, soundOn: settings.soundOn)
                haptics.isOn = settings.hapticsOn
            }
            .store(in: &watchers)
    }

    /// Call once when the first screen appears.
    func start() async {
        guard !isStarted else { return }
        isStarted = true
        analytics.log(.appOpened(day: DayClock.dayNumber(of: Date(), installedAt: save.data.installedAt)))
        audio.prepare(sounds: gameSounds)
        notifications.reschedule()
        store.start()
        await config.refresh()
        await consent.refreshOnLaunch()
    }

    func scenePhaseChanged(to phase: ScenePhase) {
        switch phase {
        case .active:
            if !director.isShowingAd {
                audio.resume()
            }
            Task {
                await director.appDidBecomeActive()
                await store.refreshEntitlements()
            }
        case .background:
            director.appDidEnterBackground()
            notifications.reschedule()
            audio.suspend()
            save.flush()
        case .inactive:
            break
        @unknown default:
            break
        }
    }

    /// The consent questions come once the player has finished `consentAfterLevel`, before the first ad is possible.
    func askConsentIfDue(currentLevel: Int?) async {
        guard director.progressLevel(currentLevel: currentLevel) >= config.values.consentAfterLevel else { return }
        await consent.runFlowIfNeeded()
    }

    /// Use this for every rewarded button. It asks for consent first if that has not happened yet.
    func watchRewarded(_ placement: RewardedPlacement) async -> RewardedOutcome {
        await consent.runFlowIfNeeded()
        return await director.watchRewarded(placement)
    }
}
