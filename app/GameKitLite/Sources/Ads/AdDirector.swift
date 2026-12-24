import Combine
import Foundation

/// The one door between the game and ads. It collects the facts, asks AdPacer, shows the ad and remembers it.
/// Game code calls these methods and never talks to AdsManaging itself.
@MainActor
final class AdDirector: ObservableObject {
    @Published private(set) var isShowingAd = false
    @Published private(set) var isRewardedReady = false
    /// Interstitials really shown, over the whole life of the install (saved). The pass screen opens itself once
    /// after the third one (AdRules.passAutoOpenAfterInterstitials).
    @Published private(set) var interstitialsShown: Int = 0
    /// True once the pass screen has opened by itself. It never does again.
    @Published private(set) var passAutoOpened: Bool = false

    let ads: AdsManaging
    private let store: Store
    private let config: RemoteConfig
    private let save: SaveStore
    private let analytics: AnalyticsLogging

    private var history = AdHistory()
    private var backgroundedAt: Date?
    private var watchers: Set<AnyCancellable> = []
    private static let ledgerKey = "kit.ads"

    init(ads: AdsManaging, store: Store, config: RemoteConfig, save: SaveStore, analytics: AnalyticsLogging) {
        self.ads = ads
        self.store = store
        self.config = config
        self.save = save
        self.analytics = analytics
        ads.onReadinessChange = { [weak self] in self?.updateReadiness() }
        ads.onLateAd = { [weak self] kind in self?.noteLateAd(kind) }

        let ledger = save.value(AdLedger.self, key: AdDirector.ledgerKey) ?? AdLedger()
        interstitialsShown = ledger.interstitialsShown
        passAutoOpened = ledger.passAutoOpened
        // R01 B-067: the pause between ads also holds after a restart of the app.
        history = ledger.history ?? AdHistory()

        // Pass jar styles (silver, gold, opal) go back to classic as soon as the pass is not active.
        // Fires once at start with the last known value, and again whenever StoreKit changes its answer.
        store.$isPass
            .removeDuplicates()
            .sink { [weak save] isPass in
                guard let save = save else { return }
                BooPerks.passChanged(isPass: isPass, save: save)
            }
            .store(in: &watchers)
    }

    private func noteLateAd(_ kind: FullScreenAdKind) {
        let time = DayClock.now.timeIntervalSince1970
        switch kind {
        case .interstitial: history.recordInterstitial(at: time)
        case .rewarded: history.recordRewarded(at: time)
        case .appOpen: history.recordAppOpen(at: time)
        }
        saveLedger()
    }

    /// While an ad is on the screen the save already says it was shown, so closing the app during the ad does not bring
    /// the next one early (R02). `saveLedger()` after the ad writes what really happened.
    private func saveAsShown(_ kind: FullScreenAdKind) {
        guard ads.isReady(kind) else { return }
        let now = history
        let time = DayClock.now.timeIntervalSince1970
        switch kind {
        case .interstitial: history.recordInterstitial(at: time)
        case .rewarded: history.recordRewarded(at: time)
        case .appOpen: history.recordAppOpen(at: time)
        }
        saveLedger()
        history = now
    }

    private func saveLedger() {
        var ledger = AdLedger()
        ledger.interstitialsShown = interstitialsShown
        ledger.passAutoOpened = passAutoOpened
        ledger.history = history
        save.setValue(ledger, key: AdDirector.ledgerKey)
        // On disk at once: a player who closes the app right after an ad must not get the next one early (R01 B-067).
        save.flush()
    }

    private func updateReadiness() {
        isRewardedReady = ads.isReady(.rewarded)
    }

    /// GameServices passes the ad's start and end on to this.
    func setShowingAd(_ showing: Bool) {
        isShowingAd = showing
    }

    // MARK: Facts

    /// The higher of the level being played and what is already finished.
    func progressLevel(currentLevel: Int?) -> Int {
        var progress = max(currentLevel ?? 0, save.data.highestLevelFinished)
        if config.values.ads.endlessRunsCountAsLevels {
            progress = max(progress, save.data.endlessRunsFinished)
        }
        return progress
    }

