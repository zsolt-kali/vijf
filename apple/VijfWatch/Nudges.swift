import SwiftUI
import UserNotifications
import VijfKit

/// The watch's nudges as notifications (SPEC.md → Apple Watch → Nudges and the challenge).
/// VijfKit's `Nudge` decides when they come and for how many words; this schedules them.
/// Tapping one opens the challenge (`WatchModel.openChallenge`).
///
/// Every nudge is planned again whenever the library or the setting changes, so a nudge is only
/// there while words are due.
enum Nudges {
    static let category = "vijf.challenge"
    static let start = "start"

    /// One button, Start, which opens vijf at the challenge (as tapping the notification does).
    static func registerCategory() {
        let start = UNNotificationAction(identifier: Nudges.start, title: "Start", options: [.foreground])
        UNUserNotificationCenter.current().setNotificationCategories(
            [UNNotificationCategory(identifier: category, actions: [start], intentIdentifiers: [])])
    }

    /// Asks once for permission (the system shows the question only the first time) and says
    /// whether nudges may show.
    static func allowed() async -> Bool {
        let center = UNUserNotificationCenter.current()
        if await center.notificationSettings().authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }
        let status = await center.notificationSettings().authorizationStatus
        return status == .authorized || status == .provisional
    }

    /// Replaces every planned nudge with `plan`. Nudges already shown go once nothing is due.
    static func schedule(_ plan: [Nudge.Planned], library: Library, skipping: [Int]) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("nudge-") }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        if Nudge.due(in: library, dayStart: Day.start(), skipping: skipping).isEmpty {
            let shown = await center.deliveredNotifications().map(\.request.identifier).filter { $0.hasPrefix("nudge-") }
            center.removeDeliveredNotifications(withIdentifiers: shown)
        }

        let calendar = Calendar.current
        for p in plan {
            guard let first = library.card(p.firstCardId) else { continue }
            let c = UNMutableNotificationContent()
            c.title = Nudge.title(words: p.words)
            c.body = "First: \(first.native)"
            c.categoryIdentifier = category
            c.threadIdentifier = "vijf"
            c.sound = .default
            let when = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: p.at)
            let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: "nudge-\(Int(p.at.timeIntervalSince1970))",
                                                        content: c, trigger: trigger))
        }
    }
}

/// Receives Start, or a tap, on a nudge. Set as the notification centre's delegate before the app
/// finishes launching, so a tap that launches the app still arrives.
final class NudgeDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    @MainActor weak var model: WatchModel?

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard [Nudges.start, UNNotificationDefaultActionIdentifier].contains(response.actionIdentifier),
              response.notification.request.content.categoryIdentifier == Nudges.category else { return }
        await MainActor.run { model?.openChallenge(fresh: true) }
    }

    /// While vijf is open you are already studying: no nudge on top of it.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        []
    }
}
