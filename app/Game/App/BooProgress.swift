import Foundation

/// What Boo Sort saves on top of the shared SaveData. Store it with `save.setValue(progress, key: BooProgress.key)`.
/// The shared save already holds coins, stars per level, highest level finished, boosters (hint, extra_jar),
/// daily streak and done days, the daily gift day, best endless score and settings. Those are NOT copied here:
/// read them through the static helpers below so there is one source of truth (and iCloud merge keeps working).
///
/// Every field has a start value, and `init(from:)` below decodes each one with `decodeIfPresent`,
/// so old save files still load after a field is added.
struct BooProgress: Codable, Equatable {
    static let key = "boosort"

    /// classic, honey, rose, mint, silver, gold or opal. Part of the picture name jar_<style>_4_back.
    var jarStyle = "classic"
    var ownedJarStyles: [String] = ["classic"]
    /// Bought house items, for example "bed". The names are the keys in house_items.json.
    var houseItems: [String] = []
    /// How often each family was freed, by id ("ember"...).
    var freed: [String: Int] = [:]
    /// How many of the five gifts each family has paid, by id.
    var familyGifts: [String: Int] = [:]
    /// Twist cards that were shown: sleep, lock, lid, shy, tall, only.
    var seenTwists: [String] = []
    var showsShapeHelper = false
    var lessMotion = false
    var hasStartKit = false
    /// The board the player left in the middle.
    var openBoard: OpenBoard?
    /// How many rooms the home screen has already shown lit. Lower than `litRooms` = play the light-up effect once.
    var roomsShown = 0

    struct OpenBoard: Codable, Equatable {
        var level: Int
        var state: BooState
    }

    /// 3 hints and 2 extra jars, once. The 150 start coins come from Economy (remote config `startCoins`).
    @MainActor
    static func giveStartKit(to services: GameServices) {
        var progress = services.save.value(BooProgress.self, key: key) ?? BooProgress()
        guard !progress.hasStartKit else { return }
        progress.hasStartKit = true
        services.save.setValue(progress, key: key)
        services.economy.addBooster(Economy.hintKey, count: 3)
        services.economy.addBooster(BooRules.jarBooster, count: 2)
    }
}

/// A field that is missing in an old save keeps its start value. Add every new field here too, otherwise old saves are lost.
extension BooProgress {
    init(from decoder: Decoder) throws {
        self.init()
        let box = try decoder.container(keyedBy: CodingKeys.self)
        jarStyle = try box.decodeIfPresent(String.self, forKey: .jarStyle) ?? jarStyle
        ownedJarStyles = try box.decodeIfPresent([String].self, forKey: .ownedJarStyles) ?? ownedJarStyles
        houseItems = try box.decodeIfPresent([String].self, forKey: .houseItems) ?? houseItems
        freed = try box.decodeIfPresent([String: Int].self, forKey: .freed) ?? freed
        familyGifts = try box.decodeIfPresent([String: Int].self, forKey: .familyGifts) ?? familyGifts
        seenTwists = try box.decodeIfPresent([String].self, forKey: .seenTwists) ?? seenTwists
        showsShapeHelper = try box.decodeIfPresent(Bool.self, forKey: .showsShapeHelper) ?? showsShapeHelper
        lessMotion = try box.decodeIfPresent(Bool.self, forKey: .lessMotion) ?? lessMotion
        hasStartKit = try box.decodeIfPresent(Bool.self, forKey: .hasStartKit) ?? hasStartKit
        openBoard = try? box.decodeIfPresent(OpenBoard.self, forKey: .openBoard)
        roomsShown = try box.decodeIfPresent(Int.self, forKey: .roomsShown) ?? roomsShown
    }
}

// MARK: - Results

/// What `BooProgress.recordWin` did, for the win panel.
struct BooWinResult: Equatable {
    /// Coins paid (already added through Economy). Pay the same again for "Double coins".
    var coins: Int
    var isFirstWin: Bool
    /// Room index 0...5 that lit up with this win, or nil.
    var newRoom: Int?
    /// The next dark room and the level that lights it (as shown: room level + 1), or nil when all are lit.
    var nextRoom: Int?
    var nextRoomLevel: Int?
}

/// What `BooProgress.recordDailyWin` did.
struct BooDailyResult: Equatable {
    /// Coins paid. 0 when today's Haunt was already solved.
    var coins: Int
    var streak: Int
}

// MARK: - Helpers (read and change progress)

extension BooProgress {
    static let lastLevel = 300
    /// Key in SaveData.bestScores for All Night Long.
    static let endlessKey = "endless"
    /// The daily gift is always 30 (GAME-DESIGN.md section 6), whatever the kit's config says.
    static var giftCoins: Int { return BooRules.giftCoins }
    /// Gift of family step 0...4: 40, 80, 120, 160, 200.
    static func familyGiftCoins(step: Int) -> Int {
        return BooRules.familyGiftCoins(index: step)
    }