    private func makeContext(currentLevel: Int?) -> AdContext {
        return AdContext(
            progressLevel: progressLevel(currentLevel: currentLevel),
            now: DayClock.now.timeIntervalSince1970,
            isPass: store.isPass,
            hasRemoveAds: store.hasRemoveAds
        )
    }

    /// Call when a level starts and on every move.
    func notePlay() {
        history.recordPlay()
    }

    // MARK: Interstitial

    /// Call at the end of a level and wait for it, then make the result buttons tappable.
    /// For an endless game over, save the run first (Economy.recordEndlessRun).
    /// Returns true if an ad was really shown.
    @discardableResult
    func levelEnded(_ trigger: AdTrigger, level: Int?) async -> Bool {
        // A level played with a tried-out jar style is won: the player's own style comes back. A lost level is played
        // again with it (R01 B-069).
        if trigger == .levelWon || trigger == .endlessGameOver {
            BooPerks.endTryOut(save: save)
        }
        let context = makeContext(currentLevel: level)
        history.clampFutureTimes(now: context.now)
        let decision = AdPacer.interstitial(
            trigger: trigger, context: context, history: history, rules: config.values.ads)
        switch decision {
        case .skip(let reason):
            analytics.log(.adSkipped(kind: FullScreenAdKind.interstitial.rawValue, reason: reason.rawValue))
            return false
        case .show:
            saveAsShown(.interstitial)
            let shown = await ads.showInterstitial()
            if shown {
                history.recordInterstitial(at: DayClock.now.timeIntervalSince1970)
                interstitialsShown += 1
                saveLedger()
                analytics.log(.adShown(kind: FullScreenAdKind.interstitial.rawValue, placement: trigger.rawValue))
            } else {
                saveLedger()
                analytics.log(.adNotReady(kind: FullScreenAdKind.interstitial.rawValue))
            }
            return shown
        }
    }

    // MARK: Boo Sort ad moments (MONETIZATION.md). Prefer the GameServices.adBreak... wrappers, which also ask consent.

    /// After the celebration of a won level (journey: its number; daily: nil), before the win panel.
    /// Returns at once if no ad is allowed or loaded. True if an ad was really shown.
    @discardableResult
    func interstitialAfterWin(level: Int?) async -> Bool {
        return await levelEnded(.levelWon, level: level)
    }

    /// "Try again" after a fail that was NOT revived. Await it, then restart the level.
    @discardableResult
    func interstitialBeforeRetry(level: Int?) async -> Bool {
        return await levelEnded(.levelFailed, level: level)
    }

    /// End of an All Night Long run (after Economy.recordEndlessRun), when the player leaves the over panel.
    @discardableResult
    func interstitialAfterEndlessRun() async -> Bool {
        return await levelEnded(.endlessGameOver, level: nil)
    }

    /// Banner on the play screen: from level 6 of progress, never with the pass or Remove Ads.
    /// The 50-point space is kept from level 1 (reservedBannerHeight / BannerSlot), so nothing moves.
    func canShowBanner(level: Int?) -> Bool {
        return showsBanner(currentLevel: level)
    }

    /// The rewarded ad itself, without the consent step. Game code should call services.watchRewarded(_:).
    func rewarded(_ placement: RewardedPlacement) async -> RewardedOutcome {
        return await watchRewarded(placement)
    }

    // MARK: The pass screen that opens by itself

    /// True once: after the third interstitial ever shown, from level 6 of progress, never for a paying player.
    /// Does not change anything; call `markPassAutoOpened()` when the screen really opens.
    func isPassAutoOpenDue(level: Int?) -> Bool {
        let rules = config.values.ads
        guard !passAutoOpened, !store.isPass, !store.hasRemoveAds else { return false }
        guard interstitialsShown >= rules.passAutoOpenAfterInterstitials else { return false }
        return progressLevel(currentLevel: level) >= rules.passAutoOpenFromLevel
    }

    func markPassAutoOpened() {
        guard !passAutoOpened else { return }
        passAutoOpened = true
        saveLedger()
    }

    /// isPassAutoOpenDue + markPassAutoOpened in one step. True means: open BooSheet.pass(from: "auto") now,
    /// over the win panel, so closing it leads back to the panel with all its buttons.
    func takePassAutoOpen(level: Int?) -> Bool {
        guard isPassAutoOpenDue(level: level) else { return false }
        markPassAutoOpened()
        return true
    }

