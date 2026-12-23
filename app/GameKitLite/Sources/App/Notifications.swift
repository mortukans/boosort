import Foundation
import UserNotifications

/// One local reminder a day for the daily puzzle. No push server, no other notifications.
/// The player is asked from day 3 on (after day 2), right after solving a daily puzzle, and only once.
@MainActor
final class Notifications {
    private let save: SaveStore
    private let config: RemoteConfig
    private let analytics: AnalyticsLogging
    private let idPrefix = "daily_reminder_"

    /// The game sets its own texts, for example title "Daily Bowl is ready", body "Chef Udo saved you a seat."
    var title = "Your daily puzzle is ready"
    var body = "A new one is waiting for you."

    init(save: SaveStore, config: RemoteConfig, analytics: AnalyticsLogging) {
        self.save = save
        self.config = config
        self.analytics = analytics
    }

    /// Should the game show its own friendly question now? Show iOS's question only after a yes to that one.
    func shouldOfferReminder(now: Date = Date()) -> Bool {
        let day = DayClock.dayNumber(of: now, installedAt: save.data.installedAt)
        return !save.data.reminderAsked && day >= config.values.reminders.askFromDay
    }

    func declineReminder() {
        save.update { $0.reminderAsked = true }
    }

    /// Also use this for the switch in Settings. Returns false if iOS does not allow it.
    @discardableResult
    func turnOn() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        save.update { data in
            data.reminderAsked = true
            data.settings.reminderOn = granted
        }
        analytics.log(.reminderAsked(granted: granted))
        reschedule()
        return granted
    }

    /// R01 B-066: the player may have switched the notifications off in iOS. Then the switch in Settings is off too.
    func checkPermission() async {
        guard save.data.settings.reminderOn else { return }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        if settings.authorizationStatus == .denied { turnOff() }
    }

    func turnOff() {
        save.update { $0.settings.reminderOn = false }
        reschedule()
    }

    /// Plans the next few days again. Call at launch, after a daily win and when going to the background.
    /// Today is skipped when the puzzle is already solved.
    func reschedule(now: Date = Date()) {
        let center = UNUserNotificationCenter.current()
        let rules = config.values.reminders
        let oldIDs = (0...14).map { "\(idPrefix)\($0)" }
        center.removePendingNotificationRequests(withIdentifiers: oldIDs)
        guard save.data.settings.reminderOn else { return }

        let calendar = DayClock.calendar
        let isDoneToday = save.data.dailyDoneKeys.contains(DayClock.key(for: now))
        for offset in 0...rules.daysAhead {
            if offset == 0 && isDoneToday { continue }
            guard let day = calendar.date(byAdding: .day, value: offset, to: now) else { continue }
            var parts = calendar.dateComponents([.year, .month, .day], from: day)
            parts.hour = rules.hour
            parts.minute = rules.minute
            guard let fireDate = calendar.date(from: parts), fireDate > now else { continue }

            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            center.add(UNNotificationRequest(
                identifier: "\(idPrefix)\(offset)", content: content, trigger: trigger))
        }
    }
}
