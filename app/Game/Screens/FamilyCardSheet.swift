import SwiftUI

/// 21 Family card: big ghost, one funny line, bar to the next gift, collect button when it is ready.
@MainActor
struct BooFamilyCardSheet: View {
    @EnvironmentObject var nav: BooNav
    @EnvironmentObject var services: GameServices
    let family: Int

    init(family: Int) {
        self.family = family
    }

    var body: some View {
        BooFamilyCardContent(save: services.save, nav: nav, services: services, family: family)
    }
}

@MainActor
private struct BooFamilyCardContent: View {
    @ObservedObject var save: SaveStore
    let nav: BooNav
    let services: GameServices
    let family: Int
    @Environment(\.theme) private var theme

    var body: some View {
        let state = BooMetaState.read(services)
        let id = GhostFamily(rawValue: family)?.id ?? "ember"
        let count = state.progress.freedCount(family)
        let step = state.progress.nextGiftStep(family)
        let ready = state.progress.isFamilyGiftReady(family)
        let paid = state.progress.giftsPaid(family)
        BooMetaSheetFrame(title: count > 0 ? L("ghost.\(id)") : "?", onClose: { nav.dismissSheet() }) {
            VStack(spacing: 14) {
                ZStack {
                    BooMetaHalo(color: theme.booMetaGhostColor(family).opacity(0.75), size: 300)
                    if count > 0 {
                        Image("ghost_\(id)_free_happy")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 170, height: 190)
                    } else {
                        Image("ghost_\(id)_free_idle")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 170, height: 190)
                            .colorMultiply(.black)
                            .opacity(0.45)
                    }
                }
                .frame(height: 210)
                Text(count > 0 ? L("bio.\(id)") : L("family.unknown"))
                    .font(theme.font(.body, size: 18))
                    .foregroundColor(theme.booMetaColor("colors.text", 0xFFF6E6))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if let step = step, count > 0 {
                    VStack(spacing: 7) {
                        BooMetaBar(fraction: Double(count) / Double(max(1, step)))
                        Text(L("family.next", ["a": String(min(count, step)), "b": String(step)]))
                            .font(theme.font(.bodyBold, size: 17))
                            .foregroundColor(theme.booMetaColor("colors.text", 0xFFF6E6))
                    }
                }
                if ready {
                    BooMetaButton(
                        title: L("family.gift", n: BooProgress.familyGiftCoins(step: paid)),
                        kind: .primary, icon: "icon_coin", height: 60, fontSize: 22
                    ) {
                        let coins = BooProgress.claimFamilyGift(family: family, services: services)
                        if coins > 0 {
                            services.audio.play(.coin)
                            services.haptics.success()
                            nav.say(L("toast.coins", n: coins))
                        }
                    }
                    .padding(.horizontal, 30)
                } else {
                    BooMetaButton(title: L("btn.close"), kind: .violet, height: 56, fontSize: 21) {
                        nav.dismissSheet()
                    }
                    .padding(.horizontal, 30)
                }
            }
        }
    }
}
