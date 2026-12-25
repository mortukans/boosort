import SwiftUI

/// Pretends to show ads. For SwiftUI previews, UI tests and store screenshots. No SDK, no network.
@MainActor
final class MockAdsManager: AdsManaging {
    private(set) var isShowingFullScreenAd = false
    var onFullScreenChange: ((Bool) -> Void)?
    var onReadinessChange: (() -> Void)?
    var onLateAd: ((FullScreenAdKind) -> Void)?

    /// Change these to try the other paths.
    var isAdAvailable = true
    var rewardedResult: RewardedOutcome = .earned
    var adSeconds: Double = 1
    private(set) var shown: [FullScreenAdKind] = []

    func start() {
        onReadinessChange?()
    }

    func setForcedAdsAllowed(_ allowed: Bool) {}

    func isReady(_ kind: FullScreenAdKind) -> Bool {
        return isAdAvailable
    }

    func showInterstitial() async -> Bool {
        return await pretend(.interstitial)
    }

    func showAppOpen() async -> Bool {
        return await pretend(.appOpen)
    }

    func showRewarded() async -> RewardedOutcome {
        let didShow = await pretend(.rewarded)
        return didShow ? rewardedResult : .notAvailable
    }

    private func pretend(_ kind: FullScreenAdKind) async -> Bool {
        guard isAdAvailable, !isShowingFullScreenAd else { return false }
        isShowingFullScreenAd = true
        onFullScreenChange?(true)
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-adPage") {
            await showPage()
        } else {
            try? await Task.sleep(nanoseconds: UInt64(max(0, adSeconds) * 1_000_000_000))
        }
        #else
        try? await Task.sleep(nanoseconds: UInt64(max(0, adSeconds) * 1_000_000_000))
        #endif
        shown.append(kind)
        isShowingFullScreenAd = false
        onFullScreenChange?(false)
        return true
    }

    #if DEBUG
    /// Tests: a real full-screen page over the game for 6 seconds, presented and closed as Google's ads are, so SwiftUI
    /// sees its screens go and come back.
    private func showPage() async {
        guard let presenter = TopViewController.find() else { return }
        let page = UIViewController()
        page.view.backgroundColor = .systemTeal
        page.modalPresentationStyle = .fullScreen
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            presenter.present(page, animated: true) { done.resume() }
        }
        try? await Task.sleep(nanoseconds: 6_000_000_000)
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            page.dismiss(animated: true) { DispatchQueue.main.async { done.resume() } }
        }
    }
    #endif

    func bannerHeight(forWidth width: CGFloat) -> CGFloat {
        return width > 0 ? 60 : 0
    }

    func makeBanner(width: CGFloat) -> AnyView {
        return AnyView(
            Text("Banner ad here")
                .font(.footnote)
                .foregroundStyle(Color.black)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(white: 0.85))
        )
    }
}
