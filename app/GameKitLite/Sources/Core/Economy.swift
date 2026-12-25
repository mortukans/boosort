import Combine
import Foundation

enum HintSource: String {
    case passFree = "pass_free"
    case inventory
    case coins
}

/// Coins, boosters, gifts, hints and the daily puzzle streak. All amounts come from RemoteConfig.
@MainActor
final class Economy: ObservableObject {
    static let hintKey = "hint"
    /// Same name as BooRules.jarBooster.
    static let extraJarKey = "extra_jar"
    /// Small extra save data of the economy (free coins of today), kept in SaveData.blobs.
    static let extrasKey = "kit.economy"

    private let save: SaveStore
    private let config: RemoteConfig
    private let analytics: AnalyticsLogging
    private var saveWatcher: AnyCancellable?

    init(save: SaveStore, config: RemoteConfig, analytics: AnalyticsLogging) {
        self.save = save
        self.config = config
        self.analytics = analytics
        saveWatcher = save.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        if !save.data.startCoinsGiven {
            let start = config.values.economy.startCoins
            save.update { data in
                data.startCoinsGiven = true
                data.coins += start
            }
        }
    }

    private var rules: EconomyRules { return config.values.economy }

    // MARK: Coins

    var coins: Int { return save.data.coins }

    func addCoins(_ amount: Int, source: String) {
        guard amount > 0 else { return }
        save.update { $0.coins += amount }
        analytics.log(.coinsEarned(amount: amount, source: source))
    }

    func canAfford(_ amount: Int) -> Bool {
        return save.data.coins >= amount
    }

    /// Returns false and changes nothing if there are not enough coins.
    @discardableResult
    func spendCoins(_ amount: Int, item: String) -> Bool {
        guard amount >= 0, save.data.coins >= amount else { return false }
        save.update { $0.coins -= amount }
        analytics.log(.coinsSpent(amount: amount, item: item))
        return true
    }

    /// Generic names for game code: every coin that comes in goes through here (or addCoins), with a reason
    /// such as "level_win", "daily", "gift", "gift_video", "family_gift", "double_coins", "free_coins".
    func add(coins amount: Int, reason: String) {
        addCoins(amount, source: reason)
    }

    /// Every coin that goes out goes through here (or spendCoins). False and nothing changes if coins are short.
    @discardableResult
    func spend(coins amount: Int, for item: String) -> Bool {
        return spendCoins(amount, item: item)
    }

    /// Coins for a win. The first win pays in full; a replay pays only for stars that are new.
    func coinsForWin(level: Int, stars: Int) -> Int {
        let oldStars = save.data.stars[level]
        let newStars = max(0, stars - (oldStars ?? 0))
        let base = oldStars == nil ? rules.winCoins : 0
        return base + newStars * rules.coinsPerStar
    }

    /// The kit's formula (only new stars pay). Boo Sort does NOT use it: call recordJourneyWin(level:stars:coins:)
    /// with BooRules.coinsForWin instead. Kept because the kit tests use it.
    @discardableResult
    func recordJourneyWin(level: Int, stars: Int) -> Int {
        let earned = coinsForWin(level: level, stars: stars)
        save.update { data in
            data.stars[level] = max(stars, data.stars[level] ?? 0)
            data.highestLevelFinished = max(level, data.highestLevelFinished)
        }
        addCoins(earned, source: "level_win")
        return earned
    }

    /// True if this level was never won before. For BooRules.coinsForWin(stars:isFirstWin:isHard:).
    func isFirstWin(level: Int) -> Bool {
        return save.data.stars[level] == nil
    }

    /// Boo Sort's version: saves stars and progress and pays exactly `coins`, which the game works out with
    /// BooRules.coinsForWin (replay pays a third, hard levels +15). Call `isFirstWin(level:)` BEFORE this.
    /// Returns the coins paid, so the win panel can offer to double them.
    @discardableResult
    func recordJourneyWin(level: Int, stars: Int, coins: Int) -> Int {
        save.update { data in
            data.stars[level] = max(stars, data.stars[level] ?? 0)
            data.highestLevelFinished = max(level, data.highestLevelFinished)
        }
        addCoins(coins, source: "level_win")
        return max(0, coins)
    }

