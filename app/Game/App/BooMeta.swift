import Foundation
import CoreGraphics

/// Meta data shared by the house, families, daily, endless and gift screens (agent E).
enum BooMeta {
    /// Launched with `-preview` (screenshots): the meta screens show `BooMetaState.sample`, never written to the save.
    static let isPreview: Bool = ProcessInfo.processInfo.arguments.contains("-preview")

    /// Items per room, in the order of house_items.json (item index 0...2 sets the price).
    static let roomItems: [[String]] = [
        ["bed", "trunk", "lamp"],
        ["pumpkins", "lanterns", "swing"],
        ["cake", "shelf", "cauldron"],
        ["books", "chair", "globe"],
        ["crystals", "barrels", "potions"],
        ["telescope", "moonlamp", "mobile"]
    ]

    static var itemCount: Int {
        return roomItems.reduce(0) { $0 + $1.count }
    }

    /// Size of house_dark / house_lit / house_items in points.
    static let houseSize = CGSize(width: 800, height: 1240)

    /// Room crop boxes from house_map.json, by room name. Loaded once.
    static let roomRects: [String: CGRect] = {
        guard let url = Bundle.main.url(forResource: "house_map", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let boxes = try? JSONDecoder().decode([String: BooMetaBox].self, from: data)
        else { return [:] }
        var out: [String: CGRect] = [:]
        for (name, box) in boxes { out[name] = box.rect }
        return out
    }()

    /// Item crop boxes from house_items.json, by item id. Loaded once.
    static let itemRects: [String: CGRect] = {
        guard let url = Bundle.main.url(forResource: "house_items", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let rooms = try? JSONDecoder().decode([String: [String: BooMetaBox]].self, from: data)
        else { return [:] }
        var out: [String: CGRect] = [:]
        for (_, items) in rooms {
            for (id, box) in items { out[id] = box.rect }
        }
        return out
    }()

    static func roomRect(_ room: Int) -> CGRect {
        guard room >= 0, room < BooRules.rooms.count else { return .zero }
        return roomRects[BooRules.rooms[room]] ?? .zero
    }

    // MARK: Daily day number

    /// 2026-01-01 at midnight in DayClock's calendar.
    static func dailyEpoch(calendar: Calendar = DayClock.calendar) -> Date {
        var parts = DateComponents()
        parts.year = 2026
        parts.month = 1
        parts.day = 1
        return calendar.date(from: parts) ?? Date(timeIntervalSince1970: 1_767_225_600)
    }

    /// Days since 2026-01-01 (that day is 0). This is `BooPlayRequest.level` for mode .daily.
    static func dailyDayNumber(now: Date = DayClock.now, calendar: Calendar = DayClock.calendar) -> Int {
        let from = calendar.startOfDay(for: dailyEpoch(calendar: calendar))
        let to = calendar.startOfDay(for: now)
        return max(0, calendar.dateComponents([.day], from: from, to: to).day ?? 0)
    }

    /// The date of a daily day number, for `DayClock.seed(for:)` and `BoardFactory.dailyLevel(seed:)`.
    static func dailyDate(dayNumber: Int, calendar: Calendar = DayClock.calendar) -> Date {
        let epoch = calendar.startOfDay(for: dailyEpoch(calendar: calendar))
        let day = calendar.date(byAdding: .day, value: dayNumber, to: epoch) ?? epoch
        // Noon, so a time zone change never moves it to another day.
        return calendar.date(byAdding: .hour, value: 12, to: day) ?? day
    }
}

struct BooMetaBox: Codable {
    var x: Double
    var y: Double
    var w: Double
    var h: Double

    var rect: CGRect {
        return CGRect(x: x, y: y, width: w, height: h)
    }
}

/// Everything the meta screens show, read from the save (or the screenshot sample with -preview).
struct BooMetaState {
    var highestFinished: Int
    var coins: Int
    var progress: BooProgress
    var streak: Int
    var dailyDone: Bool
    var dailyReward: Int
    var endlessBest: Int
    var giftReady: Bool
    var isPass: Bool

    var litRooms: Int {
        return BooProgress.litRooms(highestFinished: highestFinished)
    }

    func isRoomLit(_ room: Int) -> Bool {
        return BooProgress.isRoomLit(room, highestFinished: highestFinished)
    }

    /// Families that were freed at least once, in join order.
    var metFamilies: [Int] {
        return BooEngine.familyOrder.filter { progress.freedCount($0) > 0 }
    }

    @MainActor
    static func read(_ services: GameServices) -> BooMetaState {
        if BooMeta.isPreview {
            var sample = BooMetaState.sample
            sample.isPass = services.store.isPass
            return sample
        }
        let data = services.save.data
        return BooMetaState(
            highestFinished: data.highestLevelFinished,
            coins: data.coins,
            progress: BooProgress.load(services),
            streak: BooProgress.dailyStreak(services),
            dailyDone: BooProgress.isDailyDone(services),
            dailyReward: BooProgress.dailyReward(services),
            endlessBest: max(BooProgress.endlessBest(services), BooBoardStore.openRunScore(in: services.save)),
            giftReady: BooProgress.isGiftReady(services),
            isPass: services.store.isPass
        )
    }

    /// Believable progress for store screenshots: level 88, 4 of 6 rooms lit, 8 of 18 things placed, 10 families met.
    static let sample: BooMetaState = {
        var progress = BooProgress()
        progress.houseItems = ["bed", "trunk", "lamp", "pumpkins", "lanterns", "cake", "shelf", "books"]
        progress.freed = [
            "ember": 31, "dot": 28, "merlo": 27, "rosie": 24, "moss": 19,
            "nap": 15, "rex": 12, "pip": 9, "patch": 6, "fizz": 3
        ]
        progress.familyGifts = ["ember": 1, "dot": 1, "merlo": 1, "rosie": 0, "moss": 1, "nap": 1]
        progress.hasStartKit = true
        progress.roomsShown = 4
        return BooMetaState(
            highestFinished: 87,
            coins: 1240,
            progress: progress,
            streak: 5,
            dailyDone: false,
            dailyReward: BooRules.dailyCoins(streakBefore: 5),
            endlessBest: 1980,
            giftReady: true,
            isPass: false
        )
    }()
}