    // Load / save

    @MainActor
    static func load(_ services: GameServices) -> BooProgress {
        return services.save.value(BooProgress.self, key: key) ?? BooProgress()
    }

    @MainActor
    static func save(_ progress: BooProgress, _ services: GameServices) {
        services.save.setValue(progress, key: key)
    }

    /// Load, change, save in one step.
    @MainActor
    static func update(_ services: GameServices, _ change: (inout BooProgress) -> Void) {
        var progress = load(services)
        change(&progress)
        save(progress, services)
    }

    // Journey

    @MainActor
    static func highestFinished(_ services: GameServices) -> Int {
        return services.save.data.highestLevelFinished
    }

    /// The level the Play button opens: highest finished + 1, at most 300.
    @MainActor
    static func currentLevel(_ services: GameServices) -> Int {
        return min(lastLevel, services.save.data.highestLevelFinished + 1)
    }

    /// True when all 300 levels are won: Play then opens All Night Long.
    @MainActor
    static func isJourneyDone(_ services: GameServices) -> Bool {
        return services.save.data.highestLevelFinished >= lastLevel
    }

    @MainActor
    static func stars(level: Int, _ services: GameServices) -> Int {
        return services.save.data.stars[level] ?? 0
    }

    @MainActor
    static func totalStars(_ services: GameServices) -> Int {
        return services.save.data.stars.values.reduce(0, +)
    }

    /// Saves a journey win and pays coins by the design formula (BooRules.coinsForWin: replay pays a third, hard +15).
    /// Clears the open board of that level. Call once per win, before the win panel.
    @MainActor
    @discardableResult
    static func recordWin(level: Int, stars: Int, services: GameServices) -> BooWinResult {
        let isFirstWin = services.save.data.stars[level] == nil
        let isHard = BooLibrary.shared.level(number: level)?.isHard ?? false
        let litBefore = litRooms(highestFinished: services.save.data.highestLevelFinished)
        let clamped = max(1, min(3, stars))
        services.save.update { data in
            data.stars[level] = max(clamped, data.stars[level] ?? 0)
            data.highestLevelFinished = max(level, data.highestLevelFinished)
        }
        let coins = BooRules.coinsForWin(level: level, stars: clamped, isReplay: !isFirstWin, isHard: isHard)
        services.economy.addCoins(coins, source: isFirstWin ? "level_win" : "level_replay")
        update(services) { progress in
            if progress.openBoard?.level == level { progress.openBoard = nil }
        }
        let highest = services.save.data.highestLevelFinished
        let litAfter = litRooms(highestFinished: highest)
        let next = nextRoom(highestFinished: highest)
        return BooWinResult(
            coins: coins,
            isFirstWin: isFirstWin,
            newRoom: litAfter > litBefore ? litAfter - 1 : nil,
            nextRoom: next,
            nextRoomLevel: next.map { unlockLevel(room: $0) }
        )
    }

    // Rooms

    /// Rooms light in order after levels 3, 15, 35, 70, 120, 200.
    static func litRooms(highestFinished: Int) -> Int {
        return BooRules.litRoomCount(highestWon: highestFinished)
    }

    static func isRoomLit(_ room: Int, highestFinished: Int) -> Bool {
        return BooRules.isRoomLit(room, highestWon: highestFinished)
    }

    /// The first dark room, or nil when all six are lit.
    static func nextRoom(highestFinished: Int) -> Int? {
        return BooRules.nextDarkRoom(highestWon: highestFinished)
    }

    /// The level shown as "Lights up at level n" / "Next room at level n" (room level + 1, as in the prototype).
    static func unlockLevel(room: Int) -> Int {
        let levels = BooPayouts.roomLevels
        return levels[max(0, min(levels.count - 1, room))] + 1
    }

    /// For Home: a room that lit since Home last showed it (play the light fade once), then remembers it.
    @MainActor
    static func takeNewlyLitRoom(_ services: GameServices) -> Int? {
        let lit = litRooms(highestFinished: services.save.data.highestLevelFinished)
        var progress = load(services)
        guard lit > progress.roomsShown else { return nil }
        progress.roomsShown = lit
        save(progress, services)
        return lit - 1
    }

    // House items

    @MainActor
    static func ownsItem(_ id: String, _ services: GameServices) -> Bool {
        return load(services).houseItems.contains(id)
    }

