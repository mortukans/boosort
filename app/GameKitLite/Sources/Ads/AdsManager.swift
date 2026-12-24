import SwiftUI

enum FullScreenAdKind: String, CaseIterable {
    case interstitial
    case rewarded
    case appOpen = "app_open"
}

/// Every place a rewarded ad may be offered. The button must always say what the player gets.
/// Boo Sort's nine places (MONETIZATION.md section 2):
///   jammed: 1 extra jar, play on .......... .revive          (once per level)
///   hint empty: 1 hint .................... .hint
///   extra jar empty: 1 extra jar .......... .booster  (alias .extraJar)
///   undo empty: 3 undos in this level ..... .undo
///   win panel: double coins ............... .doubleCoins     (once per win)
///   daily gift: 60 coins, not 30 .......... .dailyGiftDouble (once a day)
///   shop: 40 free coins ................... .freeCoins       (5 a day: Economy.freeCoinsLeft)
///   jar style: play one level with it ..... .skinTryOut      (one time ever)
///   candle out: 12 more moves ............. .endlessContinue (once per run: AdDirector.canOfferEndlessContinue)
enum RewardedPlacement: String {
    case revive
    case endlessContinue = "endless_continue"
    case hint
    case booster
    case undo
    case doubleCoins = "double_coins"
    case dailyGiftDouble = "daily_gift_x2"
    case freeCoins = "free_coins"
    case skinTryOut = "skin_try_out"

    /// The "extra jar empty" place has the kit name `booster`.
    static let extraJar: RewardedPlacement = .booster
}

enum RewardedOutcome: Equatable {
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
    /// An ad came after the game had gone on without it. It counts for the pause between ads (R03-19).
    var onLateAd: ((FullScreenAdKind) -> Void)? { get set }

    /// Starts the SDK and loads the first ads. Only call it through ConsentManager.
    func start()
    /// False after a purchase of the pass or Remove Ads: forced ads are dropped and no longer loaded.
    func setForcedAdsAllowed(_ allowed: Bool)
    /// Drops ads that got too old while the app was away and loads new ones.
    func refreshExpired()

    func isReady(_ kind: FullScreenAdKind) -> Bool
    /// Returns after the ad is closed. False means nothing was shown.
    func showInterstitial() async -> Bool
    func showAppOpen() async -> Bool
    func showRewarded() async -> RewardedOutcome

    /// Known before the ad loads, so the layout can keep the space free.
    func bannerHeight(forWidth width: CGFloat) -> CGFloat
    func makeBanner(width: CGFloat) -> AnyView
}

extension AdsManaging {
    func refreshExpired() {}
}
