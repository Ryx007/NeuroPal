import Foundation
import NPCore
#if os(iOS)
import UserNotifications
#endif

/// May this device ring?
public enum ReminderPermission: Equatable, Sendable {
    /// Not looked yet, or there are no notifications here (previews, tests).
    case unknown
    /// Never asked.
    case undecided
    case allowed
    /// Notifications are off for NeuroPal: only the Settings app can change that.
    case refused
}

/// One local notification for an anchor.
struct AnchorNotice: Hashable, Sendable {
    /// "anchor:<id>", with the weekday or date behind it where it has one.
    let id: String
    let title: String
    let body: String
    /// Hour and minute, and a weekday or a whole date. Those that repeat name
    /// no calendar and no time zone: half past eight is half past eight where
    /// the phone is, also after a flight and without the app being opened.
    let time: DateComponents
    let repeats: Bool

    /// iOS keeps 64 notifications per app; this leaves some for the rest.
    static let most = 60

    /// What has to be set so that every anchor rings at its time, each day.
    ///
    /// One notification that repeats daily does it, until an anchor is ticked
    /// (or skipped) before its time: then it must stay silent today. Being
    /// told "Morning meds" after having taken them could mean taking them
    /// twice. iOS can't leave out one day, so for that anchor the other six
    /// weekdays repeat, and next week's today is set once. The next time the
    /// day changes (tomorrow, at the latest when the app opens) it is a daily
    /// one again.
    static func all(for day: DayData, now: Date, calendar: Calendar = .current) -> [AnchorNotice] {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let minute = DayData.minuteOfDay(now, calendar: gregorian)
        // Medication first, should there ever be more than fit.
        let ringing = day.anchors.filter { day.rings($0.id) }
            .sorted { ($0.kind.id != "medication" ? 1 : 0, $0.minuteOfDay, $0.id) < ($1.kind.id != "medication" ? 1 : 0, $1.minuteOfDay, $1.id) }
            .prefix(most)
        var room = most - ringing.count
        return ringing.flatMap { a -> [AnchorNotice] in
            let id = "anchor:\(a.id)"
            func notice(_ id: String, _ time: DateComponents, repeats: Bool) -> AnchorNotice {
                AnchorNotice(id: id, title: a.title, body: a.subtitle.isEmpty ? a.clock : a.subtitle, time: time, repeats: repeats)
            }
            let settledEarly = a.minuteOfDay > minute && day.status(of: a, now: now, calendar: gregorian) != .upcoming
            guard settledEarly, room >= 6 else {
                return [notice(id, DateComponents(hour: a.hour, minute: a.minute), repeats: true)]
            }
            room -= 6
            let today = gregorian.component(.weekday, from: now)
            let week = (1...7).filter { $0 != today }.map { weekday in
                notice("\(id):\(weekday)", DateComponents(hour: a.hour, minute: a.minute, weekday: weekday), repeats: true)
            }
            let next = gregorian.date(byAdding: .day, value: 7, to: now) ?? now
            var once = gregorian.dateComponents([.year, .month, .day], from: next)
            (once.calendar, once.hour, once.minute) = (gregorian, a.hour, a.minute)
            return week + [notice("\(id):next", once, repeats: false)]
        }
    }
}

/// The system's notifications for anchors. The app uses
/// `SystemAnchorReminders`; tests use their own.
@MainActor
protocol AnchorReminderScheduling: AnyObject {
    /// Never asks.
    func permission() async -> ReminderPermission
    /// Asks, if it was never asked.
    func ask() async -> ReminderPermission
    /// Exactly these from now on. `settled`: anchors done or skipped today;
    /// what they left in Notification Center goes.
    func set(_ notices: [AnchorNotice], settled: [String]) async
}

#if os(iOS)
@MainActor
final class SystemAnchorReminders: AnchorReminderScheduling {
    private static let prefix = "anchor:"
    private static let printKey = "np"

    func permission() async -> ReminderPermission {
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: return .allowed
        case .denied: return .refused
        case .notDetermined: return .undecided
        @unknown default: return .refused
        }
    }

    func ask() async -> ReminderPermission {
        if await permission() == .undecided {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        }
        return await permission()
    }

    func set(_ notices: [AnchorNotice], settled: [String]) async {
        let center = UNUserNotificationCenter.current()
        // Only what changed is touched: taking a daily one away and adding it
        // again at its very minute would make it miss.
        let wanted = Dictionary(notices.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let pending = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(Self.prefix) }
        let kept = Set(pending.filter { r in
            wanted[r.identifier].map { Self.print($0) == r.content.userInfo[Self.printKey] as? String } ?? false
        }.map(\.identifier))
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { !kept.contains($0) })
        for n in notices where !kept.contains(n.id) {
            let content = UNMutableNotificationContent()
            content.title = n.title
            content.body = n.body
            content.sound = .default
            content.threadIdentifier = "anchors"
            content.userInfo = ["url": DeepLink.url(for: .tab(.home)).absoluteString, Self.printKey: Self.print(n)]
            try? await center.add(UNNotificationRequest(
                identifier: n.id, content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: n.time, repeats: n.repeats)))
        }
        let past = await center.deliveredNotifications().map(\.request.identifier).filter { id in
            settled.contains { id == Self.prefix + $0 || id.hasPrefix(Self.prefix + $0 + ":") }
        }
        if !past.isEmpty { center.removeDeliveredNotifications(withIdentifiers: past) }
    }

    /// Everything that makes a notification what it is.
    private static func print(_ n: AnchorNotice) -> String {
        let t = n.time
        let when = ([t.year, t.month, t.day, t.weekday, t.hour, t.minute].map { $0.map(String.init) ?? "-" }
            + [t.calendar?.timeZone.identifier ?? "-"]).joined(separator: ".")
        return [when, n.repeats ? "r" : "1", n.title, n.body].joined(separator: "\u{1F}")
    }
}
#endif
