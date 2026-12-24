import Foundation

/// Calendar-day helpers. Always Gregorian, so a phone set to another calendar still gets the same daily puzzle.
enum DayClock {
    #if DEBUG
    /// Tests move the clock while the game is open (BooReview reads the offset from a file). Not in a Release build.
    nonisolated(unsafe) static var offset: TimeInterval = 0
    static var now: Date { return Date().addingTimeInterval(offset) }
    #else
    static var now: Date { return Date() }
    #endif

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.current
        return calendar
    }

    /// "2026-12-22"
    static func key(for date: Date, calendar: Calendar = DayClock.calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// 20261222. Feed it to SeededRandom for the daily puzzle.
    static func seed(for date: Date, calendar: Calendar = DayClock.calendar) -> UInt32 {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let value = (parts.year ?? 0) * 10_000 + (parts.month ?? 0) * 100 + (parts.day ?? 0)
        return UInt32(clamping: value)
    }

    /// 1 on the install day, 2 on the next calendar day. Never below 1.
    static func dayNumber(of date: Date, installedAt: Date, calendar: Calendar = DayClock.calendar) -> Int {
        let from = calendar.startOfDay(for: installedAt)
        let to = calendar.startOfDay(for: date)
        let days = calendar.dateComponents([.day], from: from, to: to).day ?? 0
        return max(1, days + 1)
    }

    static func yesterdayKey(before date: Date, calendar: Calendar = DayClock.calendar) -> String {
        let yesterday = calendar.date(byAdding: .day, value: -1, to: date) ?? date
        return key(for: yesterday, calendar: calendar)
    }
}
