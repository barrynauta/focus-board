import Pal
import Foundation
import UserNotifications

/// macOS notifications for the Day plan: one when a block starts (a task block has a Start focus
/// button) and one when it ends (Done, or 15 minutes more). Calendar events get none: the calendar app
/// reminds you of those. The pending notifications follow the plan: after every change they are
/// rescheduled. Switch off under the gear menu ("Remind me of planned blocks").
@MainActor
final class BlockReminders: NSObject, UNUserNotificationCenterDelegate {
    static let shared = BlockReminders()

    private let center = UNUserNotificationCenter.current()
    private var active = false
    private var scheduled: [String] = []
    private var lastSignature = ""
    private var asked = false
    private var announced: Set<UUID> = []
    private var started: Set<UUID> = []
    private var bellTimer: Timer?

    private enum ID {
        static let startTask = "BLOCK_START_TASK", startOwn = "BLOCK_START_OWN", end = "BLOCK_END"
        static let focus = "START_FOCUS", done = "DONE", more = "ADD15"
    }

    /// Only the normal app run sends notifications, never the screenshot or test modes.
    func start() {
        center.delegate = self
        let focus = UNNotificationAction(identifier: ID.focus, title: "Start focus", options: [])
        let done = UNNotificationAction(identifier: ID.done, title: "Done", options: [])
        let more = UNNotificationAction(identifier: ID.more, title: "15 minutes more", options: [])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: ID.startTask, actions: [focus], intentIdentifiers: []),
            UNNotificationCategory(identifier: ID.startOwn, actions: [], intentIdentifiers: []),
            UNNotificationCategory(identifier: ID.end, actions: [done, more], intentIdentifiers: []),
        ])
        active = true
        lastSignature = ""
        sync()
        bellTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { _ in
            MainActor.assumeIsolated { BlockReminders.shared.checkBell() }
        }
    }

    /// Two minutes before a block starts: the bell at the bottom right. Waits while the bear visits.
    func checkBell(now: Date = Date()) {
        let store = Store.shared
        guard active, store.data.settings.blockReminders else { return }
        // a block has started (up to 5 minutes ago): the panel says so, and the timer runs for the block
        if let b = store.data.plan.first(where: {
            $0.done != true && !started.contains($0.id) && $0.start <= now && now.timeIntervalSince($0.start) < 300 && $0.end > now
        }), !PalPresenter.shared.isShowing, !BellPresenter.shared.isShowing {
            started.insert(b.id)
            announced.insert(b.id)
            // the timer opening is signal enough; the bell says "Now" only when the timer does not start
            if store.data.settings.blockAutoFocus && store.config.pomodoro { store.startBlockFocus(b) }
            else { BellPresenter.shared.show(text: "Now: \(short(b.title))\n\(hm(b.start)) to \(hm(b.end))") }
            return
        }
        guard let b = store.data.plan.first(where: {
            $0.done != true && !announced.contains($0.id)
                && $0.start.timeIntervalSince(now) <= 120 && $0.start.timeIntervalSince(now) > 0
        }) else { return }
        guard !PalPresenter.shared.isShowing, !BellPresenter.shared.isShowing else { return }
        announced.insert(b.id)
        let title = short(b.title)
        let mins = Int((b.start.timeIntervalSince(now) / 60).rounded())
        let when = mins <= 1 ? "in a minute" : "in two minutes"
        BellPresenter.shared.show(text: "\(title)\ncoming up \(when)")
    }

    /// Called after every save; does nothing when the plan did not change.
    func sync() {
        guard active else { return }
        let store = Store.shared
        let now = Date()
        let on = store.data.settings.blockReminders
        let upcoming = on ? store.data.plan.filter { $0.done != true && $0.end > now } : []
        let signature = upcoming.map { "\($0.id)|\($0.start.timeIntervalSince1970)|\($0.minutes)|\($0.title)" }
            .sorted().joined(separator: ";")
        guard signature != lastSignature else { return }
        lastSignature = signature
        center.removePendingNotificationRequests(withIdentifiers: scheduled)
        scheduled = []
        guard !upcoming.isEmpty else { return }
        if !asked {
            asked = true
            center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
        // macOS keeps at most 64 pending notifications per app: the nearest blocks first
        for b in upcoming.sorted(by: { $0.start < $1.start }).prefix(30) {
            if b.start > now {
                let c = UNMutableNotificationContent()
                c.title = "Now: \(b.title)"
                c.body = "\(hm(b.start)) to \(hm(b.end)), \(minutesText(b.minutes))"
                c.sound = .default
                c.categoryIdentifier = b.key != nil && store.config.pomodoro ? ID.startTask : ID.startOwn
                c.userInfo = ["block": b.id.uuidString]
                add("block-start-\(b.id.uuidString)", c, at: b.start)
            }
            let e = UNMutableNotificationContent()
            e.title = "Time's up: \(b.title)"
            e.body = "Planned until \(hm(b.end)). Done, or 15 minutes more?"
            e.sound = .default
            e.categoryIdentifier = ID.end
            e.userInfo = ["block": b.id.uuidString]
            add("block-end-\(b.id.uuidString)", e, at: b.end)
        }
    }

    private func add(_ id: String, _ content: UNNotificationContent, at date: Date) {
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        center.add(UNNotificationRequest(identifier: id, content: content,
                                         trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
        scheduled.append(id)
    }

    private func short(_ t: String) -> String { t.count > 70 ? String(t.prefix(67)) + "..." : t }

    private func hm(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f.string(from: d)
    }

    // MARK: delegate

    /// Show the banner also while Focus Board is the active app.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let action = response.actionIdentifier
        let blockID = response.notification.request.content.userInfo["block"] as? String
        Task { @MainActor in
            defer { completionHandler() }
            let store = Store.shared
            guard let blockID, let id = UUID(uuidString: blockID),
                  let b = store.data.plan.first(where: { $0.id == id }) else { return }
            switch action {
            case ID.focus: if let key = b.key { store.focus(on: key) }
            case ID.done: if b.done != true { store.toggleBlockDone(b) }
            case ID.more: store.updateBlock(b.id, minutes: b.minutes + 15)
            default: break
            }
        }
    }
}
