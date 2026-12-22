import XCTest

/// The money rules of STANDARD.md, one test per rule, plus the 60 shared cases in adpacer_cases.json,
/// which tools/crosscheck.mjs also runs against the JavaScript version.
final class AdPacerTests: XCTestCase {
    private let now: TimeInterval = 1_000_000
    private let rules = AdRules()

    private func context(_ level: Int, pass: Bool = false, removeAds: Bool = false) -> AdContext {
        return AdContext(progressLevel: level, now: now, isPass: pass, hasRemoveAds: removeAds)
    }

    private func decide(
        _ trigger: AdTrigger,
        level: Int,
        history: AdHistory = AdHistory(),
        pass: Bool = false,
        removeAds: Bool = false,
        rules: AdRules? = nil
    ) -> AdDecision {
        return AdPacer.interstitial(
            trigger: trigger,
            context: context(level, pass: pass, removeAds: removeAds),
            history: history,
            rules: rules ?? self.rules
        )
    }

    private func interstitialSeen(_ secondsAgo: TimeInterval) -> AdHistory {
        var history = AdHistory()
        history.recordInterstitial(at: now - secondsAgo)
        history.recordPlay()
        return history
    }

    func testNoAdsBeforeLevel4() {
        XCTAssertEqual(decide(.levelWon, level: 3), .skip(.goodwillLevels))
        XCTAssertEqual(decide(.levelFailed, level: 3), .skip(.goodwillLevels))
        XCTAssertEqual(decide(.levelWon, level: 4), .show)
    }

    func testSixtySecondGapUntilLevel14() {
        XCTAssertEqual(decide(.levelWon, level: 14, history: interstitialSeen(59)), .skip(.tooSoon))
        XCTAssertEqual(decide(.levelWon, level: 14, history: interstitialSeen(60)), .show)
    }

    func testFortySecondGapFromLevel15() {
        XCTAssertEqual(decide(.levelWon, level: 15, history: interstitialSeen(39)), .skip(.tooSoon))
        XCTAssertEqual(decide(.levelWon, level: 15, history: interstitialSeen(40)), .show)
    }

    func testFailShowsAnAdOnlyWithoutRevive() {
        XCTAssertEqual(decide(.levelFailed, level: 10), .show)
        XCTAssertEqual(decide(.levelRevived, level: 10), .skip(.levelContinues))
    }

    func testNeverMidLevelOrOnLaunch() {
        XCTAssertEqual(decide(.midLevel, level: 100), .skip(.midLevel))
        XCTAssertEqual(decide(.appLaunch, level: 100), .skip(.appLaunch))
    }

    func testNeverTwoInARow() {
        var history = AdHistory()
        history.recordInterstitial(at: now - 500)
        XCTAssertEqual(decide(.levelWon, level: 30, history: history), .skip(.twoInARow))
        history.recordPlay()
        XCTAssertEqual(decide(.levelWon, level: 30, history: history), .show)
    }

    func testNoInterstitialForSixtySecondsAfterRewarded() {
        var history = AdHistory()
        history.recordRewarded(at: now - 59)
        history.recordPlay()
        XCTAssertEqual(decide(.levelWon, level: 30, history: history), .skip(.afterRewarded))
        history.lastRewardedAt = now - 60
        XCTAssertEqual(decide(.levelWon, level: 30, history: history), .show)
    }

    func testEndlessOnlyAtGameOverWithOneContinue() {
        XCTAssertEqual(decide(.endlessGameOver, level: 10), .show)
        XCTAssertEqual(AdPacer.endlessContinue(usedThisRun: 0, rules: rules), .show)
        XCTAssertEqual(AdPacer.endlessContinue(usedThisRun: 1, rules: rules), .skip(.continueLimit))
    }

    func testBannerFromLevel6AndSpaceFromTheStart() {
        XCTAssertEqual(AdPacer.banner(context: context(5), rules: rules), .skip(.belowBannerLevel))
        XCTAssertEqual(AdPacer.banner(context: context(6), rules: rules), .show)
        XCTAssertTrue(AdPacer.reservesBannerSpace(isPass: false, hasRemoveAds: false))
        XCTAssertFalse(AdPacer.reservesBannerSpace(isPass: true, hasRemoveAds: false))
    }

    func testAppOpenAfterFourHoursFromDay2() {
        func open(_ away: TimeInterval?, day: Int) -> AdDecision {
            return AdPacer.appOpen(
                awaySeconds: away, dayNumber: day, context: context(10), history: AdHistory(), rules: rules)
        }
        XCTAssertEqual(open(nil, day: 9), .skip(.appLaunch))
        XCTAssertEqual(open(14_400, day: 1), .skip(.tooEarlyInLife))
        XCTAssertEqual(open(14_399, day: 2), .skip(.notAwayLongEnough))
        XCTAssertEqual(open(14_400, day: 2), .show)
    }

