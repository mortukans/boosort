import SwiftUI

enum FullScreenAdKind: String, CaseIterable {
    case interstitial
    case rewarded
    case appOpen = "app_open"
}

/// Every place a rewarded ad may be offered. The button must always say what the player gets.
enum RewardedPlacement: String {
    case revive
    case endlessContinue = "endless_continue"
    case hint
    case booster
    case doubleCoins = "double_coins"
    case dailyGiftDouble = "daily_gift_x2"
    case skinTryOut = "skin_try_out"
}

enum RewardedOutcome {
    case earned
    /// Closed before the reward was due: give nothing.
    case closedEarly
    /// No ad could be shown: say "No ad available right now" and give nothing.
    case notAvailable
}

/// What the game needs from an ad SDK. AdMobAdsManager is the real one, MockAdsManager is for previews and tests.
/// These methods only show ads. Whether an ad is allowed is decided by AdPacer, through AdDirector.
@MainActor
protocol AdsManaging: AnyObject {
    var isShowingFullScreenAd: Bool { get }
    /// True just before a full-screen ad appears, false after it is gone. Pause the scene and the audio here.
    var onFullScreenChange: ((Bool) -> Void)? { get set }
    var onReadinessChange: (() -> Void)? { get set }

    /// Starts the SDK and loads the first ads. Only call it through ConsentManager.
    func start()
    /// False after a purchase of the pass or Remove Ads: forced ads are dropped and no longer loaded.
    func setForcedAdsAllowed(_ allowed: Bool)

    func isReady(_ kind: FullScreenAdKind) -> Bool
    /// Returns after the ad is closed. False means nothing was shown.
    func showInterstitial() async -> Bool
    func showAppOpen() async -> Bool
    func showRewarded() async -> RewardedOutcome

    /// Known before the ad loads, so the layout can keep the space free.
    func bannerHeight(forWidth width: CGFloat) -> CGFloat
    func makeBanner(width: CGFloat) -> AnyView
}
