import Combine
import Foundation

/// Coins, hints and gifts. The defaults are starting values; each game's DESIGN.md may set its own in remote_config.json.
struct EconomyRules: Codable, Equatable {
    var startCoins: Int = 100
    var winCoins: Int = 10
    var coinsPerStar: Int = 5
    var hintCost: Int = 60
    var boosterCost: Int = 120
    /// One entry per day in a row; after the last one it starts again.
    var dailyGiftCoins: [Int] = [50, 60, 80, 100, 120, 150, 300]
    var passDailyCoins: Int = 100
    var passFreeHintsPerDay: Int = 3
    var coinPackSmall: Int = 1_000
    var coinPackMedium: Int = 3_000
    var coinPackLarge: Int = 8_000
}

struct ReminderRules: Codable, Equatable {
    var askFromDay: Int = 3
    var hour: Int = 18
    var minute: Int = 30
    /// How many days ahead reminders are planned. A player who stops opening the game stops getting them.
    var daysAhead: Int = 5
}

struct ReviewRules: Codable, Equatable {
    var minLevel: Int = 8
    var minStars: Int = 3
    var minDay: Int = 2
    var minDaysBetweenAsks: Int = 120
}

struct RemoteConfigValues: Codable, Equatable {
    var configVersion: Int = 1
    var ads: AdRules = AdRules()
    var economy: EconomyRules = EconomyRules()
    var reminders: ReminderRules = ReminderRules()
    var review: ReviewRules = ReviewRules()
    /// The consent form and the tracking question come after this level is finished, just before ads can start.
    var consentAfterLevel: Int = 3

    func sanitised() -> RemoteConfigValues {
        var copy = self
        copy.ads = copy.ads.sanitised()
        if copy.economy.dailyGiftCoins.isEmpty {
            copy.economy.dailyGiftCoins = EconomyRules().dailyGiftCoins
        }
        copy.reminders.askFromDay = max(3, copy.reminders.askFromDay)
        copy.reminders.hour = min(21, max(8, copy.reminders.hour))
        copy.reminders.minute = min(59, max(0, copy.reminders.minute))
        copy.reminders.daysAhead = min(14, max(1, copy.reminders.daysAhead))
        copy.consentAfterLevel = max(0, copy.consentAfterLevel)
        return copy
    }
}

/// Bundled defaults, plus an optional JSON file on your own web space that may contain only the keys to change.
/// Order of strength: hosted file, last hosted file that worked, bundled file, values in code.
@MainActor
final class RemoteConfig: ObservableObject {
    @Published private(set) var values: RemoteConfigValues

    private let bundled: [String: Any]
    private let hostedURL: URL?
    private let cacheURL: URL

    init(bundle: Bundle = .main, hostedURL: URL?) {
        self.hostedURL = hostedURL
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        cacheURL = folder.appendingPathComponent("remote_config_cache.json")

        var base: [String: Any] = [:]
        if let url = bundle.url(forResource: "remote_config", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let object = RemoteConfig.dictionary(from: data) {
            base = object
        }
        bundled = base

        var start = RemoteConfig.decode(base) ?? RemoteConfigValues()
        if hostedURL != nil,
           let data = try? Data(contentsOf: cacheURL),
           let override = RemoteConfig.dictionary(from: data),
           let merged = RemoteConfig.decode(RemoteConfig.merge(base, with: override)) {
            start = merged
        }
        values = start.sanitised()
    }

    /// Call once at launch. Any failure is silent: the game keeps the values it has.
    func refresh() async {
        guard let url = hostedURL, url.scheme?.lowercased() == "https" else { return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200, data.count < 200_000,
                  let override = RemoteConfig.dictionary(from: data),
                  let merged = RemoteConfig.decode(RemoteConfig.merge(bundled, with: override)) else { return }
            values = merged.sanitised()
            try? FileManager.default.createDirectory(
                at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: cacheURL, options: [.atomic])
        } catch {
            return
        }
    }

    // MARK: JSON helpers

    nonisolated static func dictionary(from data: Data) -> [String: Any]? {
        guard let object = try? JSONSerialization.jsonObject(with: data) else { return nil }
        return object as? [String: Any]
    }

    /// Objects are merged key by key; everything else is replaced.
    nonisolated static func merge(_ base: [String: Any], with override: [String: Any]) -> [String: Any] {
        var result = base
        for (key, value) in override {
            if let inner = value as? [String: Any], let old = result[key] as? [String: Any] {
                result[key] = merge(old, with: inner)
            } else {
                result[key] = value
            }
        }
        return result
    }

    nonisolated static func decode(_ object: [String: Any]) -> RemoteConfigValues? {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object) else { return nil }
        return try? JSONDecoder().decode(RemoteConfigValues.self, from: data)
    }
}
