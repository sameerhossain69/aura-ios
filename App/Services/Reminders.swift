import AuraCore
import UserNotifications

/// iOS keeps at most 64 waiting notifications for an app. AURA hands over the soonest ones and tops the queue up
/// every time it runs. They are local, so they ring with no internet and with the app closed.
@MainActor
final class Reminders: NSObject, UNUserNotificationCenterDelegate {
    private let store: Store, settings: Settings
    private let center = UNUserNotificationCenter.current()
    private var again = false, running = false
    static let slots = 48

    init(store: Store, settings: Settings) { self.store = store; self.settings = settings }

    func registerButtons() {
        center.setNotificationCategories([UNNotificationCategory(identifier: "task", actions: [
            UNNotificationAction(identifier: "done", title: "Done"), UNNotificationAction(identifier: "snooze", title: "Snooze 10 min"),
        ], intentIdentifiers: [])])
    }

    func allowed() async -> UNAuthorizationStatus { await center.notificationSettings().authorizationStatus }
    func ask() async -> Bool {
        let ok = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        settings.asked = true
        await refresh()
        return ok
    }

    func refresh() async {
        // Changes that come in while the queue is being rebuilt cause one more pass, never two at once.
        if running { again = true; return }
        running = true
        repeat { again = false; await rebuild() } while again
        running = false
    }

    private func rebuild() async {
        let now = Moment.now(), tasks = store.tasks
        var want: [UNNotificationRequest] = []
        let due = upcoming(tasks, now)
        for r in due.prefix(Self.slots) { want.append(request("r|\(r.occurrence.id)|\(r.minutesBefore)", content(r.occurrence, at: r.at), r.at)) }
        // If more are waiting than iOS will hold, say so before the queue runs dry.
        if due.count > Self.slots {
            let c = UNMutableNotificationContent(); c.title = "Open AURA for a moment"; c.body = "iPhone only holds so many reminders at once. Opening AURA lines up the next ones."; c.sound = .default
            want.append(request("q|more", c, due[Self.slots - 1].at.adding(minutes: 1)))
        }
        for k in 0..<5 {
            let day = now.day.adding(days: k)
            if let t = settings.morning, day.at(t) > now { want.append(request("b|m|\(day)", briefing("Your day", Planner.morningBriefing(tasks, day.at(t))), day.at(t))) }
            // Only today's evening is known well enough to say what was finished.
            if let t = settings.evening, day.at(t) > now { want.append(request("b|e|\(day)", briefing("Wrapping up", k == 0 ? Planner.eveningSummary(tasks, store.completions, day.at(t)) : "Open AURA to see what's left from today."), day.at(t))) }
        }
        let waiting = await center.pendingNotificationRequests().map(\.identifier), wanted = Set(want.map(\.identifier))
        let open = Set(tasks.filter { !$0.completed }.map(\.id))
        let stale = waiting.filter { id in
            // Snoozed and test ones stay, unless their task is finished or gone.
            if id.hasPrefix("s|") { return !open.contains(String(id.dropFirst(2).split(separator: "@")[0])) }
            // iOS removes in the background, even after a newer request with the same name was added. So one that is
            // still wanted is never removed; adding it again replaces it.
            return !id.hasPrefix("t|") && !wanted.contains(id)
        }
        if !stale.isEmpty { center.removePendingNotificationRequests(withIdentifiers: stale) }
        // Look again afterwards, because a reminder that silently isn't there is the worst thing this app could do.
        var missing = want
        for _ in 0..<3 where !missing.isEmpty {
            for r in missing { try? await center.add(r) }
            let there = Set(await center.pendingNotificationRequests().map(\.identifier)), soon = Moment.now()
            missing = want.filter { r in !there.contains(r.identifier) && ((r.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()).map { Moment($0) > soon } ?? false }
        }
    }

    private func upcoming(_ tasks: [AuraTask], _ now: Moment) -> [DueReminder] {
        // Look further ahead only when there is room.
        for days in [14, 90, 400] {
            let r = Schedule.reminders(tasks, after: now, until: now.adding(days: days))
            if r.count > Self.slots || days == 400 { return Array(r.prefix(Self.slots + 1)) }
        }
        return []
    }

    private func request(_ id: String, _ c: UNNotificationContent, _ at: Moment) -> UNNotificationRequest {
        // Wall-clock time, so a reminder for 9 AM stays at 9 AM when you travel, the same as on Android.
        let d = at.day, t = at.clock
        return UNNotificationRequest(identifier: id, content: c, trigger: UNCalendarNotificationTrigger(dateMatching: DateComponents(year: d.year, month: d.month, day: d.day, hour: t.hour, minute: t.minute, second: t.secs % 60), repeats: false))
    }
    private func briefing(_ title: String, _ text: String) -> UNNotificationContent { let c = UNMutableNotificationContent(); c.title = title; c.body = text; c.sound = .default; c.threadIdentifier = "briefing"; return c }

    private func content(_ o: Occurrence, at: Moment) -> UNNotificationContent {
        let c = UNMutableNotificationContent()
        c.title = o.task.title; c.sound = .default; c.categoryIdentifier = "task"; c.threadIdentifier = o.task.id
        c.userInfo = ["task": o.task.id, "day": o.date?.description ?? ""]
        let when = Phrases.when(o, at.day)
        if let a = o.start ?? o.deadline {
            let m = (a.secs - at.secs) / 60
            let left = m < 60 ? Phrases.plural(m, "minute") : m < 1440 ? Phrases.plural(m / 60, "hour") + (m % 60 > 0 ? " \(m % 60) min" : "") : Phrases.plural(m / 1440, "day")
            c.body = m > 0 ? "In \(left), \(when)" : "Now"
        } else { c.body = when.capitalizedFirst }
        if !o.task.details.isEmpty { c.body += "\n\(o.task.details)" }
        return c
    }

    func testSoon() async {
        let c = UNMutableNotificationContent(); c.title = "Test reminder"; c.body = "It works. Real reminders arrive the same way."; c.sound = .default
        try? await center.add(UNNotificationRequest(identifier: "t|test", content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 10, repeats: false)))
    }
    func waitingCount() async -> Int { await center.pendingNotificationRequests().count }
    func clearShown() { center.removeAllDeliveredNotifications() }
    func clearShown(task: String) async {
        let ids = await center.deliveredNotifications().filter { $0.request.content.userInfo["task"] as? String == task }.map(\.request.identifier)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    // MARK: Buttons

    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .sound, .list] }

    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        let info = r.notification.request.content.userInfo, action = r.actionIdentifier
        guard let id = info["task"] as? String else { return }
        await handle(action, id, (info["day"] as? String).flatMap { Day($0) })
    }

    private func handle(_ action: String, _ id: String, _ day: Day?) async {
        guard let t = store.tasks.first(where: { $0.id == id }) else { return }
        let o = Occurrence(t, day ?? t.date)
        switch action {
        case "done": store.complete(o); await refresh(); await Model.shared.sync.sync()
        case "snooze": try? await center.add(UNNotificationRequest(identifier: "s|\(o.id)", content: content(o, at: Moment.now().adding(minutes: 10)), trigger: UNTimeIntervalNotificationTrigger(timeInterval: 600, repeats: false)))
        default: Model.shared.chat.openTask = id
        }
    }
}
