import Combine
import Foundation
import StoreKit

/// The products of every game. The full ID is "<ProductPrefix>.<rawValue>", for example "com.studio.slurp.pass.yearly".
/// Use the same IDs in App Store Connect and in Products.storekit.
enum ProductKind: String, CaseIterable {
    case passMonthly = "pass.monthly"
    case passYearly = "pass.yearly"
    case removeAds = "removeads.forever"
    case coinsSmall = "coins.small"
    case coinsMedium = "coins.medium"
    case coinsLarge = "coins.large"

    var isCoinPack: Bool {
        switch self {
        case .coinsSmall, .coinsMedium, .coinsLarge: return true
        case .passMonthly, .passYearly, .removeAds: return false
        }
    }
}

enum PurchaseOutcome: Equatable {
    case success
    /// Waiting for a parent's approval or a bank check. It arrives later through Transaction.updates.
    case pending
    case cancelled
    case failed
}

/// StoreKit 2: products, purchases, entitlements and restore. No server needed.
@MainActor
final class Store: ObservableObject {
    @Published private(set) var products: [ProductKind: Product] = [:]
    @Published private(set) var isLoadingProducts = false
    @Published private(set) var isPass: Bool
    @Published private(set) var hasRemoveAds: Bool
    /// True only if Apple says this account may still have the free trial.
    @Published private(set) var isTrialAvailable = false
    @Published private(set) var isPurchasing = false
    /// Apple answered, but knows none of the products (not made or not approved yet). Not an internet problem (R01 B-039).
    @Published private(set) var hasNoProducts = false

    /// Pays out coins for a transaction, once. Must return true only when the coins are saved.
    var onCoinPurchase: ((ProductKind, String) -> Bool)?

    private let prefix: String
    private let analytics: AnalyticsLogging
    private var updatesTask: Task<Void, Never>?
    private var purchaseNumber = 0
    private var checksStarted = 0
    private var lastCheckUsed = 0

    #if DEBUG
    /// Tests: the first purchase after the start never gets an answer from iOS.
    private static var hangsOnce = ProcessInfo.processInfo.arguments.contains("-purchaseHangs")
    #endif

    private static let passKey = "cached_is_pass"
    private static let removeAdsKey = "cached_remove_ads"

    init(productPrefix: String, analytics: AnalyticsLogging) {
        prefix = productPrefix
        self.analytics = analytics
        // The last known answer, so a paying player never sees an ad in the first second. Checked again in start().
        isPass = UserDefaults.standard.bool(forKey: Store.passKey)
        hasRemoveAds = UserDefaults.standard.bool(forKey: Store.removeAdsKey)
    }

    var isAdFree: Bool { return isPass || hasRemoveAds }