    /// Buys item 0...2 of a lit room. Returns false when the room is dark, the item is owned, or coins are short
    /// (then open `.needMore("coins")`).
    @MainActor
    @discardableResult
    static func buyItem(room: Int, item: Int, services: GameServices) -> Bool {
        guard room >= 0, room < BooMeta.roomItems.count, item >= 0, item < BooMeta.roomItems[room].count else { return false }
        guard isRoomLit(room, highestFinished: services.save.data.highestLevelFinished) else { return false }
        let id = BooMeta.roomItems[room][item]
        var progress = load(services)
        guard !progress.houseItems.contains(id) else { return false }
        guard services.economy.spendCoins(BooRules.itemPrice(room: room, item: item), item: "decor_\(id)") else { return false }
        progress.houseItems.append(id)
        save(progress, services)
        return true
    }

    // Families

    /// One family (color number 0...11) was set free. BooBoardModel does the same inline today.
    @MainActor
    static func recordFree(family: Int, services: GameServices) {
        guard let ghost = GhostFamily(rawValue: family) else { return }
        update(services) { $0.freed[ghost.id, default: 0] += 1 }
    }

    /// An undo brought a freed family back: it leaves the album count.
    @MainActor
    static func undoFree(family: Int, services: GameServices) {
        guard let ghost = GhostFamily(rawValue: family) else { return }
        update(services) { $0.freed[ghost.id] = max(0, ($0.freed[ghost.id] ?? 0) - 1) }
    }

    func freedCount(_ family: Int) -> Int {
        guard let ghost = GhostFamily(rawValue: family) else { return 0 }
        return freed[ghost.id] ?? 0
    }

    func giftsPaid(_ family: Int) -> Int {
        guard let ghost = GhostFamily(rawValue: family) else { return 0 }
        return familyGifts[ghost.id] ?? 0
    }

    /// The freed count needed for the next gift (5, 25, 75, 150, 300), or nil after the fifth.
    func nextGiftStep(_ family: Int) -> Int? {
        let paid = giftsPaid(family)
        return BooRules.nextFamilyGiftStep(claimed: paid)
    }

    func isFamilyGiftReady(_ family: Int) -> Bool {
        return BooRules.isFamilyGiftReady(freed: freedCount(family), claimed: giftsPaid(family))
    }

    var familiesMet: Int {
        return GhostFamily.allCases.filter { (freed[$0.id] ?? 0) > 0 }.count
    }

    /// Pays the next family gift. Returns the coins, 0 if none is ready.
    @MainActor
    @discardableResult
    static func claimFamilyGift(family: Int, services: GameServices) -> Int {
        guard let ghost = GhostFamily(rawValue: family) else { return 0 }
        var progress = load(services)
        guard progress.isFamilyGiftReady(family) else { return 0 }
        let step = progress.giftsPaid(family)
        progress.familyGifts[ghost.id] = step + 1
        save(progress, services)
        let coins = familyGiftCoins(step: step)
        services.economy.addCoins(coins, source: "family_gift")
        return coins
    }

    // Daily Haunt

    @MainActor
    static func isDailyDone(_ services: GameServices, now: Date = DayClock.now) -> Bool {
        return services.economy.isDailyDone(now: now)
    }

    /// Streak to show (0 once a night was missed).
    @MainActor
    static func dailyStreak(_ services: GameServices, now: Date = DayClock.now) -> Int {
        return services.economy.currentStreak(now: now)
    }

    /// What tonight's Haunt pays: 50 + 10 per streak night before tonight, up to 110.
    @MainActor
    static func dailyReward(_ services: GameServices, now: Date = DayClock.now) -> Int {
        let done = services.economy.isDailyDone(now: now)
        let streak = services.economy.currentStreak(now: now)
        return BooRules.dailyCoins(streakBefore: done ? max(0, streak - 1) : streak)
    }

    /// First win of the day: adds to the streak and pays. Later wins today pay 0.
    @MainActor
    @discardableResult
    static func recordDailyWin(services: GameServices, now: Date = DayClock.now) -> BooDailyResult {
        guard !services.economy.isDailyDone(now: now) else {
            return BooDailyResult(coins: 0, streak: services.economy.currentStreak(now: now))
        }
        // Clock set back to an old night: nothing paid and nothing lost (R03-04).
        if services.economy.isNightInThePast(now: now) {
            return BooDailyResult(coins: 0, streak: services.economy.recordDailyWin(now: now))
        }
        let before = services.economy.currentStreak(now: now)
        let streak = services.economy.recordDailyWin(now: now)
        let coins = BooRules.dailyCoins(streakBefore: before)
        services.economy.addCoins(coins, source: "daily_win")
        return BooDailyResult(coins: coins, streak: streak)
    }

    // All Night Long

    @MainActor
    static func endlessBest(_ services: GameServices) -> Int {
        return services.save.data.bestScores[endlessKey] ?? 0
    }

