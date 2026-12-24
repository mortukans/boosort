import SwiftUI

/// 22 Tonight's gift from Wisp: 30 coins once a day, or 60 with a rewarded video. A pass holder also gets the pass coins.
@MainActor
struct BooGiftSheet: View {
    @EnvironmentObject var nav: BooNav
    @EnvironmentObject var services: GameServices

    init() {}

    var body: some View {
        BooGiftContent(save: services.save, nav: nav, services: services, today: services.today)
    }
}

@MainActor
private struct BooGiftContent: View {
    @ObservedObject var save: SaveStore
    let nav: BooNav
    let services: GameServices
    /// Changes at midnight: then the next gift is ready.
    let today: String
    @Environment(\.theme) private var theme
    @State private var isWatching = false
    @State private var note: String?

    var body: some View {
        let state = BooMetaState.read(services)
        let ready = state.giftReady
        let passCoins = passCoinsToday(state: state)
        BooMetaSheetFrame(title: L("gift.title"), onClose: { if !isWatching { nav.dismissSheet() } }) {
            VStack(spacing: 14) {
                ZStack {
                    BooMetaHalo(color: Color(booMetaHex: 0xFFB050, alpha: 0.55), size: 280)
                    HStack(spacing: -26) {
                        Image(ready ? "wisp_happy" : "wisp_idle")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 142, height: 159)
                        Image("icon_gift")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 134, height: 134)
                            .offset(y: 18)
                    }
                }
                .frame(height: 176)
                Text(ready ? L("gift.body") : L("gift.back"))
                    .font(theme.font(.body, size: 18))
                    .foregroundColor(theme.booMetaColor("colors.text", 0xFFF6E6))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if ready {
                    HStack(spacing: 10) {
                        Image("icon_coin")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 44, height: 44)
                        Text("+\(BooProgress.giftCoins + passCoins)")
                            .font(theme.font(.display, size: 29))
                            .foregroundColor(theme.booMetaColor("colors.gold", 0xFFE07A))
                    }
                    BooMetaButton(title: L("gift.double"), kind: .teal, icon: "icon_video", height: 62, fontSize: 23) {
                        watchForDouble()
                    }
                    .disabled(isWatching)
                    // The video may need up to 5 seconds (B-037): show that the tap was heard.
                    .opacity(isWatching ? 0.55 : 1)
                    BooMetaButton(title: L("btn.claim"), kind: .primary, height: 60, fontSize: 22) {
                        collect(doubled: false)
                    }
                    .disabled(isWatching)
                    BPPanelNote(text: note)
                } else {
                    BooMetaButton(title: L("btn.gotit"), kind: .violet, height: 56, fontSize: 21) {
                        nav.dismissSheet()
                    }
                }
            }
        }
    }

    private func passCoinsToday(state: BooMetaState) -> Int {
        guard state.isPass, DayClock.key(for: DayClock.now) > save.data.lastPassGiftKey else { return 0 }
        return services.config.values.economy.passDailyCoins
    }

    private func collect(doubled: Bool) {
        let paid = BooProgress.claimGift(doubled: doubled, services: services)
        if paid > 0 {
            services.audio.play(.coin)
            services.haptics.success()
            nav.say(L("toast.coins", n: paid))
        }
        nav.dismissSheet()
    }

    private func watchForDouble() {
        guard !isWatching else { return }
        isWatching = true
        note = nil
        Task { @MainActor in
            let outcome = await services.watchRewarded(.dailyGiftDouble)
            isWatching = false
            switch outcome {
            case .earned:
                collect(doubled: true)
            case .closedEarly:
                note = BooPlayCopy.closedEarly
            case .notAvailable:
                note = BooPlayCopy.noVideo
            }
        }
    }
}
