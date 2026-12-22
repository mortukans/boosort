import SwiftUI

/// 16 All Night Long intro: candle, best run, "Light the candle".
@MainActor
struct BooEndlessScreen: View {
    @EnvironmentObject var nav: BooNav
    @EnvironmentObject var services: GameServices

    init() {}

    var body: some View {
        BooEndlessContent(save: services.save, nav: nav, services: services)
    }
}

@MainActor
private struct BooEndlessContent: View {
    @ObservedObject var save: SaveStore
    let nav: BooNav
    let services: GameServices
    @Environment(\.theme) private var theme

    var body: some View {
        let state = BooMetaState.read(services)
        ZStack {
            BooMetaBackground(image: "bg_tower", shade: 0.3)
            VStack(spacing: 0) {
                BooMetaTopBar(
                    title: L("endless.title"),
                    icon: .back,
                    coins: state.coins,
                    onIcon: { nav.back() },
                    onCoins: { nav.go(.shop) }
                )
                Spacer(minLength: 8)
                hero
                Spacer(minLength: 8)
                BooMetaCard {
                    VStack(spacing: 12) {
                        Text(L("endless.body"))
                            .font(theme.font(.body, size: 18))
                            .foregroundColor(theme.booMetaColor("colors.text", 0xFFF6E6))
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(L("endless.start", n: state.endlessBest))
                            .font(theme.font(.display, size: 22))
                            .foregroundColor(theme.booMetaColor("colors.gold", 0xFFE07A))
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
                BooMetaButton(title: L("endless.play"), kind: .primary, height: 74, fontSize: 28) {
                    services.audio.play(.button)
                    nav.go(.play(BooPlayRequest(mode: .endless, level: 1)))
                }
                .padding(.horizontal, 20)
                Spacer(minLength: 20)
            }
        }
    }

    private var hero: some View {
        ZStack {
            BooMetaHalo(color: Color(booMetaHex: 0xFFBE50, alpha: 0.7), size: 360)
            Image("icon_candle")
                .resizable()
                .scaledToFit()
                .frame(height: 210)
            BooMetaGhost(family: GhostFamily.nap.rawValue, mood: "idle", width: 100, glow: 0.4)
                .offset(x: -122, y: 30)
            BooMetaGhost(family: GhostFamily.merlo.rawValue, mood: "happy", width: 104, glow: 0.4)
                .offset(x: 122, y: 0)
        }
        .frame(height: 240)
        .accessibilityHidden(true)
    }
}
