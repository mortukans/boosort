import Foundation
import UIKit
import UserNotifications

/// One local reminder a day for the daily puzzle. No push server, no other notifications.
/// The player is asked from day 3 on (after day 2), right after solving a daily puzzle, and only once.
@MainActor
final class Notifications {
    private let save: SaveStore
    private let config: RemoteConfig
    private let analytics: AnalyticsLogging
    private let idPrefix = "daily_reminder_"
    /// Every call to iOS's notification service goes through here. Some of them wait for an answer, and when the service
    /// is busy (seen on freshly started simulators) the game stood on its logo for more than a minute (R02).
    private let queue = DispatchQueue(label: "boosort.notifications", qos: .utility)

    /// The game sets its own texts, for example title "Daily Bowl is ready", body "Chef Udo saved you a seat."
    var title = "Your daily puzzle is ready"
    var body = "A new one is waiting for you."

    init(save: SaveStore, config: RemoteConfig, analytics: AnalyticsLogging) {
        self.save = save
        self.config = config
        self.analytics = analytics
    }

    /// Should the game show its own friendly question now? Show iOS's question only after a yes to that one.
    func shouldOfferReminder(now: Date = DayClock.now) -> Bool {
        let day = DayClock.dayNumber(of: now, installedAt: save.data.installedAt)
        return !save.data.reminderAsked && day >= config.values.reminders.askFromDay
    }

    func declineReminder() {
        save.update { $0.reminderAsked = true }
    }

    /// Also use this for the switch in Settings. Returns false if iOS does not allow it.
    @discardableResult
    func turnOn() async -> Bool {
        let granted: Bool = await withCheckedContinuation { continuation in
            queue.async {
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { isGranted, _ in
                    continuation.resume(returning: isGranted)
                }
            }
        }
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
        let isDenied: Bool = await withCheckedContinuation { continuation in
            queue.async {
                UNUserNotificationCenter.current().getNotificationSettings { settings in
                    continuation.resume(returning: settings.authorizationStatus == .denied)
                }
            }
        }
        if isDenied, save.data.settings.reminderOn { turnOff() }
    }

    func turnOff() {
        save.update { $0.settings.reminderOn = false }
        reschedule()
    }

    /// Plans the next few days again. Call at launch, after a daily win and when going to the background.
    /// Today is skipped when the puzzle is already solved.
    func reschedule(now: Date = DayClock.now) {
        let oldIDs = (0...14).map { "\(idPrefix)\($0)" }
        let requests = save.data.settings.reminderOn ? plannedReminders(now: now) : []
        // Also called when the app goes to the background: iOS gives it the time to finish.
        var task = UIBackgroundTaskIdentifier.invalid
        let finish: @MainActor () -> Void = {
            guard task != .invalid else { return }
            UIApplication.shared.endBackgroundTask(task)
            task = .invalid
        }
        task = UIApplication.shared.beginBackgroundTask(withName: "reminders") { MainActor.assumeIsolated { finish() } }
        queue.async {
            let center = UNUserNotificationCenter.current()
            center.removePendingNotificationRequests(withIdentifiers: oldIDs)
            for request in requests { center.add(request) }
            Task { @MainActor in finish() }
        }
    }

    private func plannedReminders(now: Date) -> [UNNotificationRequest] {
        let rules = config.values.reminders
        var requests: [UNNotificationRequest] = []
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
            requests.append(UNNotificationRequest(
                identifier: "\(idPrefix)\(offset)", content: content, trigger: trigger))
        }
        return requests
    }
}
