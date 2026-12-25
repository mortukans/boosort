import StoreKit
import SwiftUI

/// Screen 23, Shop (a tab). Pass, Remove Ads, three coin packs, free coins (rewarded), boosters in threes,
/// seven jar styles, restore. Every price of real money comes from StoreKit; coin prices from remote_config.json
/// (boosters) and BooRules (jar styles).
struct BooShopScreen: View {
    @EnvironmentObject var nav: BooNav
    @EnvironmentObject var services: GameServices

    init() {}

    var body: some View {
        BooShopBody(
            nav: nav,
            services: services,
            economy: services.economy,
            store: services.store,
            save: services.save,
            today: services.today
        )
    }
}

private struct BooShopBody: View {
    let nav: BooNav
    let services: GameServices
    @ObservedObject var economy: Economy
    @ObservedObject var store: Store
    @ObservedObject var save: SaveStore
    /// Changes at midnight: then the free coins can be watched again.
    let today: String

    @Environment(\.theme) private var theme
    @StateObject private var toast = MoneyToastModel()
    @State private var isBusy = false
    /// A style the player cannot afford yet, offered once in a lifetime as a try-out with a video.
    @State private var tryOffer: String?

    private let packs: [(kind: ProductKind, image: String, name: String)] = [
        (ProductKind.coinsSmall, "icon_coins1", "shop.pack1"),
        (ProductKind.coinsMedium, "icon_coins2", "shop.pack2"),
        (ProductKind.coinsLarge, "icon_coins3", "shop.pack3")
    ]

    private let styles: [String] = ["classic", "honey", "rose", "mint", "silver", "gold", "opal"]

