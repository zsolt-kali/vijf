import SwiftUI
import UserNotifications
import VijfKit
import WatchKit

/// The watch's nudges as notifications (SPEC.md → Apple Watch → Nudges). VijfKit's `Nudge`
/// decides which word each one shows; this schedules them, and passes answers to the model.
///
/// Every nudge is planned again whenever the library or the setting changes, so a planned word
/// is always one that is due. A nudge shows one word; answering it can bring up the next (up to
/// `Nudge.wordsPerNudge`) a moment later, as a new notification.
enum Nudges {
    static let category = "vijf.word"
    static let known = "known"
    static let notYet = "notYet"
    /// The follow-up word after an answer. Planned nudges are "nudge-<time>".
    static let nextId = "nudge-next"

    /// The answers, in vijf's fixed order: Not yet, then I know it. Both run in the background.
    static func registerCategory() {
        let notYet = UNNotificationAction(identifier: Nudges.notYet, title: "Not yet", options: [.destructive])
        let known = UNNotificationAction(identifier: Nudges.known, title: "I know it", options: [])
        UNUserNotificationCenter.current().setNotificationCategories(
            [UNNotificationCategory(identifier: category, actions: [notYet, known], intentIdentifiers: [])])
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

    /// Replaces every planned nudge with `plan`, and takes away nudges already shown whose word
    /// isn't due any more (answered in the app or on the phone since).
    static func schedule(_ plan: [Nudge.Planned], library: Library) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("nudge-") && $0 != nextId }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        let due = Set(Nudge.due(in: library, dayStart: Day.start()).map(\.id))
        let stale = await center.deliveredNotifications()
            .filter { $0.request.content.categoryIdentifier == category && !due.contains(cardId(of: $0.request.content.userInfo) ?? -1) }
            .map(\.request.identifier)
        center.removeDeliveredNotifications(withIdentifiers: stale)

        let calendar = Calendar.current
        for p in plan {
            guard let card = library.card(p.cardId) else { continue }
            let when = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: p.at)
            let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: false)
            let id = "nudge-\(Int(p.at.timeIntervalSince1970))"
            try? await center.add(UNNotificationRequest(identifier: id, content: content(for: card, step: 1), trigger: trigger))
        }
    }

    /// The next word of a nudge, shown a moment after the answer to the one before.
    static func showNext(_ card: Card, step: Int) async {
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        try? await UNUserNotificationCenter.current()
            .add(UNNotificationRequest(identifier: nextId, content: content(for: card, step: step), trigger: trigger))
    }

    /// The word in your language as the title, so a glance shows it; the Dutch only in the long
    /// look, below the fold (`NudgeWordView`).
    static func content(for card: Card, step: Int) -> UNMutableNotificationContent {
        let c = UNMutableNotificationContent()
        c.title = card.native
        c.body = "Do you know it in Dutch?"
        c.categoryIdentifier = category
        c.threadIdentifier = "vijf"
        c.sound = .default
        c.userInfo = ["cardId": card.id, "step": step, "native": card.native, "dutch": card.dutch]
        return c
    }

    static func cardId(of info: [AnyHashable: Any]) -> Int? { info["cardId"] as? Int }
}

/// Receives the answers and taps. Set as the notification centre's delegate before the app
/// finishes launching, so an answer given while the app isn't running still arrives.
final class NudgeDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    @MainActor weak var model: WatchModel?

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        guard let id = Nudges.cardId(of: info) else { return }
        let step = info["step"] as? Int ?? 1
        guard let model = await self.model else { return }
        switch response.actionIdentifier {
        case Nudges.known: await model.answerNudge(card: id, known: true, step: step)
        case Nudges.notYet: await model.answerNudge(card: id, known: false, step: step)
        case UNNotificationDefaultActionIdentifier: await model.openNudge(card: id)
        default: break
        }
    }

    /// While vijf is open you are already studying: no nudge on top of it.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        []
    }
}

/// The long look of a nudge: the word in your language filling the screen, then, scrolling down,
/// the Dutch on yellow; the system puts Not yet / I know it below it.
final class NudgeController: WKUserNotificationHostingController<NudgeWordView> {
    private var native = ""
    private var dutch = ""

    override var body: NudgeWordView { NudgeWordView(native: native, dutch: dutch) }

    override func didReceive(_ notification: UNNotification) {
        let info = notification.request.content.userInfo
        native = info["native"] as? String ?? notification.request.content.title
        dutch = info["dutch"] as? String ?? ""
    }
}

struct NudgeWordView: View {
    let native: String
    let dutch: String

    var body: some View {
        // The front is a screen tall, so the Dutch stays out of sight until you scroll.
        let screen = WKInterfaceDevice.current().screenBounds.height
        VStack(spacing: 0) {
            side("Your language", native, footer: "Scroll for the Dutch", back: false)
                .frame(minHeight: screen * 0.7)
            side("Dutch", dutch, footer: "Did you know it?", back: true)
        }
    }

    private func side(_ label: String, _ word: String, footer: String, back: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label.uppercased()).font(.system(size: 9, design: .monospaced)).tracking(1.2)
            Spacer(minLength: 0)
            Text(word).font(.system(size: 22, weight: .heavy)).tracking(-22.0 / 26)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Text(footer.uppercased()).font(.system(size: 9, design: .monospaced)).tracking(1.2)
        }
        .foregroundStyle(back ? VJ.onSignal : VJ.ink)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(back ? VJ.signal : VJ.card)
    }
}