    func testPassAndRemoveAdsStopForcedAdsOnly() {
        XCTAssertEqual(decide(.levelWon, level: 50, pass: true), .skip(.pass))
        XCTAssertEqual(decide(.levelWon, level: 50, removeAds: true), .skip(.removeAds))
        XCTAssertEqual(AdPacer.banner(context: context(50, removeAds: true), rules: rules), .skip(.removeAds))
        XCTAssertEqual(AdPacer.rewarded(rules: rules), .show)
    }

    func testRemoteValuesAreUsedAndGuarded() {
        var changed = AdRules()
        changed.minGapSeconds = 90
        XCTAssertEqual(decide(.levelWon, level: 8, history: interstitialSeen(80), rules: changed), .skip(.tooSoon))
        changed.minGapSeconds = 0
        changed.firstAdLevel = 0
        XCTAssertEqual(changed.sanitised().minGapSeconds, 30)
        XCTAssertEqual(changed.sanitised().firstAdLevel, 2)
    }

    func testClockSetBackDoesNotBlockAdsForLong() {
        var history = AdHistory()
        history.recordInterstitial(at: now + 9_000)
        history.recordPlay()
        history.clampFutureTimes(now: now)
        XCTAssertEqual(history.lastInterstitialAt, now)
    }

    // MARK: Shared cases

    private struct CaseFile: Decodable {
        let cases: [Case]
    }

    private struct Case: Decodable {
        let rule: String
        let kind: String
        let expect: String
        let trigger: String?
        let level: Int?
        let now: Double?
        let lastInterstitialAgo: Double?
        let lastAppOpenAgo: Double?
        let lastRewardedAgo: Double?
        let played: Bool?
        let isPass: Bool?
        let hasRemoveAds: Bool?
        let away: Double?
        let day: Int?
        let used: Int?
        let rules: Overrides?
    }

    private struct Overrides: Decodable {
        let interstitialsEnabled: Bool?
        let bannersEnabled: Bool?
        let appOpenEnabled: Bool?
        let rewardedEnabled: Bool?
        let firstAdLevel: Int?
        let minGapSeconds: Double?
        let denseMinGapSeconds: Double?
        let afterRewardedGapSeconds: Double?
        let endlessContinuesPerRun: Int?

        func applied() -> AdRules {
            var result = AdRules()
            if let value = interstitialsEnabled { result.interstitialsEnabled = value }
            if let value = bannersEnabled { result.bannersEnabled = value }
            if let value = appOpenEnabled { result.appOpenEnabled = value }
            if let value = rewardedEnabled { result.rewardedEnabled = value }
            if let value = firstAdLevel { result.firstAdLevel = value }
            if let value = minGapSeconds { result.minGapSeconds = value }
            if let value = denseMinGapSeconds { result.denseMinGapSeconds = value }
            if let value = afterRewardedGapSeconds { result.afterRewardedGapSeconds = value }
            if let value = endlessContinuesPerRun { result.endlessContinuesPerRun = value }
            return result
        }
    }

    func testSharedCases() throws {
        let bundle = Bundle(for: AdPacerTests.self)
        let url = try XCTUnwrap(bundle.url(forResource: "adpacer_cases", withExtension: "json"))
        let file = try JSONDecoder().decode(CaseFile.self, from: try Data(contentsOf: url))
        XCTAssertGreaterThan(file.cases.count, 50)
        for item in file.cases {
            XCTAssertEqual(try answer(for: item), item.expect, item.rule)
        }
    }

    private func answer(for item: Case) throws -> String {
        let time = item.now ?? 0
        let caseRules = item.rules?.applied() ?? AdRules()
        let caseContext = AdContext(
            progressLevel: item.level ?? 1,
            now: time,
            isPass: item.isPass ?? false,
            hasRemoveAds: item.hasRemoveAds ?? false
        )
        var history = AdHistory()
        history.lastInterstitialAt = item.lastInterstitialAgo.map { time - $0 }
        history.lastAppOpenAt = item.lastAppOpenAgo.map { time - $0 }
        history.lastRewardedAt = item.lastRewardedAgo.map { time - $0 }
        history.playedSinceLastFullScreenAd = item.played ?? true

        let decision: AdDecision
        switch item.kind {
        case "interstitial":
            let trigger = try XCTUnwrap(AdTrigger(rawValue: item.trigger ?? ""))
            decision = AdPacer.interstitial(
                trigger: trigger, context: caseContext, history: history, rules: caseRules)
        case "appOpen":
            decision = AdPacer.appOpen(
                awaySeconds: item.away, dayNumber: item.day ?? 1,
                context: caseContext, history: history, rules: caseRules)
        case "banner":
            decision = AdPacer.banner(context: caseContext, rules: caseRules)
        case "rewarded":
            decision = AdPacer.rewarded(rules: caseRules)
        case "endlessContinue":
            decision = AdPacer.endlessContinue(usedThisRun: item.used ?? 0, rules: caseRules)
        case "bannerSpace":
            let reserves = AdPacer.reservesBannerSpace(
                isPass: caseContext.isPass, hasRemoveAds: caseContext.hasRemoveAds)
            return reserves ? "show" : "hidden"
        default:
            return "unknown kind \(item.kind)"
        }
        switch decision {
        case .show: return "show"
        case .skip(let reason): return reason.rawValue
        }
    }
}