    /// Returns true for a new best score.
    @discardableResult
    func recordEndlessRun(mode: String, score: Int) -> Bool {
        let isBest = score > (save.data.bestScores[mode] ?? 0)
        save.update { data in
            data.endlessRunsFinished += 1
            if isBest { data.bestScores[mode] = score }
        }
        analytics.log(.endlessFinished(score: score))
        return isBest
    }

    // MARK: Boosters and hints

    func count(of booster: String) -> Int {
        return save.data.boosters[booster] ?? 0
    }

    func addBooster(_ booster: String, count: Int = 1) {
        guard count > 0 else { return }
        save.update { $0.boosters[booster, default: 0] += count }
    }

    @discardableResult
    func useBooster(_ booster: String, level: Int) -> Bool {
        guard count(of: booster) > 0 else { return false }
        save.update { $0.boosters[booster, default: 0] -= 1 }
        analytics.log(.boosterUsed(name: booster, level: level))
        return true
    }

    func freeHintsLeft(isPass: Bool, now: Date = DayClock.now) -> Int {
        guard isPass else { return 0 }
        let usedToday = save.data.freeHintsKey >= DayClock.key(for: now) ? save.data.freeHintsUsed : 0
        return max(0, rules.passFreeHintsPerDay - usedToday)
    }

    /// Takes a hint from the best source: the pass holder's free hints of today, then the hint stock.
    /// Returns nil when there is none: then open "Need more?" (buy 3 for coins with `buyHintPack()`,
    /// or one for a rewarded video). Boo Sort's design: a hint NEVER spends coins by itself.
    /// (`HintSource.coins` stays only so old callers still compile; it is never returned.)
    func useHint(level: Int, isPass: Bool, now: Date = DayClock.now) -> HintSource? {
        let source: HintSource
        if freeHintsLeft(isPass: isPass, now: now) > 0 {
            let today = DayClock.key(for: now)
            save.update { data in
                if today > data.freeHintsKey {
                    data.freeHintsKey = today
                    data.freeHintsUsed = 0
                }
                data.freeHintsUsed += 1
            }
            source = .passFree
        } else if count(of: Economy.hintKey) > 0 {
            save.update { $0.boosters[Economy.hintKey, default: 0] -= 1 }
            source = .inventory
        } else {
            return nil
        }
        analytics.log(.hintUsed(level: level, source: source.rawValue))
        return source
    }

    /// All hints the player can use now: today's free pass hints plus the stock.
    func hintsAvailable(isPass: Bool, now: Date = DayClock.now) -> Int {
        return freeHintsLeft(isPass: isPass, now: now) + count(of: Economy.hintKey)
    }

    // MARK: Packs of three (Boo Sort: 3 hints for 100, 3 extra jars for 240; prices in remote_config.json)

    var hintPackPrice: Int { return rules.hintCost }
    var jarPackPrice: Int { return rules.boosterCost }
    var packSize: Int { return max(1, rules.packSize) }

    /// Spends `hintPackPrice` and adds `packSize` hints. False and nothing changes if coins are short.
    @discardableResult
    func buyHintPack() -> Bool {
        return buyPack(Economy.hintKey, count: packSize, price: hintPackPrice)
    }

    /// Spends `jarPackPrice` and adds `packSize` extra jars. False and nothing changes if coins are short.
    @discardableResult
    func buyJarPack() -> Bool {
        return buyPack(Economy.extraJarKey, count: packSize, price: jarPackPrice)
    }

    /// Any booster pack for coins.
    @discardableResult
    func buyPack(_ booster: String, count: Int, price: Int) -> Bool {
        guard count > 0, spendCoins(price, item: "\(booster)_x\(count)") else { return false }
        addBooster(booster, count: count)
        return true
    }

    // MARK: Gifts

    func isDailyGiftReady(now: Date = DayClock.now) -> Bool {
        // Keys are "2026-12-22": later days compare as greater. A clock set back pays nothing (R01-03).
        return DayClock.key(for: now) > save.data.lastGiftKey
    }

    var nextGiftCoins: Int {
        let gifts = rules.dailyGiftCoins
        guard !gifts.isEmpty else { return 0 }
        return gifts[save.data.giftIndex % gifts.count]
    }

