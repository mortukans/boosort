import Foundation

/// Where in the game the question "may an interstitial show now?" is asked.
enum AdTrigger: String, Codable, CaseIterable {
    case levelWon
    /// The player failed and did not take the revive.
    case levelFailed
    /// The player failed and took the revive, so the level goes on.
    case levelRevived
    case endlessGameOver
    case midLevel
    case appLaunch
}

enum AdSkipReason: String, Codable, CaseIterable {
    case midLevel
    case appLaunch
    case levelContinues
    case pass
    case removeAds
    case disabledRemotely
    case goodwillLevels
    case twoInARow
    case afterRewarded
    case tooSoon
    case belowBannerLevel
    case tooEarlyInLife
    case notAwayLongEnough
    case continueLimit
}

enum AdDecision: Equatable {
    case show
    case skip(AdSkipReason)

    var shouldShow: Bool {
        return self == .show
    }
}

/// What the pacer needs to know about the player right now. Times are seconds since 1970.
struct AdContext: Equatable {
    /// How far the player is: the higher of the level just played and the highest level finished.
    /// Using progress, not the bare level number, means replaying level 2 does not bring back the ad-free start.
    var progressLevel: Int
    var now: TimeInterval
    var isPass: Bool = false
    var hasRemoveAds: Bool = false
}

/// When full-screen ads were last seen. Record an ad when it is dismissed.
struct AdHistory: Codable, Equatable {
    var lastInterstitialAt: TimeInterval?
    var lastAppOpenAt: TimeInterval?
    var lastRewardedAt: TimeInterval?
    /// False from the end of any full-screen ad until the player plays again.
    var playedSinceLastFullScreenAd: Bool = true

    var lastFullScreenAt: TimeInterval? {
        let times: [TimeInterval] = [lastInterstitialAt, lastAppOpenAt, lastRewardedAt].compactMap { $0 }
        return times.max()
    }

    mutating func recordInterstitial(at time: TimeInterval) {
        lastInterstitialAt = time
        playedSinceLastFullScreenAd = false
    }

    mutating func recordAppOpen(at time: TimeInterval) {
        lastAppOpenAt = time
        playedSinceLastFullScreenAd = false
    }

    mutating func recordRewarded(at time: TimeInterval) {
        lastRewardedAt = time
        playedSinceLastFullScreenAd = false
    }

    /// Call when a level starts and on every move. It is cheap.
    mutating func recordPlay() {
        playedSinceLastFullScreenAd = true
    }

    /// If the phone clock was set back, a stored time can lie in the future and would block ads for a long time.
    mutating func clampFutureTimes(now: TimeInterval) {
        if let time = lastInterstitialAt, time > now { lastInterstitialAt = now }
        if let time = lastAppOpenAt, time > now { lastAppOpenAt = now }
        if let time = lastRewardedAt, time > now { lastRewardedAt = now }
    }
}

/// The money rules as pure functions: no clock, no SDK, no storage. tools/adpacer.mjs is the same logic in JavaScript.
enum AdPacer {

    // MARK: Interstitial

    static func interstitial(
        trigger: AdTrigger,
        context: AdContext,
        history: AdHistory,
        rules: AdRules
    ) -> AdDecision {
        switch trigger {
        case .midLevel:
            return .skip(.midLevel)
        case .appLaunch:
            return .skip(.appLaunch)
        case .levelRevived:
            return .skip(.levelContinues)
        case .levelWon, .levelFailed, .endlessGameOver:
            break
        }
        if let reason = commonBlock(context: context, enabled: rules.interstitialsEnabled, rules: rules) {
            return .skip(reason)
        }
        if let reason = spacingBlock(context: context, history: history, rules: rules) {
            return .skip(reason)
        }
        return .show
    }

    // MARK: App open

    /// - Parameters:
    ///   - awaySeconds: time spent in the background. Pass nil on a cold launch: that never shows an ad.
    ///   - dayNumber: 1 on the install day, 2 the day after (see DayClock).
    static func appOpen(
        awaySeconds: TimeInterval?,
        dayNumber: Int,
        context: AdContext,
        history: AdHistory,
        rules: AdRules
    ) -> AdDecision {
        guard let away = awaySeconds else {
            return .skip(.appLaunch)
        }
        if let reason = commonBlock(context: context, enabled: rules.appOpenEnabled, rules: rules) {
            return .skip(reason)
        }
        if dayNumber < rules.appOpenFromDay {
            return .skip(.tooEarlyInLife)
        }
        if away < rules.appOpenAwaySeconds {
            return .skip(.notAwayLongEnough)
        }
        if let reason = spacingBlock(context: context, history: history, rules: rules) {
            return .skip(reason)
        }
        return .show
    }

    // MARK: Banner

    /// May the banner be visible on the play screen?
    static func banner(context: AdContext, rules: AdRules) -> AdDecision {
        if context.isPass { return .skip(.pass) }
        if context.hasRemoveAds { return .skip(.removeAds) }
        if !rules.bannersEnabled { return .skip(.disabledRemotely) }
        if context.progressLevel < rules.bannerFromLevel { return .skip(.belowBannerLevel) }
        return .show
    }

    /// Should the play screen keep free space for a banner? True from level 1, so nothing jumps at level 6.
    static func reservesBannerSpace(isPass: Bool, hasRemoveAds: Bool) -> Bool {
        return !isPass && !hasRemoveAds
    }

    // MARK: Rewarded

    /// Rewarded ads are the player's choice and stay available to everyone, also with the pass.
    static func rewarded(rules: AdRules) -> AdDecision {
        return rules.rewardedEnabled ? .show : .skip(.disabledRemotely)
    }

    /// The rewarded "keep going" offer in an endless run.
    static func endlessContinue(usedThisRun: Int, rules: AdRules) -> AdDecision {
        if !rules.rewardedEnabled { return .skip(.disabledRemotely) }
        if usedThisRun >= rules.endlessContinuesPerRun { return .skip(.continueLimit) }
        return .show
    }

    // MARK: Shared checks

    static func requiredGap(progressLevel: Int, rules: AdRules) -> TimeInterval {
        return progressLevel >= rules.denseFromLevel ? rules.denseMinGapSeconds : rules.minGapSeconds
    }

    private static func commonBlock(context: AdContext, enabled: Bool, rules: AdRules) -> AdSkipReason? {
        if context.isPass { return .pass }
        if context.hasRemoveAds { return .removeAds }
        if !enabled { return .disabledRemotely }
        if context.progressLevel < rules.firstAdLevel { return .goodwillLevels }
        return nil
    }

    private static func spacingBlock(context: AdContext, history: AdHistory, rules: AdRules) -> AdSkipReason? {
        if !history.playedSinceLastFullScreenAd {
            return .twoInARow
        }
        if let rewardedAt = history.lastRewardedAt,
           context.now - rewardedAt < rules.afterRewardedGapSeconds {
            return .afterRewarded
        }
        if let lastAt = history.lastFullScreenAt,
           context.now - lastAt < requiredGap(progressLevel: context.progressLevel, rules: rules) {
            return .tooSoon
        }
        return nil
    }
}
