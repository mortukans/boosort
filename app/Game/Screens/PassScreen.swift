import StoreKit
import SwiftUI

/// Screen 24, No-Ads Pass, shown as a sheet (BooSheet.pass(from:)). Close button from the first moment, two plans,
/// renewal terms, Remove Ads once, restore, Terms and Privacy. Closing returns to exactly where it was opened.
///
/// Every price, the trial length, the monthly equivalent and the "Save" percentage come from StoreKit. The words come
/// from strings.en.json; the design's example prices in those strings are replaced with the StoreKit ones.
struct BooPassScreen: View {
    @EnvironmentObject var nav: BooNav
    @EnvironmentObject var services: GameServices
    let from: String

    init(from: String) {
        self.from = from
    }

    var body: some View {
        BooPassBody(nav: nav, services: services, store: services.store, from: from)
    }
}

private struct BooPassBody: View {
    let nav: BooNav
    let services: GameServices
    @ObservedObject var store: Store
    let from: String

    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    @StateObject private var toast = MoneyToastModel()
    @State private var yearly = true
    @State private var didLog = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            MoneyBackground(image: "bg_tower", shade: 0.5)
            GeometryReader { geometry in
                let small = geometry.size.height < 700
                // 390 x 844: with prices everything up to the links must fit in the first view (R01 B-049).
                let tight = geometry.size.height < 800
                ScrollView(showsIndicators: false) {
                    VStack(spacing: tight ? 8 : 12) {
                        hero(small: small)
                        VStack(spacing: 2) {
                            Text(L("pass.title"))
                                .font(theme.font(.display, size: small ? 28 : 34))
                                .foregroundStyle(theme.color(.text))
                                .shadow(color: Color.black.opacity(0.45), radius: 0, x: 0, y: 3)
                            Text(store.isPass ? L("pass.active") : L("pass.sub"))
                                .font(theme.font(.bodyBold, size: small ? 15 : 17))
                                .foregroundStyle(theme.color(.text))
                        }
                        benefits(small: small)
                        if !store.isPass {
                            plans
                        }
                        cta
                        if !store.isPass {
                            Text(legalText)
                                .font(theme.font(.body, size: 12.5))
                                .foregroundStyle(theme.color(.textSoft))
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if !store.isPass, !store.hasRemoveAds, let once = onceText {
                            Button(once) { Task { await buy(.removeAds) } }
                                .font(theme.font(.bodyBold, size: 15))
                                .foregroundStyle(theme.moneyColor("colors.gold", Color.yellow))
                                .underline()
                                .multilineTextAlignment(.center)
                                .frame(minHeight: tight ? 30 : 44)
                                .disabled(store.isPurchasing)
                        }
                        links
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, tight ? 14 : 56)
                    .padding(.bottom, tight ? 4 : 20)
                    .frame(maxWidth: 440)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: geometry.size.height)
                }
            }
            MoneyIconButton(systemName: "xmark", label: L("btn.close")) { close() }
                .padding(.leading, 14)
                .padding(.top, 4)
            if let text = toast.text {
                VStack {
                    Spacer()
                    MoneyToast(text: text).padding(.bottom, 30)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .onAppear {
            guard !didLog else { return }
            didLog = true
            services.analytics.log(.paywallShown(from: from))
            if from == "auto" {
                services.director.markPassAutoOpened()
            }
            if store.products.isEmpty, !store.isLoadingProducts {
                Task { await store.loadProducts() }
            }
        }
    }

    // MARK: Parts

    private func hero(small: Bool) -> some View {
        // As large as in the design, so the terms and the links are in the first view (R01 B-049).
        let big: CGFloat = small ? 56 : 100
        let side: CGFloat = small ? 40 : 68
        return ZStack {
            Circle()
                .fill(RadialGradient(
                    colors: [theme.moneyColor("colors.gold", Color.yellow).opacity(0.45), Color.clear],
                    center: .center, startRadius: 4, endRadius: big))
                .frame(width: big * 2, height: big * 2)
            HStack(alignment: .bottom, spacing: small ? 2 : 6) {
                Image("ghost_rosie_free_idle").resizable().scaledToFit().frame(height: side)
                // Rex wears a crown already.
                Image("ghost_rex_free_happy").resizable().scaledToFit().frame(height: big)
                Image("ghost_fizz_free_happy").resizable().scaledToFit().frame(height: side)
            }
        }
        .frame(height: big + 20)
        .accessibilityHidden(true)
    }

    private func benefits(small: Bool) -> some View {
        let rows: [(String, String)] = [
            ("icon_noads", "pass.b1"), ("icon_bulb", "pass.b2"), ("icon_coin", "pass.b3"), ("icon_crown", "pass.b4")
        ]
        return MoneyCard(padding: small ? 10 : 14) {
            VStack(alignment: .leading, spacing: small ? 4 : 8) {
                ForEach(0..<rows.count, id: \.self) { index in
                    HStack(spacing: 12) {
                        Image(rows[index].0).resizable().scaledToFit().frame(width: small ? 28 : 36, height: small ? 28 : 36)
                        Text(L(rows[index].1))
                            .font(theme.font(.bodyBold, size: small ? 15 : 17))
                            .foregroundStyle(theme.color(.text))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }
            }
        }
    }

    private var plans: some View {
        VStack(spacing: 10) {
            planButton(isYear: true, title: yearPriceText, sub: yearSubText, tag: saveText)
            planButton(isYear: false, title: monthPriceText, sub: L("pass.month.sub"), tag: nil)
        }
    }

    private func planButton(isYear: Bool, title: String, sub: String, tag: String?) -> some View {
        let isOn = yearly == isYear
        let gold = theme.moneyColor("colors.gold", Color.yellow)
        return Button {
            services.audio.play(.button)
            services.haptics.tap()
            yearly = isYear
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    Circle().stroke(isOn ? gold : theme.moneyColor("colors.textSoft", Color.white), lineWidth: 4)
                        .frame(width: 30, height: 30)
                    if isOn {
                        Circle().fill(gold).frame(width: 18, height: 18)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(theme.font(.display, size: 22))
                        .foregroundStyle(theme.color(.text))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(sub)
                        .font(theme.font(.body, size: 15))
                        .foregroundStyle(theme.color(.text))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, BooPhone.isShort ? 8 : 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(isOn
                        ? theme.moneyColor("colors.button.violet.bottom", Color.purple)
                        : theme.moneyColor("colors.panelBottom", Color.purple).opacity(0.8))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(isOn ? gold : theme.moneyColor("colors.line", Color.purple), lineWidth: isOn ? 3 : 2)
            )
            .overlay(alignment: .topTrailing) {
                if let tag = tag, !tag.isEmpty {
                    Text(tag)
                        .font(theme.font(.bodyBold, size: 14))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(theme.moneyColor("colors.badge", Color.pink)))
                        .offset(x: -10, y: -12)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
    }

    private var cta: some View {
        Button {
            Task { await buy(yearly ? .passYearly : .passMonthly) }
        } label: {
            Group {
                if store.isPurchasing || (store.isLoadingProducts && store.products.isEmpty) {
                    ProgressView().tint(theme.moneyColor("colors.button.primary.text", Color.black))
                } else {
                    Text(ctaText)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(MoneyButtonStyle(theme: theme, kind: .primary, height: 62, fontSize: 24))
        .disabled(store.isPass || store.isPurchasing)
        .padding(.top, 4)
    }

    private var links: some View {
        HStack(spacing: 30) {
            Button(L("pass.restore")) { Task { await restore() } }
            if let url = services.appConfig.termsURL {
                Button(L("pass.terms")) { openURL(url) }
            }
            if let url = services.appConfig.privacyURL {
                Button(L("pass.privacy")) { openURL(url) }
            }
        }
        .font(theme.font(.bodyBold, size: 16))
        .foregroundStyle(theme.color(.text))
        .underline()
        .frame(minHeight: 44)
    }

    // MARK: Texts with StoreKit prices

    private var yearProduct: Product? { return store.products[.passYearly] }
    private var monthProduct: Product? { return store.products[.passMonthly] }

    /// The trial is shown only to accounts Apple says may still have it.
    private var trialDays: Int? {
        guard store.isTrialAvailable,
              let offer = yearProduct?.subscription?.introductoryOffer,
              offer.paymentMode == .freeTrial else { return nil }
        switch offer.period.unit {
        case .day: return offer.period.value
        case .week: return offer.period.value * 7
        default: return nil
        }
    }

    private var yearPriceText: String {
        return PassPriceText.price(in: L("pass.year.price"), with: yearProduct?.displayPrice)
    }

    private var monthPriceText: String {
        return PassPriceText.price(in: L("pass.month.price"), with: monthProduct?.displayPrice)
    }

    private var yearSubText: String {
        var text = L("pass.year.sub")
        if let days = trialDays {
            text = PassPriceText.days(in: text, with: days)
        } else {
            text = PassPriceText.dropFirstSentence(text)
        }
        var perMonth: String?
        if let product = yearProduct {
            perMonth = (product.price / Decimal(12)).formatted(product.priceFormatStyle)
        }
        return PassPriceText.price(in: text, with: perMonth)
    }

    private var saveText: String? {
        guard let year = yearProduct, let month = monthProduct else { return nil }
        let y = NSDecimalNumber(decimal: year.price).doubleValue
        let m = NSDecimalNumber(decimal: month.price).doubleValue
        guard m > 0, y > 0, y < m * 12 else { return nil }
        let percent = Int(((1 - y / (m * 12)) * 100).rounded(.down))
        return PassPriceText.percent(in: L("pass.save"), with: percent)
    }

    private var ctaText: String {
        if store.isPass { return L("pass.owned") }
        if store.products.isEmpty, !store.isLoadingProducts { return L("btn.retry") }
        if yearly, let days = trialDays {
            return PassPriceText.days(in: L("pass.cta.year"), with: days)
        }
        return L("pass.cta.month")
    }

    private var legalText: String {
        if !yearly {
            return PassPriceText.price(in: L("pass.legal.month"), with: monthProduct?.displayPrice)
        }
        var text = L("pass.legal.year")
        if let days = trialDays {
            text = PassPriceText.days(in: text, with: days)
        } else {
            text = PassPriceText.dropTrialLead(text)
        }
        return PassPriceText.price(in: text, with: yearProduct?.displayPrice)
    }

    private var onceText: String? {
        guard let price = store.products[.removeAds]?.displayPrice else { return nil }
        return PassPriceText.price(in: L("pass.once"), with: price)
    }

    // MARK: Actions

    private func close() {
        services.audio.play(.button)
        services.haptics.tap()
        nav.dismissSheet()
    }

    /// After a purchase or Restore. The player may have closed this screen meanwhile: never close another one.
    private func closeIfOpen() async {
        try? await Task.sleep(nanoseconds: 900_000_000)
        if nav.sheet == .pass(from: from) { nav.dismissSheet() }
    }

    private func buy(_ kind: ProductKind) async {
        services.audio.play(.button)
        services.haptics.tap()
        guard store.products[kind] != nil else {
            await store.loadProducts()
            // Say why there is still no price (R03-18).
            if store.products[kind] == nil { toast.show(LMoney(store.hasNoProducts ? "shop.closed" : "shop.offline")) }
            return
        }
        switch await store.buy(kind) {
        case .success:
            services.haptics.success()
            toast.show(L("toast.bought"))
            await closeIfOpen()
        case .pending:
            toast.show(LMoney("shop.pending"))
        case .cancelled:
            break
        case .failed:
            toast.show(LMoney("shop.failed"))
        }
    }

    private func restore() async {
        services.audio.play(.button)
        let found = await store.restore()
        if !found, store.wasRestoreCancelled { return }
        toast.show(found ? L("toast.restored") : LMoney(store.wasRestoreOffline ? "shop.offline" : "shop.restore.none"))
        if found, store.isPass {
            await closeIfOpen()
        }
    }
}

/// Puts StoreKit values into the design's English sentences. No price is ever typed in code: the sample price in
/// the string ("€49.99") is only a marker that gets replaced. Without a StoreKit price the marker is removed.
enum PassPriceText {
    private static let pricePattern = "[€$£]\\s?[0-9]+(?:[.,][0-9]+)?"

    static func price(in text: String, with price: String?) -> String {
        guard let range = text.range(of: pricePattern, options: .regularExpression) else { return text }
        var result = text
        result.replaceSubrange(range, with: price ?? "…")
        return result
    }

    static func days(in text: String, with days: Int) -> String {
        guard let range = text.range(of: "[0-9]+(?= days)", options: .regularExpression) else { return text }
        var result = text
        result.replaceSubrange(range, with: String(days))
        return result
    }

    static func percent(in text: String, with percent: Int) -> String {
        guard let range = text.range(of: "[0-9]+(?=%)", options: .regularExpression) else { return text }
        var result = text
        result.replaceSubrange(range, with: String(percent))
        return result
    }

    /// "7 days free. That is €4.17 a month" -> "That is €4.17 a month" when there is no trial.
    static func dropFirstSentence(_ text: String) -> String {
        guard let range = text.range(of: ". ") else { return text }
        return String(text[range.upperBound...])
    }

    /// "Free for 7 days, then €49.99 per year. ..." -> "€49.99 per year. ..." when there is no trial.
    static func dropTrialLead(_ text: String) -> String {
        guard let range = text.range(of: ", then ") else { return text }
        let rest = String(text[range.upperBound...])
        return rest.prefix(1).uppercased() + rest.dropFirst()
    }
}
