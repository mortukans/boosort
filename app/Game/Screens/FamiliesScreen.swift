import SwiftUI

/// 20 Ghost Families: 12 cards in join order, unknown ones as shadows, "!" when a family gift is ready.
@MainActor
struct BooFamiliesScreen: View {
    @EnvironmentObject var nav: BooNav
    @EnvironmentObject var services: GameServices

    init() {}

    var body: some View {
        BooFamiliesContent(save: services.save, nav: nav, services: services)
    }
}

@MainActor
private struct BooFamiliesContent: View {
    @ObservedObject var save: SaveStore
    let nav: BooNav
    let services: GameServices
    @Environment(\.theme) private var theme
    @State private var toast: String?

    private let columns: [GridItem] = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        let state = BooMetaState.read(services)
        ZStack {
            BooMetaBackground(image: "bg_library", shade: 0.55)
            VStack(spacing: 0) {
                BooMetaTopBar(
                    title: L("family.title"),
                    subtitle: L("family.sub", ["a": String(state.progress.familiesMet)]),
                    icon: .gear,
                    coins: state.coins,
                    onIcon: { nav.go(.settings) },
                    onCoins: { nav.go(.shop) }
                )
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(BooEngine.familyOrder, id: \.self) { family in
                            card(family: family, progress: state.progress)
                        }
                    }
                    .padding(.horizontal, BooMetaLayout.side)
                    .padding(.top, 12)
                    .padding(.bottom, 16)
                }
                ShellTabBar(current: .family)
            }
            BooMetaToast(text: $toast)
        }
    }

    private func card(family: Int, progress: BooProgress) -> some View {
        let id = GhostFamily(rawValue: family)?.id ?? "ember"
        let count = progress.freedCount(family)
        let met = count > 0
        let ready = progress.isFamilyGiftReady(family)
        let tint = theme.booMetaGhostColor(family)
        return Button {
            services.audio.play(.button)
            if met {
                nav.show(.familyCard(family))
            } else {
                toast = L("family.unknown")
            }
        } label: {
            VStack(spacing: 0) {
                ZStack {
                    if met {
                        BooMetaGhost(family: family, mood: family % 3 == 0 ? "happy" : "idle", width: 70, glow: 0.35)
                    } else {
                        Image("ghost_\(id)_free_idle")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 96, height: 108)
                            .colorMultiply(.black)
                            .opacity(0.45)
                    }
                }
                .frame(height: 104)
                Text(met ? L("ghost.\(id)") : "?")
                    .font(theme.font(.display, size: 20))
                    .foregroundColor(theme.booMetaColor("colors.text", 0xFFF6E6))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(met ? L("family.freed", n: count) : L("family.unknown"))
                    .font(theme.font(.bodyBold, size: 14))
                    .foregroundColor(theme.booMetaColor("colors.textSoft", 0xD3C6FF))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            .background(
                ZStack {
                    Color(booMetaHex: 0x341E7E, alpha: 0.96)
                    RadialGradient(colors: [tint.opacity(met ? 0.62 : 0.16), tint.opacity(0)],
                                   center: UnitPoint(x: 0.5, y: 0.4), startRadius: 0, endRadius: 86)
                }
            )
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(theme.booMetaColor("colors.panelBorder", 0x9A7CF7).opacity(0.7), lineWidth: 2.5)
            )
            .overlay(alignment: .topTrailing) {
                if ready {
                    Text("!")
                        .font(theme.font(.display, size: 16))
                        .foregroundColor(.white)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(theme.booMetaColor("colors.badge", 0xFF3F78)))
                        .overlay(Circle().stroke(Color(booMetaHex: 0x2B1470), lineWidth: 3))
                        .padding(8)
                }
            }
            .opacity(met ? 1 : 0.8)
        }
        .buttonStyle(BooMetaPressStyle())
        .accessibilityLabel(met ? "\(L("ghost.\(id)")), \(L("family.freed", n: count))" + (ready ? ". \(L("a11y.gift"))" : "") : L("family.unknown"))
    }
}