    /// Call once at launch, after `onCoinPurchase` is set.
    func start() {
        guard updatesTask == nil else { return }
        updatesTask = Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                await self?.handle(result)
            }
        }
        Task { [weak self] in
            await self?.finishOpenTransactions()
            await self?.refreshEntitlements()
            await self?.loadProducts()
        }
    }

    func productID(_ kind: ProductKind) -> String {
        return "\(prefix).\(kind.rawValue)"
    }

    private func matchKind(_ id: String) -> ProductKind? {
        return ProductKind.allCases.first { productID($0) == id }
    }

    // MARK: Products

    func loadProducts() async {
        guard !isLoadingProducts else { return }
        isLoadingProducts = true
        defer { isLoadingProducts = false }
        do {
            let ids = ProductKind.allCases.map { productID($0) }
            let loaded = try await Product.products(for: ids)
            var result: [ProductKind: Product] = [:]
            for product in loaded {
                if let kind = matchKind(product.id) {
                    result[kind] = product
                }
            }
            products = result
            hasNoProducts = result.isEmpty
            await refreshTrial()
        } catch {
            hasNoProducts = false
            // Offline. The paywall shows a "Try again" button while `products` is empty.
        }
    }

    private func refreshTrial() async {
        guard let subscription = products[.passYearly]?.subscription,
              subscription.introductoryOffer?.paymentMode == .freeTrial else {
            isTrialAvailable = false
            return
        }
        isTrialAvailable = await subscription.isEligibleForIntroOffer
    }

    // MARK: Buying

    func buy(_ kind: ProductKind) async -> PurchaseOutcome {
        guard !isPurchasing, let product = products[kind] else { return .failed }
        isPurchasing = true
        purchaseNumber += 1
        let number = purchaseNumber
        defer { if number == purchaseNumber { isPurchasing = false } }
        // iOS sometimes never answers. Then the next purchase must be possible without closing the app. An answer that
        // still comes is handled as usual, here or through Transaction.updates.
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 60_000_000_000)
            if let self = self, number == self.purchaseNumber { self.isPurchasing = false }
        }
        analytics.log(.purchaseStarted(product: kind.rawValue))

        let outcome: PurchaseOutcome
        do {
            #if DEBUG
            if Store.hangsOnce {
                Store.hangsOnce = false
                try await Task.sleep(nanoseconds: 3_600_000_000_000)
            }
            #endif
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                outcome = await handle(verification) ? .success : .failed
            case .pending:
                outcome = .pending
            case .userCancelled:
                outcome = .cancelled
            @unknown default:
                outcome = .failed
            }
        } catch {
            outcome = .failed
        }
        analytics.log(.purchaseFinished(product: kind.rawValue, result: String(describing: outcome)))
        return outcome
    }

    /// True after a restore that the player stopped at Apple's sign-in: then say nothing (R01-04).
    private(set) var wasRestoreCancelled = false
    /// Apple could not be reached: "nothing to restore" would be wrong (R03-17).
    private(set) var wasRestoreOffline = false

    /// For the Restore button. Apple may ask for the password. Returns true if something was found.
    func restore() async -> Bool {
        wasRestoreCancelled = false
        wasRestoreOffline = false
        do {
            try await AppStore.sync()
        } catch StoreKitError.userCancelled {
            wasRestoreCancelled = true
        } catch {
            // Still check what this phone knows.
            wasRestoreOffline = true
        }
        await finishOpenTransactions()
        await refreshEntitlements()
        return isAdFree
    }

    // MARK: Transactions

    /// Returns true if the purchase was genuine and has been delivered.
    @discardableResult
    private func handle(_ result: VerificationResult<StoreKit.Transaction>) async -> Bool {
        guard case .verified(let transaction) = result else { return false }

        guard let kind = matchKind(transaction.productID) else {
            // Not one of ours (for example a product removed in a later version). Leave it alone.
            return false
        }

        if kind.isCoinPack {
            if transaction.revocationDate == nil {
                let isSaved = onCoinPurchase?(kind, String(transaction.id)) ?? false
                // Not finished on purpose: StoreKit sends it again at the next launch.
                guard isSaved else { return false }
            }
            await transaction.finish()
            return true
        }

        await transaction.finish()
        await refreshEntitlements()
        return true
    }

    private func finishOpenTransactions() async {
        for await result in StoreKit.Transaction.unfinished {
            await handle(result)
        }
    }

    /// Call at launch and whenever the app becomes active: a subscription can end while the app sleeps.
    func refreshEntitlements() async {
        checksStarted += 1
        let check = checksStarted
        var pass = false
        var forever = false
        for await result in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let transaction) = result, transaction.revocationDate == nil else { continue }
            switch matchKind(transaction.productID) {
            case .some(.passMonthly), .some(.passYearly):
                pass = true
            case .some(.removeAds):
                forever = true
            case .some(.coinsSmall), .some(.coinsMedium), .some(.coinsLarge), .none:
                break
            }
        }
        // Coming back from Apple's purchase window starts one check, the purchase itself another. The older one may not
        // know the purchase yet: when it ends last, it does not count.
        guard check > lastCheckUsed else { return }
        lastCheckUsed = check
        if isPass != pass { isPass = pass }
        if hasRemoveAds != forever { hasRemoveAds = forever }
        UserDefaults.standard.set(pass, forKey: Store.passKey)
        UserDefaults.standard.set(forever, forKey: Store.removeAdsKey)
        // A trial that was used in the meantime must not be offered again (R03-11).
        if !products.isEmpty { await refreshTrial() }
    }
}

// MARK: Texts for the paywall

extension Product.SubscriptionPeriod {
    /// "7 days", "1 month", "1 year". A week is written in days, which is how the trial is described everywhere.
    var plainText: String {
        switch unit {
        case .day: return value == 1 ? "1 day" : "\(value) days"
        case .week: return "\(value * 7) days"
        case .month: return value == 1 ? "1 month" : "\(value) months"
        case .year: return value == 1 ? "1 year" : "\(value) years"
        @unknown default: return "\(value)"
        }
    }

    /// "month" or "year", for "€7.99 per month".
    var perText: String {
        switch unit {
        case .day: return value == 1 ? "day" : "\(value) days"
        case .week: return value == 1 ? "week" : "\(value) weeks"
        case .month: return value == 1 ? "month" : "\(value) months"
        case .year: return value == 1 ? "year" : "\(value) years"
        @unknown default: return "period"
        }
    }
}
