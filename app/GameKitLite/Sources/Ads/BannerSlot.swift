import SwiftUI

/// The strip under the board. It has the same height from level 1, whether or not a banner is visible.
struct BannerSlot: View {
    @EnvironmentObject private var director: AdDirector
    private let level: Int?
    private let width: CGFloat
    private let height: CGFloat

    /// - Parameter height: from AdDirector.reservedBannerHeight, read once when the play screen opens.
    init(level: Int?, width: CGFloat, height: CGFloat) {
        self.level = level
        self.width = width
        self.height = height
    }

    var body: some View {
        Group {
            if height > 0, director.showsBanner(currentLevel: level) {
                director.ads.makeBanner(width: width)
            } else {
                Color.clear
            }
        }
        .frame(width: width, height: height)
        .accessibilityHidden(height == 0)
    }
}
