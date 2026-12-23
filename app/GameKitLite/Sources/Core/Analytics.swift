import Foundation
import os

/// The full event list, the same in all five games. Add game events with `.custom`.
/// Nothing leaves the phone with ConsoleAnalytics. If you add an analytics service,
/// update the App Privacy answers and PrivacyInfo.xcprivacy too.
enum AnalyticsEvent {
    case appOpened(day: Int)
    case tutorialStep(Int)
    case levelStarted(mode: String, level: Int)
    case levelWon(mode: String, level: Int, stars: Int, seconds: Int)
    case levelFailed(mode: String, level: Int, seconds: Int)
    case levelRevived(mode: String, level: Int)
    case endlessFinished(score: Int)
    case dailyFinished(streak: Int)
    case hintUsed(level: Int, source: String)
    case boosterUsed(name: String, level: Int)
    case coinsEarned(amount: Int, source: String)
    case coinsSpent(amount: Int, item: String)
    case adShown(kind: String, placement: String)
    case adSkipped(kind: String, reason: String)
    case adNotReady(kind: String)
    case adLoadFailed(kind: String, message: String)
    case adPaid(kind: String, value: Double, currency: String)
    case rewardedOffered(placement: String)
    case rewardedFinished(placement: String, earned: Bool)
    case paywallShown(from: String)
    case purchaseStarted(product: String)
    case purchaseFinished(product: String, result: String)
    case consentFinished(canRequestAds: Bool, tracking: String)
    case reminderAsked(granted: Bool)
    case reviewAsked(level: Int)
    case custom(name: String, params: [String: String])

    var name: String {
        switch self {
        case .appOpened: return "app_opened"
        case .tutorialStep: return "tutorial_step"
        case .levelStarted: return "level_started"
        case .levelWon: return "level_won"
        case .levelFailed: return "level_failed"
        case .levelRevived: return "level_revived"
        case .endlessFinished: return "endless_finished"
        case .dailyFinished: return "daily_finished"
        case .hintUsed: return "hint_used"
        case .boosterUsed: return "booster_used"
        case .coinsEarned: return "coins_earned"
        case .coinsSpent: return "coins_spent"
        case .adShown: return "ad_shown"
        case .adSkipped: return "ad_skipped"
        case .adNotReady: return "ad_not_ready"
        case .adLoadFailed: return "ad_load_failed"
        case .adPaid: return "ad_paid"
        case .rewardedOffered: return "rewarded_offered"
        case .rewardedFinished: return "rewarded_finished"
        case .paywallShown: return "paywall_shown"
        case .purchaseStarted: return "purchase_started"
        case .purchaseFinished: return "purchase_finished"
        case .consentFinished: return "consent_finished"
        case .reminderAsked: return "reminder_asked"
        case .reviewAsked: return "review_asked"
        case .custom(let name, _): return name
        }
    }

    var params: [String: String] {
        switch self {
        case .appOpened(let day):
            return ["day": String(day)]
        case .tutorialStep(let step):
            return ["step": String(step)]
        case .levelStarted(let mode, let level):
            return ["mode": mode, "level": String(level)]
        case .levelWon(let mode, let level, let stars, let seconds):
            return ["mode": mode, "level": String(level), "stars": String(stars), "seconds": String(seconds)]
        case .levelFailed(let mode, let level, let seconds):
            return ["mode": mode, "level": String(level), "seconds": String(seconds)]
        case .levelRevived(let mode, let level):
            return ["mode": mode, "level": String(level)]
        case .endlessFinished(let score):
            return ["score": String(score)]
        case .dailyFinished(let streak):
            return ["streak": String(streak)]
        case .hintUsed(let level, let source):
            return ["level": String(level), "source": source]
        case .boosterUsed(let name, let level):
            return ["name": name, "level": String(level)]
        case .coinsEarned(let amount, let source):
            return ["amount": String(amount), "source": source]
        case .coinsSpent(let amount, let item):
            return ["amount": String(amount), "item": item]
        case .adShown(let kind, let placement):
            return ["kind": kind, "placement": placement]
        case .adSkipped(let kind, let reason):
            return ["kind": kind, "reason": reason]
        case .adNotReady(let kind):
            return ["kind": kind]
        case .adLoadFailed(let kind, let message):
            return ["kind": kind, "message": message]
        case .adPaid(let kind, let value, let currency):
            return ["kind": kind, "value": String(value), "currency": currency]
        case .rewardedOffered(let placement):
            return ["placement": placement]
        case .rewardedFinished(let placement, let earned):
            return ["placement": placement, "earned": String(earned)]
        case .paywallShown(let from):
            return ["from": from]
        case .purchaseStarted(let product):
            return ["product": product]
        case .purchaseFinished(let product, let result):
            return ["product": product, "result": result]
        case .consentFinished(let canRequestAds, let tracking):
            return ["can_request_ads": String(canRequestAds), "tracking": tracking]
        case .reminderAsked(let granted):
            return ["granted": String(granted)]
        case .reviewAsked(let level):
            return ["level": String(level)]
        case .custom(_, let params):
            return params
        }
    }
}

@MainActor
protocol AnalyticsLogging: AnyObject {
    func log(_ event: AnalyticsEvent)
}

/// Prints events to the Xcode console (filter on "analytics").
@MainActor
final class ConsoleAnalytics: AnalyticsLogging {
    #if DEBUG
    /// Review capture: gets every event line (BooReview).
    static var mirror: ((String) -> Void)?
    #endif
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "game", category: "analytics")

    func log(_ event: AnalyticsEvent) {
        let params = event.params
        let text = params.keys.sorted().map { key in "\(key)=\(params[key] ?? "")" }.joined(separator: " ")
        let line = "\(event.name) \(text)"
        logger.info("\(line, privacy: .public)")
        #if DEBUG
        ConsoleAnalytics.mirror?(line)
        #endif
    }
}