    /// Pays today's gift once. Returns the amount, or 0 if it was already taken.
    /// For "gift x2" pay the same amount again with addCoins after the rewarded ad.
    func claimDailyGift(now: Date = DayClock.now) -> Int {
        guard isDailyGiftReady(now: now) else { return 0 }
        let amount = nextGiftCoins
        let today = DayClock.key(for: now)
        save.update { data in
            data.lastGiftKey = today
            data.giftIndex += 1
        }
        addCoins(amount, source: "daily_gift")
        return amount
    }

    /// Pays today's gift once, with the amount the game decides (Boo Sort: BooRules, 30).
    /// Returns the amount, or 0 if it was already taken. For "60 with a video" pay the same amount again with
    /// add(coins:reason: "gift_video") after an `.earned` rewarded ad.
    func claimDailyGift(amount: Int, now: Date = DayClock.now) -> Int {
        guard isDailyGiftReady(now: now) else { return 0 }
        let today = DayClock.key(for: now)
        save.update { data in
            data.lastGiftKey = today
            data.giftIndex += 1
        }
        addCoins(amount, source: "daily_gift")
        return max(0, amount)
    }

    // MARK: Free coins in the shop (rewarded, a few a day)

    private var extras: EconomyExtras {
        return save.value(EconomyExtras.self, key: Economy.extrasKey) ?? EconomyExtras()
    }

    func freeCoinsLeft(perDay: Int, now: Date = DayClock.now) -> Int {
        let current = extras
        let used = current.freeCoinsKey >= DayClock.key(for: now) ? current.freeCoinsUsed : 0
        return max(0, perDay - used)
    }

    /// Call only after an `.earned` rewarded ad. Pays `amount` if today's limit is not reached; returns what was paid.
    @discardableResult
    func claimFreeCoins(_ amount: Int, perDay: Int, now: Date = DayClock.now) -> Int {
        guard freeCoinsLeft(perDay: perDay, now: now) > 0 else { return 0 }
        let today = DayClock.key(for: now)
        var next = extras
        if today > next.freeCoinsKey {
            next.freeCoinsKey = today
            next.freeCoinsUsed = 0
        }
        next.freeCoinsUsed += 1
        save.setValue(next, key: Economy.extrasKey)
        addCoins(amount, source: "free_coins")
        return max(0, amount)
    }

    /// The pass holder's daily coins. Returns 0 if not a pass holder or already paid today.
    func claimPassGift(isPass: Bool, now: Date = DayClock.now) -> Int {
        let today = DayClock.key(for: now)
        guard isPass, today > save.data.lastPassGiftKey else { return 0 }
        save.update { $0.lastPassGiftKey = today }
        addCoins(rules.passDailyCoins, source: "pass_gift")
        return rules.passDailyCoins
    }

    // MARK: Daily puzzle

    func isDailyDone(now: Date = DayClock.now) -> Bool {
        return save.data.dailyDoneKeys.contains(DayClock.key(for: now))
    }

    /// The streak to show: it is broken when neither today nor yesterday was solved.
    func currentStreak(now: Date = DayClock.now) -> Int {
        let done = save.data.dailyDoneKeys
        let alive = done.contains(DayClock.key(for: now)) || done.contains(DayClock.yesterdayKey(before: now))
        return alive ? save.data.dailyStreak : 0
    }

    /// The phone's clock is behind a night that was already solved.
    func isNightInThePast(now: Date = DayClock.now) -> Bool {
        return DayClock.key(for: now) < (save.data.dailyDoneKeys.max() ?? "")
    }

