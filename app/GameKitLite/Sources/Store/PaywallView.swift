import StoreKit
import SwiftUI

/// The "Remove ads" screen. Colors, radii and fonts come from Theme, art from the asset name.
/// What App Review looks for is all here: price, period, trial terms, renewal terms, Restore, Terms, Privacy,
/// and a close button that is visible from the first moment.
struct PaywallView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss

    private let termsURL: URL?
    private let privacyURL: URL?
    private let heroImage: String
    private let benefits: [String]

    /// Every benefit listed must exist in the game, or App Review will reject the subscription.
    static let standardBenefits: [String] = [
        "No banners and no ads between levels",
        "3 free hints every day",
        "A coin gift every day",
        "Exclusive pass skins"
    ]

    private enum Choice: Hashable {
        case yearly, monthly, forever

        var product: ProductKind {
            switch self {
            case .yearly: return .passYearly
            case .monthly: return .passMonthly
            case .forever: return .removeAds
            }
        }
    }

    @State private var choice: Choice = .yearly
    @State private var message: String?
    @State private var isRestoring = false

    /// - Parameter heroImage: name of the crown or mascot image in the asset catalog.
    init(
        termsURL: URL?,
        privacyURL: URL?,
        heroImage: String = "pass_hero",
        benefits: [String] = PaywallView.standardBenefits
    ) {
        self.termsURL = termsURL
        self.privacyURL = privacyURL
        self.heroImage = heroImage
        self.benefits = benefits
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            theme.color(.background).ignoresSafeArea()

            ScrollView {
                VStack(spacing: 18) {
                    header
                    benefitList
                    if store.products.isEmpty {
                        unavailable
                    } else {
                        plans
                        buyArea
                    }
                    footer
                }
                .padding(.horizontal, 20)
                .padding(.top, 56)
                .padding(.bottom, 24)
            }

            closeButton
        }
        .task {
            if store.products.isEmpty {
                await store.loadProducts()
            }
        }
        .alert(
            "No-Ads Pass",
            isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } }),
            presenting: message
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { text in
            Text(text)
        }
    }

    // MARK: Parts

    private var closeButton: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 17, weight: .heavy))
                .foregroundStyle(theme.color(.text))
                .frame(width: 44, height: 44)
                .background(Circle().fill(theme.color(.card)))
        }
        .accessibilityLabel("Close")
        .padding(12)
    }

    private var header: some View {
        VStack(spacing: 8) {
            Image(heroImage)
                .resizable()
                .scaledToFit()
                .frame(height: 150)
                .accessibilityHidden(true)
            Text("Play without ads")
                .font(theme.font(.display, size: 34))
                .foregroundStyle(theme.color(.text))
                .multilineTextAlignment(.center)
        }
    }

    private var benefitList: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(benefits, id: \.self) { line in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(theme.color(.success))
                        .accessibilityHidden(true)
                    Text(line)
                        .font(theme.font(.body, size: 17))
                        .foregroundStyle(theme.color(.text))
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: theme.radius, style: .continuous).fill(theme.color(.card)))
    }

    private var plans: some View {
        VStack(spacing: 12) {
            if let product = store.products[.passYearly] {
                planRow(.yearly, title: "Pass, yearly", product: product,
                        note: store.isTrialAvailable ? "\(trialText(product)) free first" : "Everything above")
            }
            if let product = store.products[.passMonthly] {
                planRow(.monthly, title: "Pass, monthly", product: product, note: "Everything above")
            }
            if let product = store.products[.removeAds] {
                planRow(.forever, title: "Remove ads forever", product: product,
                        note: "Only removes banners and ads between levels. No daily extras.")
            }
        }
    }

    private func planRow(_ item: Choice, title: String, product: Product, note: String) -> some View {
        let isSelected = choice == item
        return Button {
            choice = item
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(theme.color(isSelected ? .accent : .textSoft))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(theme.font(.bodyBold, size: 17))
                        .foregroundStyle(theme.color(.text))
                    Text(note)
                        .font(theme.font(.body, size: 14))
                        .foregroundStyle(theme.color(.textSoft))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 0) {
                    Text(product.displayPrice)
                        .font(theme.font(.bodyBold, size: 20))
                        .foregroundStyle(theme.color(.text))
                    Text(periodText(product))
                        .font(theme.font(.body, size: 13))
                        .foregroundStyle(theme.color(.textSoft))
                }
            }
            .multilineTextAlignment(.leading)
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(RoundedRectangle(cornerRadius: theme.radius, style: .continuous).fill(theme.color(.card)))
            .overlay(
                RoundedRectangle(cornerRadius: theme.radius, style: .continuous)
                    .strokeBorder(theme.color(isSelected ? .accent : .card), lineWidth: 3)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var buyArea: some View {
        VStack(spacing: 10) {
            Button {
                Task { await buy() }
            } label: {
                Group {
                    if store.isPurchasing {
                        ProgressView()
                    } else {
                        Text(buttonText)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(GlossyButtonStyle(theme: theme))
            .disabled(store.isPurchasing || store.products[choice.product] == nil)

            Text(termsText)
                .font(theme.font(.body, size: 14))
                .foregroundStyle(theme.color(.text))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var unavailable: some View {
        VStack(spacing: 12) {
            if store.isLoadingProducts {
                ProgressView()
            } else {
                Text("The App Store did not answer. Check your connection.")
                    .font(theme.font(.body, size: 16))
                    .foregroundStyle(theme.color(.text))
                    .multilineTextAlignment(.center)
                Button("Try again") {
                    Task { await store.loadProducts() }
                }
                .buttonStyle(GlossyButtonStyle(theme: theme))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 140)
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Button("Restore") {
                Task { await restore() }
            }
            .frame(minWidth: 88, minHeight: 44)
            .disabled(isRestoring)
            if let url = termsURL {
                Link("Terms", destination: url).frame(minWidth: 88, minHeight: 44)
            }
            if let url = privacyURL {
                Link("Privacy", destination: url).frame(minWidth: 88, minHeight: 44)
            }
        }
        .font(theme.font(.bodyBold, size: 15))
        .tint(theme.color(.text))
    }

    // MARK: Texts

    private func periodText(_ product: Product) -> String {
        guard let period = product.subscription?.subscriptionPeriod else { return "one time" }
        return "per \(period.perText)"
    }

    private func trialText(_ product: Product) -> String {
        return product.subscription?.introductoryOffer?.period.plainText ?? ""
    }

    private var isTrialChoice: Bool {
        return choice == .yearly && store.isTrialAvailable
    }

    private var buttonText: String {
        if isTrialChoice, let product = store.products[.passYearly] {
            return "Try \(trialText(product)) free"
        }
        return choice == .forever ? "Buy once" : "Subscribe"
    }

    private var termsText: String {
        guard let product = store.products[choice.product] else { return "" }
        guard let period = product.subscription?.subscriptionPeriod else {
            return "\(product.displayPrice), paid once. No subscription."
        }
        let price = "\(product.displayPrice) per \(period.perText)"
        let cancel = "Renews automatically until you cancel. Cancel in Settings at least 24 hours before the period ends."
        if isTrialChoice {
            return "\(trialText(product)) free, then \(price). \(cancel)"
        }
        return "\(price). \(cancel)"
    }

    // MARK: Actions

    private func buy() async {
        switch await store.buy(choice.product) {
        case .success:
            dismiss()
        case .pending:
            message = "Your purchase is waiting for approval. It will start by itself once it is approved."
        case .cancelled:
            break
        case .failed:
            message = "The purchase did not go through. You can try again."
        }
    }

    private func restore() async {
        isRestoring = true
        let found = await store.restore()
        isRestoring = false
        if found {
            dismiss()
        } else {
            message = "No earlier purchase was found for this Apple Account."
        }
    }
}
