import Combine
import Foundation

/// The one door between the game and ads. It collects the facts, asks AdPacer, shows the ad and remembers it.
/// Game code calls these methods and never talks to AdsManaging itself.
@MainActor
final class AdDirector: ObservableObject {
    @Published private(set) var isShowingAd = false
    @Published private(set) var isRewardedReady = false

    let ads: AdsManaging
    private let store: Store
    private let config: RemoteConfig
    private let save: SaveStore
    private let analytics: AnalyticsLogging

    private var history = AdHistory()
    private var backgroundedAt: Date?

    init(ads: AdsManaging, store: Store, config: RemoteConfig, save: SaveStore, analytics: AnalyticsLogging) {
        self.ads = ads
        self.store = store
        self.config = config
        self.save = save
        self.analytics = analytics
        ads.onReadinessChange = { [weak self] in self?.updateReadiness() }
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
            now: Date().timeIntervalSince1970,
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
        let context = makeContext(currentLevel: level)
        history.clampFutureTimes(now: context.now)
        let decision = AdPacer.interstitial(
            trigger: trigger, context: context, history: history, rules: config.values.ads)
        switch decision {
        case .skip(let reason):
            analytics.log(.adSkipped(kind: FullScreenAdKind.interstitial.rawValue, reason: reason.rawValue))
            return false
        case .show:
            let shown = await ads.showInterstitial()
            if shown {
                history.recordInterstitial(at: Date().timeIntervalSince1970)
                analytics.log(.adShown(kind: FullScreenAdKind.interstitial.rawValue, placement: trigger.rawValue))
            } else {
                analytics.log(.adNotReady(kind: FullScreenAdKind.interstitial.rawValue))
            }
            return shown
        }
    }

    // MARK: Rewarded

    /// Give the reward only for `.earned`. Start it only from a button that names the reward.
    func watchRewarded(_ placement: RewardedPlacement) async -> RewardedOutcome {
        guard AdPacer.rewarded(rules: config.values.ads).shouldShow else { return .notAvailable }
        let outcome = await ads.showRewarded()
        switch outcome {
        case .earned, .closedEarly:
            history.recordRewarded(at: Date().timeIntervalSince1970)
            analytics.log(.adShown(kind: FullScreenAdKind.rewarded.rawValue, placement: placement.rawValue))
            analytics.log(.rewardedFinished(placement: placement.rawValue, earned: outcome == .earned))
        case .notAvailable:
            analytics.log(.adNotReady(kind: FullScreenAdKind.rewarded.rawValue))
        }
        return outcome
    }

    func canOfferEndlessContinue(usedThisRun: Int) -> Bool {
        return AdPacer.endlessContinue(usedThisRun: usedThisRun, rules: config.values.ads).shouldShow
    }

    // MARK: App open

    func appDidEnterBackground() {
        backgroundedAt = Date()
    }

    /// Call when the scene becomes active. Does nothing on a cold launch, because `backgroundedAt` is then empty.
    func appDidBecomeActive() async {
        guard let leftAt = backgroundedAt else { return }
        backgroundedAt = nil
        guard !ads.isShowingFullScreenAd else { return }
        let now = Date()
        let context = makeContext(currentLevel: nil)
        history.clampFutureTimes(now: context.now)
        let decision = AdPacer.appOpen(
            awaySeconds: now.timeIntervalSince(leftAt),
            dayNumber: DayClock.dayNumber(of: now, installedAt: save.data.installedAt),
            context: context,
            history: history,
            rules: config.values.ads
        )
        guard decision.shouldShow else { return }
        let shown = await ads.showAppOpen()
        if shown {
            history.recordAppOpen(at: Date().timeIntervalSince1970)
            analytics.log(.adShown(kind: FullScreenAdKind.appOpen.rawValue, placement: "return"))
        } else {
            analytics.log(.adNotReady(kind: FullScreenAdKind.appOpen.rawValue))
        }
    }

    // MARK: Banner

    func showsBanner(currentLevel: Int?) -> Bool {
        return AdPacer.banner(context: makeContext(currentLevel: currentLevel), rules: config.values.ads).shouldShow
    }

    /// Space to keep free under the board. Read it once when the play screen opens and keep it for that level.
    func reservedBannerHeight(width: CGFloat) -> CGFloat {
        guard AdPacer.reservesBannerSpace(isPass: store.isPass, hasRemoveAds: store.hasRemoveAds) else { return 0 }
        return ads.bannerHeight(forWidth: width)
    }
}