    /// Someone set the clock far ahead, took the gifts and set it back: without this nothing would be paid until that
    /// day. Days later than tomorrow become today (tomorrow is allowed: flying west). Call at the start and on a new day.
    func repairFutureDays(now: Date = DayClock.now) {
        let today = DayClock.key(for: now)
        let limit = DayClock.key(for: DayClock.calendar.date(byAdding: .day, value: 1, to: now) ?? now)
        var current = extras
        // The date may also have been wrong only now (far back, then right again): those nights were put aside, not
        // thrown away. Each one returns as soon as its day is here.
        let known = save.data.dailyDoneKeys
        let returning = current.nightsAside.filter { $0 <= today && !known.contains($0) }
        let future = known.filter { $0 > limit }
        // The same for what a later day has paid already: put aside, so that day does not pay again when it is here.
        func repair(_ kind: String, _ key: inout String, _ used: inout Int) {
            if key > limit {
                current.paidAside.append(PaidDay(kind: kind, key: key, used: used))
                key = today
            }
            let here = current.paidAside.filter { $0.kind == kind && $0.key <= today }
            guard let last = here.max(by: { ($0.key, $0.used) < ($1.key, $1.used) }) else { return }
            current.paidAside.removeAll { $0.kind == kind && $0.key <= today }
            guard last.key >= key else { return }
            used = last.key > key ? last.used : max(used, last.used)
            key = last.key
        }
        save.update { data in
            var once = 0
            repair("gift", &data.lastGiftKey, &once)
            repair("pass", &data.lastPassGiftKey, &once)
            repair("hints", &data.freeHintsKey, &data.freeHintsUsed)
            if !returning.isEmpty || !future.isEmpty {
                data.dailyDoneKeys = known.filter { $0 <= limit } + returning
                data.dailyStreak = Economy.streak(endingWith: data.dailyDoneKeys)
            }
        }
        current.nightsAside = current.nightsAside.filter { $0 > today } + future
        var coinsKey = current.freeCoinsKey
        var coinsUsed = current.freeCoinsUsed
        repair("coins", &coinsKey, &coinsUsed)
        current.freeCoinsKey = coinsKey
        current.freeCoinsUsed = coinsUsed
        if current != extras { save.setValue(current, key: Economy.extrasKey) }
    }

    /// Nights in a row up to the latest solved one.
    private static func streak(endingWith keys: [String]) -> Int {
        let done = Set(keys)
        guard let latest = keys.max() else { return 0 }
        let parts = latest.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, var day = DayClock.calendar.date(
            from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)) else { return 1 }
        var count = 0
        while done.contains(DayClock.key(for: day)) {
            count += 1
            guard let before = DayClock.calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = before
        }
        return count
    }

    @discardableResult
    func recordDailyWin(now: Date = DayClock.now) -> Int {
        guard !isDailyDone(now: now) else { return save.data.dailyStreak }
        let today = DayClock.key(for: now)
        // Clock set back: the night counts as solved, the streak stays as it is.
        if isNightInThePast(now: now) {
            save.update { $0.dailyDoneKeys.append(today) }
            return save.data.dailyStreak
        }
        let yesterday = DayClock.yesterdayKey(before: now)
        save.update { data in
            data.dailyStreak = data.dailyDoneKeys.contains(yesterday) ? data.dailyStreak + 1 : 1
            data.dailyDoneKeys.append(today)
        }
        analytics.log(.dailyFinished(streak: save.data.dailyStreak))
        return save.data.dailyStreak
    }

    // MARK: Purchases

    /// Pays out a coin pack exactly once. Returns true when the coins are safely on disk.
    func grantPurchasedCoins(_ amount: Int, transactionID: String) -> Bool {
        if save.data.grantedTransactions.contains(transactionID) {
            return save.flush()
        }
        save.update { data in
            data.grantedTransactions.append(transactionID)
            data.coins += amount
        }
        analytics.log(.coinsEarned(amount: amount, source: "purchase"))
        return save.flush()
    }
}

/// "gift", "pass", "hints" or "coins" of one day, and how many of them were used.
struct PaidDay: Codable, Equatable {
    var kind: String
    var key: String
    var used: Int
}

/// Small economy facts that the shared SaveData has no field for. A missing field keeps its start value.
struct EconomyExtras: Codable, Equatable {
    var freeCoinsKey: String = ""
    var freeCoinsUsed: Int = 0
    /// Solved nights later than the phone's date (see repairFutureDays).
    var nightsAside: [String] = []
    /// Days later than the phone's date that have paid already (see repairFutureDays).
    var paidAside: [PaidDay] = []

    init() {}

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        freeCoinsKey = try box.decodeIfPresent(String.self, forKey: .freeCoinsKey) ?? ""
        freeCoinsUsed = try box.decodeIfPresent(Int.self, forKey: .freeCoinsUsed) ?? 0
        nightsAside = try box.decodeIfPresent([String].self, forKey: .nightsAside) ?? []
        paidAside = try box.decodeIfPresent([PaidDay].self, forKey: .paidAside) ?? []
    }

    enum CodingKeys: String, CodingKey {
        case freeCoinsKey, freeCoinsUsed, nightsAside, paidAside
    }
}