    // MARK: Rewarded

    /// Give the reward only for `.earned`. Start it only from a button that names the reward.
    func watchRewarded(_ placement: RewardedPlacement) async -> RewardedOutcome {
        guard AdPacer.rewarded(rules: config.values.ads).shouldShow else { return .notAvailable }
        saveAsShown(.rewarded)
        let outcome = await ads.showRewarded()
        switch outcome {
        case .earned, .closedEarly:
            history.recordRewarded(at: DayClock.now.timeIntervalSince1970)
            saveLedger()
            analytics.log(.adShown(kind: FullScreenAdKind.rewarded.rawValue, placement: placement.rawValue))
            analytics.log(.rewardedFinished(placement: placement.rawValue, earned: outcome == .earned))
        case .notAvailable:
            saveLedger()
            analytics.log(.adNotReady(kind: FullScreenAdKind.rewarded.rawValue))
        }
        return outcome
    }

    func canOfferEndlessContinue(usedThisRun: Int) -> Bool {
        return AdPacer.endlessContinue(usedThisRun: usedThisRun, rules: config.values.ads).shouldShow
    }

    // MARK: App open

    func appDidEnterBackground() {
        backgroundedAt = DayClock.now
    }

    /// Call when the scene becomes active. Does nothing on a cold launch, because `backgroundedAt` is then empty.
    func appDidBecomeActive() async {
        guard let leftAt = backgroundedAt else { return }
        backgroundedAt = nil
        guard !ads.isShowingFullScreenAd else { return }
        let now = DayClock.now
        let context = makeContext(currentLevel: nil)
        history.clampFutureTimes(now: context.now)
        let decision = AdPacer.appOpen(
            awaySeconds: now.timeIntervalSince(leftAt),
            dayNumber: DayClock.dayNumber(of: now, installedAt: save.data.installedAt),
            context: context,
            history: history,
            rules: config.values.ads
        )
        if case .skip(let reason) = decision {
            // A short look at another app is no ad decision worth a line.
            if reason != .notAwayLongEnough {
                analytics.log(.adSkipped(kind: FullScreenAdKind.appOpen.rawValue, reason: reason.rawValue))
            }
            return
        }
        saveAsShown(.appOpen)
        let shown = await ads.showAppOpen()
        if shown {
            history.recordAppOpen(at: DayClock.now.timeIntervalSince1970)
            saveLedger()
            analytics.log(.adShown(kind: FullScreenAdKind.appOpen.rawValue, placement: "return"))
        } else {
            saveLedger()
            analytics.log(.adNotReady(kind: FullScreenAdKind.appOpen.rawValue))
        }
    }

    // MARK: Banner

    /// `currentLevel` nil = Daily Haunt or All Night Long: there the banner is on from the start (GAME-DESIGN.md 13).
    func showsBanner(currentLevel: Int?) -> Bool {
        var context = makeContext(currentLevel: currentLevel)
        if currentLevel == nil {
            context.progressLevel = max(context.progressLevel, config.values.ads.bannerFromLevel)
        }
        return AdPacer.banner(context: context, rules: config.values.ads).shouldShow
    }

    /// Space to keep free under the board. Read it once when the play screen opens and keep it for that level.
    func reservedBannerHeight(width: CGFloat) -> CGFloat {
        guard AdPacer.reservesBannerSpace(isPass: store.isPass, hasRemoveAds: store.hasRemoveAds) else { return 0 }
        return ads.bannerHeight(forWidth: width)
    }
}

/// What the director keeps between launches.
struct AdLedger: Codable, Equatable {
    var interstitialsShown: Int = 0
    var passAutoOpened: Bool = false
    var history: AdHistory?

    init() {}

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        interstitialsShown = try box.decodeIfPresent(Int.self, forKey: .interstitialsShown) ?? 0
        passAutoOpened = try box.decodeIfPresent(Bool.self, forKey: .passAutoOpened) ?? false
        history = try? box.decodeIfPresent(AdHistory.self, forKey: .history)
    }

    enum CodingKeys: String, CodingKey {
        case interstitialsShown, passAutoOpened, history
    }
}