    var body: some View {
        ZStack(alignment: .bottom) {
            MoneyBackground(image: "bg_kitchen", shade: 0.6)
            ScrollViewReader { proxy in
                VStack(spacing: 0) {
                    MoneyTopBar(
                        title: L("shop.title"),
                        leading: MoneyIconButton(image: "icon_gear", label: L("settings.title")) {
                            tapSound()
                            nav.go(.settings)
                        },
                        economy: economy,
                        onPlus: {
                            tapSound()
                            withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo("coins", anchor: .top) }
                        }
                    )
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 12) {
                            passCard
                            if !store.hasRemoveAds {
                                removeAdsCard
                            }
                            MoneyHeading(text: L("shop.coins")).id("coins")
                            coinPacks
                            if store.products.isEmpty, !store.isLoadingProducts {
                                offlineNote
                            }
                            freeCoinsCard
                            MoneyHeading(text: L("shop.boost"))
                            boostersCard
                            MoneyHeading(text: L("shop.jars"))
                            jarStyles
                            Button(L("shop.restore")) { Task { await restore() } }
                                .font(theme.font(.bodyBold, size: 17))
                                .foregroundStyle(theme.color(.textSoft))
                                .underline()
                                .frame(minHeight: 44)
                                .padding(.top, 6)
                            Color.clear.frame(height: 24)
                        }
                        .padding(.horizontal, 14)
                        .padding(.top, 8)
                        .frame(maxWidth: 440)
                        .frame(maxWidth: .infinity)
                    }
                    ShellTabBar(current: .shop)
                }
            }
            if let text = toast.text {
                MoneyToast(text: text)
                    .padding(.bottom, 100)
                    .transition(.opacity)
            }
            if let style = tryOffer {
                tryOutPanel(style)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: toast.text)
        // Also while a video is on its way: up to 5 seconds, and it must never open in a level the player went to
        // in the meantime (R03-10).
        // Not during a purchase: Apple's window covers the screen, and if iOS never answers the player must get out.
        .disabled(isBusy)
        .onAppear {
            // Back from a try-out level that was left through Pause: the player's own style returns.
            BooPerks.endTryOut(save: save)
            if store.products.isEmpty, !store.isLoadingProducts {
                Task { await store.loadProducts() }
            }
        }
    }

    // MARK: Pass and Remove Ads

    private var passCard: some View {
        Button {
            tapSound()
            nav.show(.pass(from: "shop"))
        } label: {
            HStack(spacing: 10) {
                Image("icon_crown").resizable().scaledToFit().frame(width: 60, height: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("shop.pass"))
                        .font(theme.font(.display, size: 22))
                        .foregroundStyle(theme.color(.text))
                        .shadow(color: Color.black.opacity(0.35), radius: 0, x: 0, y: 2)
                    Text(store.isPass ? L("pass.active") : L("shop.pass.sub"))
                        .font(theme.font(.bodyBold, size: 14))
                        .foregroundStyle(theme.color(.text))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(LinearGradient(
                        colors: [Color(red: 0.54, green: 0.36, blue: 1.0), Color(red: 0.82, green: 0.27, blue: 0.61)],
                        startPoint: .leading, endPoint: .trailing))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .stroke(theme.moneyColor("colors.gold", Color.yellow), lineWidth: 3)
            )
            .compositingGroup()
            .shadow(color: Color.black.opacity(0.4), radius: 10, x: 0, y: 8)
        }
        .buttonStyle(.plain)
    }

    private var removeAdsCard: some View {
        MoneyCard {
            HStack(spacing: 10) {
                Image("icon_noads").resizable().scaledToFit().frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("shop.noads"))
                        .font(theme.font(.bodyBold, size: 17))
                        .foregroundStyle(theme.color(.text))
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                    Text(L("shop.noads.sub"))
                        .font(theme.font(.body, size: 14))
                        .foregroundStyle(theme.color(.textSoft))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                priceButton(.removeAds, width: 72)
            }
        }
    }

    // MARK: Coins

    private var coinPacks: some View {
        HStack(spacing: 10) {
            ForEach(0..<packs.count, id: \.self) { index in
                let pack = packs[index]
                MoneyCard(padding: 8) {
                    VStack(spacing: 4) {
                        Image(pack.image).resizable().scaledToFit().frame(height: 72)
                        Text(verbatim: String(coinsIn(pack.kind)))
                            .font(theme.font(.display, size: 22))
                            .foregroundStyle(theme.moneyColor("colors.gold", Color.yellow))
                        Text(L(pack.name))
                            .font(theme.font(.bodyBold, size: 16))
                            .foregroundStyle(theme.color(.text))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        priceButton(pack.kind, width: nil)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func coinsIn(_ kind: ProductKind) -> Int {
        let rules = services.config.values.economy
        switch kind {
        case .coinsSmall: return rules.coinPackSmall
        case .coinsMedium: return rules.coinPackMedium
        case .coinsLarge: return rules.coinPackLarge
        case .passMonthly, .passYearly, .removeAds: return 0
        }
    }

    private var offlineNote: some View {
        // Apple answered but has no products: that is not the player's internet (R01 B-039).
        let text = store.hasNoProducts ? LMoney("shop.closed") : LMoney("shop.offline")
        return Group {
            if !text.isEmpty {
                Text(text)
                    .font(theme.font(.bodyBold, size: 15))
                    .foregroundStyle(theme.color(.textSoft))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var freeCoinsCard: some View {
        let left = economy.freeCoinsLeft(perDay: BooRules.freeCoinsPerDay)
        return MoneyCard {
            HStack(spacing: 12) {
                Image("icon_coin").resizable().scaledToFit().frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("shop.free"))
                        .font(theme.font(.bodyBold, size: 18))
                        .foregroundStyle(theme.color(.text))
                    Text(left > 0 ? L("gift.coins", n: BooRules.freeCoins) : L("home.done"))
                        .font(theme.font(.body, size: 15))
                        .foregroundStyle(theme.color(.textSoft))
                }
                Spacer(minLength: 4)
                Button {
                    Task { await watchForFreeCoins() }
                } label: {
                    HStack(spacing: 6) {
                        Image("icon_video").resizable().scaledToFit().frame(width: 26, height: 26)
                        Text(L("btn.watch"))
                    }
                }
                .buttonStyle(MoneyButtonStyle(theme: theme, kind: .teal, height: 48, fontSize: 18))
                .disabled(left == 0 || isBusy)
                .opacity(left == 0 || isBusy ? 0.5 : 1)
                .accessibilityLabel("\(L("btn.watch")), \(L("gift.coins", n: BooRules.freeCoins))")
            }
        }
    }

    // MARK: Boosters

    private var boostersCard: some View {
        MoneyCard(padding: 0) {
            VStack(spacing: 0) {
                boosterRow(image: "icon_bulb", title: L("shop.hints"), price: economy.hintPackPrice) {
                    buyBoosters(isHints: true)
                }
                MoneyDivider()
                boosterRow(image: "icon_jar_plus", title: L("shop.jar3"), price: economy.jarPackPrice) {
                    buyBoosters(isHints: false)
                }
            }
        }
    }

    private func boosterRow(image: String, title: String, price: Int, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(image).resizable().scaledToFit().frame(width: 52, height: 52)
            Text(title)
                .font(theme.font(.bodyBold, size: 19))
                .foregroundStyle(theme.color(.text))
            Spacer(minLength: 4)
            coinButton(price: price, action: action)
        }
        .padding(14)
    }

    private func coinButton(price: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image("icon_coin").resizable().scaledToFit().frame(width: 24, height: 24)
                Text(verbatim: String(price)).monospacedDigit()
            }
        }
        .buttonStyle(MoneyButtonStyle(theme: theme, kind: .primary, height: 48, fontSize: 19))
        .accessibilityLabel("\(price)")
    }

    // MARK: Jar styles

    private var jarStyles: some View {
        let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10),
                       GridItem(.flexible(), spacing: 10)]
        let progress = BooPerks.progress(save)
        return LazyVGrid(columns: columns, spacing: 10) {
            ForEach(styles, id: \.self) { style in
                MoneyCard(padding: 8) {
                    VStack(spacing: 6) {
                        jarPicture(style).frame(height: 96)
                        Text(L("jar.\(style)"))
                            .font(theme.font(.bodyBold, size: 15))
                            .foregroundStyle(theme.color(.text))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        jarButton(style, progress: progress)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func jarPicture(_ style: String) -> some View {
        ZStack {
            Image("jar_\(style)_4_back").resizable().scaledToFit()
            Image("jar_\(style)_4_front").resizable().scaledToFit()
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func jarButton(_ style: String, progress: BooProgress) -> some View {
        if progress.jarStyle == style {
            Text(L("btn.using"))
                .font(theme.font(.bodyBold, size: 16))
                .foregroundStyle(theme.moneyColor("kit.success", Color.green))
                .frame(height: 48)
        } else if BooPerks.isOwned(style, progress: progress, isPass: store.isPass) {
            Button(L("btn.use")) {
                tapSound()
                BooPerks.use(style, save: save, isPass: store.isPass)
            }
            .buttonStyle(MoneyButtonStyle(theme: theme, kind: .teal, height: 44, fontSize: 17))
        } else if BooPerks.isPassStyle(style) {
            Button {
                tapSound()
                nav.show(.pass(from: "jar_\(style)"))
            } label: {
                HStack(spacing: 3) {
                    Image("icon_crown").resizable().scaledToFit().frame(width: 18, height: 18)
                    Text(L("shop.passonly"))
                }
            }
            .buttonStyle(MoneyButtonStyle(theme: theme, kind: .violet, height: 44, fontSize: 14, side: 6))
        } else {
            coinButton(price: BooRules.jarPrices[style] ?? 0) { buyStyle(style) }
        }
    }

    private func buyStyle(_ style: String) {
        let price = BooRules.jarPrices[style] ?? 0
        guard price > 0 else { return }
        if BooPerks.buy(style, price: price, economy: economy, save: save) {
            services.audio.play(.coin)
            services.haptics.success()
            toast.show(L("toast.bought"))
        } else if !BooPerks.isTryOutUsed(save: save) {
            tapSound()
            tryOffer = style
        } else {
            services.haptics.mistake()
            toast.show(L("toast.nocoins"))
        }
    }

    /// Once in a lifetime: watch a video, play the next level with this style (MONETIZATION.md "Jar style").
    private func tryOutPanel(_ style: String) -> some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
                .onTapGesture { tryOffer = nil }
            VStack(spacing: 14) {
                Text(L("jar.\(style)"))
                    .font(theme.font(.display, size: 25))
                    .foregroundStyle(theme.color(.text))
                jarPicture(style).frame(height: 170)
                Text(L("toast.nocoins"))
                    .font(theme.font(.body, size: 15))
                    .foregroundStyle(theme.color(.textSoft))
                Button {
                    Task { await tryOut(style) }
                } label: {
                    HStack(spacing: 8) {
                        Image("icon_video").resizable().scaledToFit().frame(width: 28, height: 28)
                        Text(L("btn.try"))
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(MoneyButtonStyle(theme: theme, kind: .teal, height: 58, fontSize: 21))
                .disabled(isBusy)
                .opacity(isBusy ? 0.5 : 1)
                Button(L("btn.close")) { tryOffer = nil }
                    .font(theme.font(.bodyBold, size: 17))
                    .foregroundStyle(theme.color(.textSoft))
                    .frame(minHeight: 44)
            }
            .padding(22)
            .frame(maxWidth: 352)
            .background(
                RoundedRectangle(cornerRadius: 34, style: .continuous)
                    .fill(LinearGradient(
                        colors: [
                            theme.moneyColor("colors.panelTop", Color.purple),
                            theme.moneyColor("colors.panelBottom", Color.purple)
                        ],
                        startPoint: .top, endPoint: .bottom))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 34, style: .continuous)
                    .stroke(theme.moneyColor("colors.panelBorder", Color.purple), lineWidth: 3)
            )
            .padding(.horizontal, 20)
        }
    }

    private func tryOut(_ style: String) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        services.analytics.log(.rewardedOffered(placement: RewardedPlacement.skinTryOut.rawValue))
        let outcome = await services.watchRewarded(.skinTryOut)
        switch outcome {
        case .earned:
            tryOffer = nil
            BooPerks.startTryOut(style, save: save)
            let next = min(300, max(1, save.data.highestLevelFinished + 1))
            nav.play(level: next)
        case .closedEarly:
            toast.show(BooPlayCopy.closedEarly)
        case .notAvailable:
            toast.show(LMoney("ad.none"))
        }
    }

    // MARK: Actions

    private func priceButton(_ kind: ProductKind, width: CGFloat?) -> some View {
        Button {
            Task { await buy(kind) }
        } label: {
            Group {
                if let product = store.products[kind] {
                    Text(product.displayPrice)
                } else if store.isLoadingProducts {
                    ProgressView().tint(theme.moneyColor("colors.button.primary.text", Color.black))
                } else {
                    Text(L("btn.retry"))
                }
            }
            .frame(minWidth: width)
        }
        .buttonStyle(MoneyButtonStyle(theme: theme, kind: .primary, height: 48, fontSize: 18))
        .disabled(store.isPurchasing)
    }

    private func buy(_ kind: ProductKind) async {
        tapSound()
        guard store.products[kind] != nil else {
            await store.loadProducts()
            return
        }
        switch await store.buy(kind) {
        case .success:
            services.audio.play(.coin)
            services.haptics.success()
            toast.show(L("toast.bought"))
        case .pending:
            toast.show(LMoney("shop.pending"))
        case .cancelled:
            break
        case .failed:
            toast.show(LMoney("shop.failed"))
        }
    }

    private func restore() async {
        tapSound()
        let found = await store.restore()
        if !found, store.wasRestoreCancelled { return }
        toast.show(found ? L("toast.restored") : LMoney(store.wasRestoreOffline ? "shop.offline" : "shop.restore.none"))
    }

    private func watchForFreeCoins() async {
        guard !isBusy, economy.freeCoinsLeft(perDay: BooRules.freeCoinsPerDay) > 0 else { return }
        isBusy = true
        defer { isBusy = false }
        tapSound()
        services.analytics.log(.rewardedOffered(placement: RewardedPlacement.freeCoins.rawValue))
        switch await services.watchRewarded(.freeCoins) {
        case .earned:
            let paid = economy.claimFreeCoins(BooRules.freeCoins, perDay: BooRules.freeCoinsPerDay)
            if paid > 0 {
                services.audio.play(.coin)
                toast.show(L("toast.coins", n: paid))
            }
        case .closedEarly:
            toast.show(BooPlayCopy.closedEarly)
        case .notAvailable:
            toast.show(LMoney("ad.none"))
        }
    }

    private func buyBoosters(isHints: Bool) {
        let ok = isHints ? economy.buyHintPack() : economy.buyJarPack()
        if ok {
            services.audio.play(.coin)
            services.haptics.success()
            toast.show(isHints ? L("shop.hints") : L("shop.jar3"))
        } else {
            services.haptics.mistake()
            toast.show(L("toast.nocoins"))
        }
    }

    private func tapSound() {
        services.audio.play(.button)
        services.haptics.tap()
    }
}
