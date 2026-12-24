import GoogleMobileAds
import SwiftUI
import UIKit

/// AdMob behind the AdsManaging protocol. Swift names are those of Google Mobile Ads SDK 13 (renamed in 12.0).
@MainActor
final class AdMobAdsManager: AdsManaging {
    private(set) var isShowingFullScreenAd = false
    var onFullScreenChange: ((Bool) -> Void)?
    var onReadinessChange: (() -> Void)?
    var onLateAd: ((FullScreenAdKind) -> Void)?

    private let config: AppConfig
    private let analytics: AnalyticsLogging
    private var isStarted = false
    private var forcedAdsAllowed = true

    private var interstitials: AdSlot<InterstitialAd>?
    private var rewardeds: AdSlot<RewardedAd>?
    private var appOpens: AdSlot<AppOpenAd>?

    // Kept alive while an ad is on screen: the SDK holds its delegate weakly.
    private var currentAd: AnyObject?
    private var currentRelay: FullScreenRelay?
    private var pending: CheckedContinuation<Bool, Never>?
    private var didAppear = false
    // An ad that came up after the watchdog had given up. Kept alive until the player closes it.
    private var lateAd: AnyObject?
    private var lateRelay: FullScreenRelay?

    private var bannerView: BannerView?
    private var bannerWidth: CGFloat = 0
    private let bannerRelay = BannerRelay()
    private var bannerFailed = false

    init(config: AppConfig, analytics: AnalyticsLogging) {
        self.config = config
        self.analytics = analytics
        bannerRelay.onFail = { [weak self] message in
            Task { @MainActor [weak self] in self?.bannerFailed = true }
            analytics.log(.adLoadFailed(kind: "banner", message: message))
        }
    }

    // MARK: Start and preload

    func start() {
        guard !isStarted else { return }
        isStarted = true
        MobileAds.shared.requestConfiguration.maxAdContentRating = contentRating
        makeSlots()
        MobileAds.shared.start { [weak self] _ in
            DispatchQueue.main.async { [weak self] in
                self?.preload()
            }
        }
    }

    private var contentRating: GADMaxAdContentRating {
        switch config.maxAdContentRating.uppercased() {
        case "PG": return GADMaxAdContentRating.parentalGuidance
        case "T": return GADMaxAdContentRating.teen
        case "MA": return GADMaxAdContentRating.matureAudience
        default: return GADMaxAdContentRating.general
        }
    }

    private func makeSlots() {
        let hour: TimeInterval = 3_600
        if let id = config.interstitialUnitID {
            interstitials = AdSlot<InterstitialAd>(
                lifetime: hour,
                loader: { try await InterstitialAd.load(with: id, request: Request()) },
                onError: { [weak self] message in self?.logFailure(.interstitial, message) },
                onChange: { [weak self] in self?.onReadinessChange?() }
            )
            interstitials?.setEnabled(forcedAdsAllowed)
        }
        if let id = config.rewardedUnitID {
            rewardeds = AdSlot<RewardedAd>(
                lifetime: hour,
                loader: { try await RewardedAd.load(with: id, request: Request()) },
                onError: { [weak self] message in self?.logFailure(.rewarded, message) },
                onChange: { [weak self] in self?.onReadinessChange?() }
            )
        }
        if let id = config.appOpenUnitID {
            appOpens = AdSlot<AppOpenAd>(
                lifetime: 4 * hour,
                loader: { try await AppOpenAd.load(with: id, request: Request()) },
                onError: { [weak self] message in self?.logFailure(.appOpen, message) },
                onChange: { [weak self] in self?.onReadinessChange?() }
            )
            appOpens?.setEnabled(forcedAdsAllowed)
        }
    }

    private func preload() {
        interstitials?.loadIfNeeded()
        rewardeds?.loadIfNeeded()
        appOpens?.loadIfNeeded()
    }

    func refreshExpired() {
        guard isStarted else { return }
        interstitials?.refreshExpired()
        rewardeds?.refreshExpired()
        appOpens?.refreshExpired()
    }

    private func logFailure(_ kind: FullScreenAdKind, _ message: String) {
        analytics.log(.adLoadFailed(kind: kind.rawValue, message: message))
    }

