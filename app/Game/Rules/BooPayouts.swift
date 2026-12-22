import Foundation

/// The coin and progress numbers where the design (GAME-DESIGN.md section 5 and 8, main.js) wins over the shared kit.
/// Pure functions, compiled into the app and into the tests (BooPayoutsTests).
///
/// The app spells them `BooRules.coinsForWin(level:stars:isReplay:isHard:)` and so on: `BooRules` (in BooProgress.swift)
/// gets every member of `BooEconomyFormulas` below by adding `extension BooRules: BooEconomyFormulas {}` in app-only code.
/// That line cannot live here: this folder is also compiled into the test target, which does not know `BooRules`.
enum BooPayouts {
    // MARK: Level wins (main.js winScreen)

    static let winBase = 10
    static let coinsPerStar = 5
    /// Every 10th level (`BooLevel.hard`).
    static let hardBonus = 15

    /// First win: 10 + 5 per star, +15 on a hard level. A replay pays a third of that, rounded like JavaScript.
    /// 1, 2, 3 stars pay 15, 20, 25 (hard 30, 35, 40); replays pay 5, 7, 8 (hard 10, 12, 13).
    static func coinsForWin(stars: Int, isReplay: Bool, isHard: Bool) -> Int {
        let full = winBase + coinsPerStar * stars + (isHard ? hardBonus : 0)
        return isReplay ? BooEngine.jsRound(Double(full) / 3) : full
    }

    // MARK: Daily Haunt

    static let dailyBase = 50
    static let dailyPerNight = 10
    static let dailyMax = 110

    /// 50, +10 per night of the streak before tonight's win, up to 110 (six nights).
    /// `streakBefore` is the streak still alive before this win: 0 when the last daily was older than yesterday.
    static func dailyCoins(streakBefore: Int) -> Int {
        return min(dailyMax, dailyBase + max(0, streakBefore) * dailyPerNight)
    }

    // MARK: Daily gift

    /// The gift always pays 30 (60 with the rewarded ad). The pass's 100 coins a day are a separate claim.
    static let giftCoins = 30
    static let giftAdMultiplier = 2

    // MARK: Rooms

    /// A room lights up once this level is won: attic, porch, kitchen, library, cellar, tower.
    static let roomLevels = [3, 15, 35, 70, 120, 200]

    /// How many rooms are lit when `highestWon` is the highest journey level won (0 before any win).
    static func litRoomCount(highestWon: Int) -> Int {
        return roomLevels.filter { highestWon >= $0 }.count
    }

    static func isRoomLit(_ room: Int, highestWon: Int) -> Bool {
        guard roomLevels.indices.contains(room) else { return false }
        return highestWon >= roomLevels[room]
    }

    /// The room that lights up when `level` is won for the first time, or nil.
    static func roomLitBy(level: Int) -> Int? {
        return roomLevels.firstIndex(of: level)
    }

    /// The first room that is still dark, or nil when all six are lit.
    static func nextDarkRoom(highestWon: Int) -> Int? {
        return roomLevels.firstIndex { highestWon < $0 }
    }

    /// The win panel's bar toward the next room, 0.06 to 1 (main.js winScreen). 1 when every room is lit.
    static func roomProgress(highestWon: Int) -> Double {
        guard let next = nextDarkRoom(highestWon: highestWon) else { return 1 }
        let from = next > 0 ? roomLevels[next - 1] : 0
        let share = Double(highestWon - from) / Double(roomLevels[next] - from)
        return min(1, max(0.06, share))
    }

    // MARK: Family gifts

    /// A family pays a gift when it was freed this many times: 5, 25, 75, 150, 300.
    static let familyGiftSteps = [5, 25, 75, 150, 300]

    /// Gift number `index` (0 to 4) pays 40, 80, 120, 160, 200.
    static func familyGiftCoins(index: Int) -> Int {
        return 40 + 40 * max(0, index)
    }

    /// `claimed` gifts already paid (0 to 5). The next gift is ready once `freed` reaches its step.
    static func isFamilyGiftReady(freed: Int, claimed: Int) -> Bool {
        guard let step = nextFamilyGiftStep(claimed: claimed) else { return false }
        return freed >= step
    }

    /// The freed count the next gift needs, or nil when all five are paid.
    static func nextFamilyGiftStep(claimed: Int) -> Int? {
        guard claimed >= 0, claimed < familyGiftSteps.count else { return nil }
        return familyGiftSteps[claimed]
    }
}

/// Gives a type the `BooPayouts` formulas as its own static members. Meant for `BooRules`:
/// `extension BooRules: BooEconomyFormulas {}`. Names are chosen so none clashes with a member BooRules already has.
protocol BooEconomyFormulas {}

extension BooEconomyFormulas {
    /// `level` is the journey level (1 to 300). It does not change the amount; `isHard` should be `BooLevel.isHard`.
    static func coinsForWin(level: Int, stars: Int, isReplay: Bool, isHard: Bool) -> Int {
        return BooPayouts.coinsForWin(stars: stars, isReplay: isReplay, isHard: isHard)
    }

    static func dailyCoins(streakBefore: Int) -> Int {
        return BooPayouts.dailyCoins(streakBefore: streakBefore)
    }

    static var giftCoins: Int { return BooPayouts.giftCoins }

    static func litRoomCount(highestWon: Int) -> Int {
        return BooPayouts.litRoomCount(highestWon: highestWon)
    }

    static func isRoomLit(_ room: Int, highestWon: Int) -> Bool {
        return BooPayouts.isRoomLit(room, highestWon: highestWon)
    }

    static func roomLitBy(level: Int) -> Int? {
        return BooPayouts.roomLitBy(level: level)
    }

    static func nextDarkRoom(highestWon: Int) -> Int? {
        return BooPayouts.nextDarkRoom(highestWon: highestWon)
    }

    static func roomProgress(highestWon: Int) -> Double {
        return BooPayouts.roomProgress(highestWon: highestWon)
    }

    static func familyGiftCoins(index: Int) -> Int {
        return BooPayouts.familyGiftCoins(index: index)
    }

    static func isFamilyGiftReady(freed: Int, claimed: Int) -> Bool {
        return BooPayouts.isFamilyGiftReady(freed: freed, claimed: claimed)
    }

    static func nextFamilyGiftStep(claimed: Int) -> Int? {
        return BooPayouts.nextFamilyGiftStep(claimed: claimed)
    }
}
