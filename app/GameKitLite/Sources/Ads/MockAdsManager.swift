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
        try? await Task.sleep(nanoseconds: UInt64(max(0, adSeconds) * 1_000_000_000))
        shown.append(kind)
        isShowingFullScreenAd = false
        onFullScreenChange?(false)
        return true
    }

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