    func setForcedAdsAllowed(_ allowed: Bool) {
        forcedAdsAllowed = allowed
        interstitials?.setEnabled(allowed)
        appOpens?.setEnabled(allowed)
        if !allowed {
            bannerView?.removeFromSuperview()
            bannerView = nil
        }
    }

    // MARK: Full-screen ads

    func isReady(_ kind: FullScreenAdKind) -> Bool {
        switch kind {
        case .interstitial: return interstitials?.isReady ?? false
        case .rewarded: return rewardeds?.isReady ?? false
        case .appOpen: return appOpens?.isReady ?? false
        }
    }

    func showInterstitial() async -> Bool {
        guard !isShowingFullScreenAd else { return false }
        guard let ad = interstitials?.take() else {
            interstitials?.loadIfNeeded()
            return false
        }
        ad.paidEventHandler = { [weak self] value in
            let amount = value.value
            let currency = value.currencyCode
            Task { @MainActor [weak self] in
                self?.logPaid(.interstitial, amount: amount, currency: currency)
            }
        }
        let shown = await present(ad, .interstitial) { relay in
            ad.fullScreenContentDelegate = relay
            ad.present(from: TopViewController.find())
        }
        interstitials?.loadIfNeeded()
        return shown
    }

    func showAppOpen() async -> Bool {
        guard !isShowingFullScreenAd else { return false }
        guard let ad = appOpens?.take() else {
            appOpens?.loadIfNeeded()
            return false
        }
        ad.paidEventHandler = { [weak self] value in
            let amount = value.value
            let currency = value.currencyCode
            Task { @MainActor [weak self] in
                self?.logPaid(.appOpen, amount: amount, currency: currency)
            }
        }
        let shown = await present(ad, .appOpen) { relay in
            ad.fullScreenContentDelegate = relay
            ad.present(from: TopViewController.find())
        }
        appOpens?.loadIfNeeded()
        return shown
    }

    func showRewarded() async -> RewardedOutcome {
        guard !isShowingFullScreenAd else { return .notAvailable }
        guard let ad = rewardeds?.take() else {
            rewardeds?.loadIfNeeded()
            return .notAvailable
        }
        ad.paidEventHandler = { [weak self] value in
            let amount = value.value
            let currency = value.currencyCode
            Task { @MainActor [weak self] in
                self?.logPaid(.rewarded, amount: amount, currency: currency)
            }
        }
        let flag = RewardFlag()
        let shown = await present(ad, .rewarded) { relay in
            ad.fullScreenContentDelegate = relay
            ad.present(from: TopViewController.find(), userDidEarnRewardHandler: {
                flag.earned = true
            })
        }
        rewardeds?.loadIfNeeded()
        if flag.earned { return .earned }
        return shown ? .closedEarly : .notAvailable
    }

