import Foundation

/// What Boo Sort saves on top of the shared SaveData. Store it with `save.setValue(progress, key: BooProgress.key)`.
/// The shared save already holds coins, stars per level, boosters (hint, extra_jar), streak, gifts and settings.
struct BooProgress: Codable, Equatable {
    static let key = "boosort"

    /// classic, honey, rose, mint, silver, gold or opal. Part of the picture name jar_<style>_4_back.
    var jarStyle = "classic"
    var ownedJarStyles: [String] = ["classic"]
    /// Bought house items, for example "bed". The names are the keys in house_items.json.
    var houseItems: [String] = []
    /// How often each family was freed, by id.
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

    struct OpenBoard: Codable, Equatable {
        var level: Int
        var state: BooState
    }

    /// 3 hints and 2 extra jars, once.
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
        openBoard = try box.decodeIfPresent(OpenBoard.self, forKey: .openBoard)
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
        case .endless: return "tower"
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