    /// Only the best score. The run goes on and is not counted yet.
    @MainActor
    static func raiseEndlessBest(_ score: Int, services: GameServices) {
        guard score > endlessBest(services) else { return }
        services.save.update { $0.bestScores[endlessKey] = score }
    }

    /// Saves a finished run. Returns true for a new best.
    @MainActor
    @discardableResult
    static func recordEndless(score: Int, services: GameServices) -> Bool {
        return services.economy.recordEndlessRun(mode: endlessKey, score: score)
    }

    // Daily gift (Wisp)

    @MainActor
    static func isGiftReady(_ services: GameServices, now: Date = DayClock.now) -> Bool {
        // Later days compare as greater. A clock set back pays nothing (R01-03).
        return DayClock.key(for: now) > services.save.data.lastGiftKey
    }

    /// Pays tonight's gift once: 30, or 60 when `doubled` (after a rewarded ad). A pass holder also gets the pass coins.
    /// Returns everything paid, 0 if it was already taken today.
    @MainActor
    @discardableResult
    static func claimGift(doubled: Bool, services: GameServices, now: Date = DayClock.now) -> Int {
        guard isGiftReady(services, now: now) else { return 0 }
        let today = DayClock.key(for: now)
        services.save.update { data in
            data.lastGiftKey = today
            data.giftIndex += 1
        }
        let base = giftCoins * (doubled ? 2 : 1)
        services.economy.addCoins(base, source: doubled ? "daily_gift_x2" : "daily_gift")
        let pass = services.economy.claimPassGift(isPass: services.store.isPass, now: now)
        return base + pass
    }

    // Open board (resume after the app was killed)

    @MainActor
    static func openBoard(level: Int, _ services: GameServices) -> OpenBoard? {
        let board = load(services).openBoard
        return board?.level == level ? board : nil
    }

    @MainActor
    static func clearOpenBoard(_ services: GameServices) {
        update(services) { $0.openBoard = nil }
    }
}

/// Loads levels.json once.
final class BooLibrary {
    static let shared = BooLibrary()
    private let store: LevelStore<BooLevel>?

    private init() {
        store = try? LevelStore<BooLevel>()
        assert(store != nil, "levels.json is missing or cannot be read")
    }

    func level(number: Int) -> BooLevel? {
        return store?.level(number: number)
    }
}

/// Numbers from GAME-DESIGN.md sections 5 to 8. The ones ads and shop need also live in Resources/remote_config.json.
enum BooRules {
    static let jarBooster = "extra_jar"
    static let freeUndos = 3
    static let hardBonus = 15
    static let hintPackPrice = 100
    static let jarPackPrice = 240
    static let packSize = 3
    static let reviveCoins = 150
    static let freeCoins = 40
    static let freeCoinsPerDay = 5

    static let waxStart = 40
    static let waxMax = 60
    static let waxPerFamily = 2
    static let waxPerBoard = 3
    static let waxRevive = 12

    static let rooms = ["attic", "porch", "kitchen", "library", "cellar", "tower"]
    /// A room lights up after this level is won.
    static let roomLevels = [3, 15, 35, 70, 120, 200]
    static let familyGiftSteps = [5, 25, 75, 150, 300]
    static let jarPrices: [String: Int] = ["honey": 600, "rose": 900, "mint": 1200]
    static let passJars = ["silver", "gold", "opal"]

    static func room(level: Int, mode: GameMode) -> String {
        switch mode {
        case .journey: return rooms[min(5, max(0, (level - 1) / 50))]
        case .daily: return "porch"
        // `level` is the board number: another room every 3 boards, as in the prototype (R01 B-072).
        case .endless: return rooms[(5 + (max(1, level) - 1) / 3) % 6]
        }
    }

    static func name(_ family: Int) -> String {
        return (GhostFamily(rawValue: family)?.id ?? "").capitalized
    }

    /// First win: 10 + 5 per star, +15 on hard levels. A replay pays a third.
    static func coinsForWin(stars: Int, isFirstWin: Bool, isHard: Bool) -> Int {
        let full = 10 + 5 * stars + (isHard ? hardBonus : 0)
        return isFirstWin ? full : Int((Double(full) / 3).rounded())
    }

    /// 50, +10 per night of the streak before tonight, up to 110.
    static func coinsForDaily(streakBefore: Int) -> Int {
        return 50 + min(6, streakBefore) * 10
    }

    /// Item 0 to 2 of room 0 to 5. Base 80, 150, 250, times 1 to 5.5.
    static func itemPrice(room: Int, item: Int) -> Int {
        let base = [80.0, 150.0, 250.0][item]
        return Int((base * (1 + Double(room) * 0.9) / 10).rounded()) * 10
    }
}