    /// Shows an ad and waits until it is closed. Always resumes exactly once, also when the SDK fails or stays silent.
    private func present(_ ad: AnyObject, _ kind: FullScreenAdKind, show: (FullScreenRelay) -> Void) async -> Bool {
        let relay = FullScreenRelay()
        relay.onAppear = { [weak self, weak relay] in
            guard let self = self, let relay = relay else { return }
            if self.currentRelay === relay {
                self.didAppear = true
            } else if self.lateRelay === relay {
                // R01-02: the game went on without it. Stop board and sound while it covers the screen.
                self.isShowingFullScreenAd = true
                self.onFullScreenChange?(true)
                self.onLateAd?(kind)
            }
        }
        relay.onFinish = { [weak self, weak relay] shown in
            guard let self = self, let relay = relay else { return }
            if self.currentRelay === relay {
                self.finish(shown: shown)
            } else if self.lateRelay === relay {
                self.lateAd = nil
                self.lateRelay = nil
                self.isShowingFullScreenAd = false
                self.onFullScreenChange?(false)
            }
        }
        currentAd = ad
        currentRelay = relay
        didAppear = false
        isShowingFullScreenAd = true
        onFullScreenChange?(true)

        return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            pending = continuation
            show(relay)
            startWatchdog(for: relay)
        }
    }

    /// If the ad has not appeared after 10 seconds the game goes on without it.
    private func startWatchdog(for relay: FullScreenRelay) {
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            guard let self = self, self.currentRelay === relay, !self.didAppear else { return }
            self.lateAd = self.currentAd
            self.lateRelay = relay
            self.finish(shown: false)
        }
    }

    private func finish(shown: Bool) {
        guard let continuation = pending else { return }
        pending = nil
        isShowingFullScreenAd = false
        currentAd = nil
        currentRelay = nil
        onFullScreenChange?(false)
        continuation.resume(returning: shown)
    }

    /// Ad income per view, for your analytics. SDK 13.12 marks this handler as deprecated in favor of a delegate
    /// callback. It still works in 13.x; Xcode shows a warning. Move it when you update to SDK 14.
    private func logPaid(_ kind: FullScreenAdKind, amount: NSDecimalNumber, currency: String) {
        analytics.log(.adPaid(kind: kind.rawValue, value: amount.doubleValue, currency: currency))
    }

    // MARK: Banner

    /// The compact anchored adaptive banner (about 50 to 65 pt on iPhones).
    /// SDK 13 marks this size function as deprecated in favor of `largeAnchoredAdaptiveBanner(width:)`, which may be up to
    /// 150 pt high. That earns more but takes a fifth of the board, so the compact size is the default here.
    /// To switch, change only this function; the layout follows because it reads the height from here.
    private func bannerSize(width: CGFloat) -> AdSize {
        return currentOrientationAnchoredAdaptiveBanner(width: width)
    }

    func bannerHeight(forWidth width: CGFloat) -> CGFloat {
        guard width > 0 else { return 0 }
        let height = bannerSize(width: width).size.height
        return height > 0 ? height : 60
    }

    func makeBanner(width: CGFloat) -> AnyView {
        guard isStarted, forcedAdsAllowed, width > 0, let unitID = config.bannerUnitID else {
            return AnyView(Color.clear)
        }
        return AnyView(BannerHost(banner: banner(width: width, unitID: unitID)))
    }

    /// One banner is reused on every play screen, so a new level does not mean a new request.
    /// Set the refresh time (60 seconds is a good start) in the AdMob website, not here.
    private func banner(width: CGFloat, unitID: String) -> BannerView {
        if let existing = bannerView, abs(bannerWidth - width) < 1 {
            // Offline at the first try: nothing else asks again (R03-12).
            if bannerFailed {
                bannerFailed = false
                existing.load(Request())
            }
            return existing
        }
        bannerFailed = false
        let view = BannerView(adSize: bannerSize(width: width))
        view.adUnitID = unitID
        view.rootViewController = TopViewController.find()
        view.delegate = bannerRelay
        view.load(Request())
        bannerView = view
        bannerWidth = width
        return view
    }
}

private final class RewardFlag {
    var earned = false
}

/// Passes SDK callbacks on to the main queue. A plain class, so it compiles whether or not the SDK marks
/// its delegate protocols as main-actor.
private final class FullScreenRelay: NSObject, FullScreenContentDelegate {
    var onAppear: (() -> Void)?
    var onFinish: ((Bool) -> Void)?

    func adWillPresentFullScreenContent(_ ad: FullScreenPresentingAd) {
        let action = onAppear
        DispatchQueue.main.async { action?() }
    }

    func adDidDismissFullScreenContent(_ ad: FullScreenPresentingAd) {
        let action = onFinish
        DispatchQueue.main.async { action?(true) }
    }

    func ad(_ ad: FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) {
        let action = onFinish
        DispatchQueue.main.async { action?(false) }
    }
}

private final class BannerRelay: NSObject, BannerViewDelegate {
    var onFail: ((String) -> Void)?

    func bannerView(_ bannerView: BannerView, didFailToReceiveAdWithError error: Error) {
        let action = onFail
        let message = error.localizedDescription
        DispatchQueue.main.async { action?(message) }
    }
}

/// Hosts the shared banner in SwiftUI. The banner sits in a container, because one UIView can have only one parent
/// and SwiftUI may build the new screen before it removes the old one.
private struct BannerHost: UIViewRepresentable {
    let banner: BannerView

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .clear
        adopt(into: container)
        return container
    }

    /// Only takes a banner nobody else is showing. Otherwise the old screen could take it back while it fades out.
    func updateUIView(_ container: UIView, context: Context) {
        if banner.superview == nil {
            adopt(into: container)
        }
    }

    private func adopt(into container: UIView) {
        container.subviews.forEach { $0.removeFromSuperview() }
        banner.removeFromSuperview()
        banner.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(banner)
        NSLayoutConstraint.activate([
            banner.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            banner.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
    }
}
