import Foundation

/// What happened in the ad break at the end of a level.
struct BooAdBreak: Equatable {
    /// An interstitial was really on screen.
    var adWasShown: Bool
    /// Open `BooSheet.pass(from: "auto")` OVER the win panel, after the player has seen the result, so closing the
    /// pass leads back to the panel with all its buttons. The pass screen itself notes that it was shown
    /// (`markPassAutoOpened`); if the player taps Next first, it comes after a later win.
    var opensPass: Bool
}

/// Boo Sort's ad moments in one place, in the order MONETIZATION.md asks for:
/// interstitial (if the rules allow and one is loaded) -> the panel -> consent and tracking question (once, after
/// level 3, when the player leaves the panel: R01-06). None of these waits for an ad that is not loaded: they return at once. Never a spinner.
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
        let shown = await director.interstitialAfterWin(level: level)
        let opensPass = director.isPassAutoOpenDue(level: level)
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
