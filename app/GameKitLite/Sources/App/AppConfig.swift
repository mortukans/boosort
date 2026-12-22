import Foundation

/// Reads Config.plist: ad unit IDs, links and product prefix. No IDs live in code.
struct AppConfig {
    var bannerUnitID: String?
    var interstitialUnitID: String?
    var rewardedUnitID: String?
    var appOpenUnitID: String?
    var usesTestAds: Bool
    /// "G", "PG", "T" or "MA". Keep it at or below the App Store age rating (4+ = G, 9+ = PG).
    var maxAdContentRating: String

    var productPrefix: String
    var termsURL: URL?
    var privacyURL: URL?
    var supportEmail: String
    var remoteConfigURL: URL?
    var usesCloudSave: Bool

    /// Google's public test units for iOS. They always show test ads and never earn money.
    enum TestAds {
        static let banner = "ca-app-pub-3940256099942544/2435281174"
        static let interstitial = "ca-app-pub-3940256099942544/4411468910"
        static let rewarded = "ca-app-pub-3940256099942544/1712485313"
        static let appOpen = "ca-app-pub-3940256099942544/5575463023"
    }

    static func load(bundle: Bundle = .main) -> AppConfig {
        var values: [String: Any] = [:]
        if let url = bundle.url(forResource: "Config", withExtension: "plist"),
           let data = try? Data(contentsOf: url),
           let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
           let dictionary = object as? [String: Any] {
            values = dictionary
        }

        // Debug builds always use test ads: tapping your own real ads can close the AdMob account.
        #if DEBUG
        let testAds = true
        #else
        let testAds = (values["ForceTestAds"] as? Bool) ?? false
        #endif

        func unit(_ key: String, test: String) -> String? {
            return testAds ? test : filled(values[key])
        }

        return AppConfig(
            bannerUnitID: unit("AdMobBannerUnitID", test: TestAds.banner),
            interstitialUnitID: unit("AdMobInterstitialUnitID", test: TestAds.interstitial),
            rewardedUnitID: unit("AdMobRewardedUnitID", test: TestAds.rewarded),
            appOpenUnitID: unit("AdMobAppOpenUnitID", test: TestAds.appOpen),
            usesTestAds: testAds,
            maxAdContentRating: filled(values["MaxAdContentRating"]) ?? "G",
            productPrefix: filled(values["ProductPrefix"]) ?? (bundle.bundleIdentifier ?? "game"),
            termsURL: link(values["TermsURL"]),
            privacyURL: link(values["PrivacyURL"]),
            supportEmail: filled(values["SupportEmail"]) ?? "",
            remoteConfigURL: link(values["RemoteConfigURL"]),
            usesCloudSave: (values["UseCloudSave"] as? Bool) ?? false
        )
    }

    /// Nil for empty values and for the REPLACE_ME texts in the template.
    private static func filled(_ value: Any?) -> String? {
        guard let text = value as? String else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed.contains("REPLACE_ME") { return nil }
        return trimmed
    }

    private static func link(_ value: Any?) -> URL? {
        guard let text = filled(value) else { return nil }
        return URL(string: text)
    }
}
