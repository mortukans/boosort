import Foundation

/// What happened in the ad break at the end of a level.
struct BooAdBreak: Equatable {
    /// An interstitial was really on screen.
    var adWasShown: Bool
    /// Open `BooSheet.pass(from: "auto")` now, OVER the win panel (show the panel first, then the sheet), so closing
    /// the pass leads back to the panel with all its buttons. True at most once in the life of the install.
    var opensPass: Bool
}

/// Boo Sort's ad moments in one place, in the order MONETIZATION.md asks for:
/// consent and tracking question (once, after level 3) -> interstitial (if the rules allow and one is loaded)
/// -> the panel. None of these waits for an ad that is not loaded: they return at once. Never a spinner.
///
/// Play screen, in order:
///   level start and every accepted move ..... services.director.notePlay()
///   win, after the 1.75 s celebration ........ let brk = await services.adBreakAfterWin(level: n)   (daily: nil)
///                                               show the win panel; if brk.opensPass { nav.show(.pass(from: "auto")) }
///   fail, "Try again" (not after a revive) .... await services.adBreakBeforeRetry(level: n), then restart
///   endless over, Again or Home ............... await services.adBreakAfterEndlessRun(), then go on
///   banner ................................... BannerSlot(level:width:height:) with height from
///                                               director.reservedBannerHeight(width:), read once per level;
///                                               director.canShowBanner(level:) says if it is visible
///   rewarded buttons (reward named on button) . await services.watchRewarded(.hint) etc.; give the reward only
///                                               for .earned. .notAvailable: say so and go on at once.
@MainActor
extension GameServices {

    /// Journey win: `level` is the level number. Daily Haunt: nil. Call after Economy has saved the win.
    func adBreakAfterWin(level: Int?) async -> BooAdBreak {
        await askConsentIfDue(currentLevel: level)
        let shown = await director.interstitialAfterWin(level: level)
        let opensPass = director.takePassAutoOpen(level: level)
        return BooAdBreak(adWasShown: shown, opensPass: opensPass)
    }

    /// "Try again" on the fail panel, when the player did not take the revive. Await it, then restart the level.
    @discardableResult
    func adBreakBeforeRetry(level: Int?) async -> Bool {
        await askConsentIfDue(currentLevel: level)
        return await director.interstitialBeforeRetry(level: level)
    }

    /// End of an All Night Long run. Save the run first (Economy.recordEndlessRun), then await this.
    @discardableResult
    func adBreakAfterEndlessRun() async -> Bool {
        await askConsentIfDue(currentLevel: nil)
        return await director.interstitialAfterEndlessRun()
    }

    /// No banners, interstitials or app-open ads (pass or Remove Ads). Rewarded videos stay for everybody.
    var isAdFree: Bool {
        return store.isAdFree
    }
}
