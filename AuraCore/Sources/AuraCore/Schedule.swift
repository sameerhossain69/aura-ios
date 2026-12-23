import Foundation

public enum TaskFilter: String, CaseIterable, Sendable {
    case today = "TODAY", tomorrow = "TOMORROW", upcoming = "UPCOMING", overdue = "OVERDUE", completed = "COMPLETED", all = "ALL"
    public var label: String { rawValue.capitalized }
}

public struct DueReminder: Hashable, Sendable { public var occurrence: Occurrence; public var minutesBefore: Int; public var at: Moment }

/// Anything with a time rings unless it is turned off: at the start, or an hour before a deadline.
public func defaultReminders(hasStart: Bool, hasDeadline: Bool) -> [Int] { hasStart ? [0] : hasDeadline ? [60] : [] }

/// Every date question is answered here, so the screens, reminders and assistant always agree.
public enum Schedule {
    static func anchorDate(_ t: AuraTask) -> Day? { t.date ?? t.deadline?.day }

    static func first(_ t: AuraTask, from: Day) -> Day? {
        guard let start = anchorDate(t) else { return nil }
        guard let rule = t.recurrence else { return start >= from ? start : nil }
        var d = rule.first(start: start, onOrAfter: from)
        while let x = d, t.excludedDates.contains(x) { d = rule.first(start: start, onOrAfter: x.adding(days: 1)) }
        return d
    }

    public static func occurs(_ t: AuraTask, on day: Day) -> Bool { first(t, from: day) == day }

    public static func occurrences(_ t: AuraTask, _ from: Day, _ to: Day) -> [Occurrence] {
        var out: [Occurrence] = [], d = first(t, from: from)
        while let x = d, x <= to {
            out.append(Occurrence(t, x))
            if t.recurrence == nil { break }
            d = first(t, from: x.adding(days: 1))
        }
        return out
    }

    public static func isDone(_ o: Occurrence) -> Bool {
        guard o.task.recurrence != nil, let d = o.date else { return o.task.completed }
        return o.task.doneThrough.map { d <= $0 } ?? false
    }

    /// The one that matters now: for a repeating task, the latest that has arrived and isn't done, otherwise the next.
    public static func current(_ t: AuraTask, _ today: Day) -> Occurrence? {
        guard t.recurrence != nil, let start = anchorDate(t) else { return Occurrence(t, anchorDate(t)) }
        guard var latest = first(t, from: t.doneThrough?.adding(days: 1) ?? start) else { return nil }
        if latest > today { return Occurrence(t, latest) }
        var probe = today
        while probe > latest { if occurs(t, on: probe) { latest = probe; break }; probe = probe.adding(days: -1) }
        return Occurrence(t, latest)
    }

    public static func open(_ tasks: [AuraTask], _ today: Day) -> [Occurrence] { tasks.filter { !$0.completed }.compactMap { current($0, today) } }

    public static func isOverdue(_ o: Occurrence, _ now: Moment) -> Bool { !isDone(o) && !o.task.isEvent && (o.dueBy.map { $0 <= now } ?? false) }

    public static func onDay(_ tasks: [AuraTask], _ day: Day) -> [Occurrence] { tasks.filter { occurs($0, on: day) }.map { Occurrence($0, day) }.stable(byTime) }

    public static func byTime(_ a: Occurrence, _ b: Occurrence) -> Bool {
        if a.sortMoment != b.sortMoment { return a.sortMoment < b.sortMoment }
        if a.task.priority != b.task.priority { return a.task.priority > b.task.priority }
        return a.task.title.lowercased() < b.task.title.lowercased()
    }
    public static func byPriority(_ a: Occurrence, _ b: Occurrence) -> Bool {
        if a.task.priority != b.task.priority { return a.task.priority > b.task.priority }
        if a.sortMoment != b.sortMoment { return a.sortMoment < b.sortMoment }
        return a.task.title.lowercased() < b.task.title.lowercased()
    }

    public static func filter(_ tasks: [AuraTask], _ f: TaskFilter, _ now: Moment) -> [Occurrence] {
        let today = now.day
        switch f {
        case .today: return onDay(tasks, today).filter { !isDone($0) }
        case .tomorrow: return onDay(tasks, today.adding(days: 1)).filter { !isDone($0) }
        case .upcoming:
            return tasks.filter { !$0.completed }.compactMap { t -> Occurrence? in
                if t.recurrence == nil { return Occurrence(t, anchorDate(t)) }
                return first(t, from: max(today.adding(days: 1), t.doneThrough?.adding(days: 1) ?? today)).map { Occurrence(t, $0) }
            }.filter { $0.date.map { $0 > today } ?? false }.stable(byTime)
        case .overdue: return open(tasks, today).filter { isOverdue($0, now) }.stable(byTime)
        case .completed: return doneList(tasks).stable { ($0.task.completedAt?.secs ?? .min) > ($1.task.completedAt?.secs ?? .min) }
        case .all: return open(tasks, today).stable(byTime) + doneList(tasks)
        }
    }
    private static func doneList(_ tasks: [AuraTask]) -> [Occurrence] { tasks.filter(\.completed).map { Occurrence($0, anchorDate($0)) } }

    /// The next open item with a real time.
    public static func next(_ tasks: [AuraTask], _ now: Moment) -> Occurrence? {
        tasks.filter { !$0.completed }.compactMap { t -> Occurrence? in
            guard let a = first(t, from: now.day) else { return nil }
            var list = [Occurrence(t, a)]
            if t.recurrence != nil, let b = first(t, from: a.adding(days: 1)) { list.append(Occurrence(t, b)) }
            return list.first { o in !isDone(o) && ((o.start ?? o.deadline).map { $0 > now } ?? false) }
        }.stable { ($0.start ?? $0.deadline)! < ($1.start ?? $1.deadline)! }.first
    }

    // MARK: Reminders

    /// Reminders with after < time <= until, soonest first.
    public static func reminders(_ tasks: [AuraTask], after: Moment, until: Moment) -> [DueReminder] {
        tasks.filter { !$0.completed && !$0.reminders.isEmpty }.flatMap { t -> [DueReminder] in
            let ahead = (until.secs - after.secs) / 86400 + t.reminders.max()! / 1440 + 2
            return occurrences(t, after.day.adding(days: -1), after.day.adding(days: ahead)).flatMap(triggers).filter { $0.at > after && $0.at <= until }
        }.stable { $0.at < $1.at }
    }

    public static func nextReminder(_ tasks: [AuraTask], after: Moment) -> DueReminder? {
        tasks.filter { !$0.completed && !$0.reminders.isEmpty }.compactMap { t -> DueReminder? in
            var found: [DueReminder] = [], d = first(t, from: after.day.adding(days: -1)), seen = 0
            while let x = d, seen < 400 {
                let hits = triggers(Occurrence(t, x)).filter { $0.at > after }
                found += hits
                if t.recurrence == nil || (!found.isEmpty && hits.count == Set(t.reminders).count) { break }
                d = first(t, from: x.adding(days: 1)); seen += 1
            }
            return found.stable { $0.at < $1.at }.first
        }.stable { $0.at < $1.at }.first
    }

    private static func triggers(_ o: Occurrence) -> [DueReminder] {
        guard !isDone(o), let anchor = o.anchor else { return [] }
        return o.task.reminders.uniqued().map { DueReminder(occurrence: o, minutesBefore: $0, at: anchor.adding(minutes: -$0)) }
            .filter { r in o.task.remindersActiveFrom.map { r.at >= $0 } ?? true }
    }

    // MARK: Changes

    public static func complete(_ o: Occurrence, _ now: Moment) -> AuraTask {
        guard o.task.recurrence != nil, let d = o.date else { return o.task.with { $0.completed = true; $0.completedAt = now } }
        let done = max(d, o.task.doneThrough ?? d), finished = first(o.task, from: done.adding(days: 1)) == nil
        return o.task.with { $0.doneThrough = done; $0.completed = finished; $0.completedAt = finished ? now : nil }
    }

    /// Moves a task to another day or time, keeping its deadline sensible.
    public static func move(_ t: AuraTask, _ date: Day, _ time: Clock?, _ now: Moment) -> AuraTask {
        if t.date == nil, let due = t.deadline { return t.with { $0.deadline = date.at(time ?? due.clock); $0.remindersActiveFrom = now } }
        let shift = t.date.map { date.n - $0.n } ?? 0
        var due = t.deadline
        if let d = due, date.at(time ?? t.startTime ?? Clock(0, 0)) > d { due = d.adding(days: max(shift, 1)) }
        return t.with { $0.date = date; $0.startTime = time ?? t.startTime; $0.deadline = due; $0.remindersActiveFrom = now }
    }
}

extension Array {
    /// Swift doesn't promise to keep equal items in order, and the Android version does.
    func stable(_ less: (Element, Element) -> Bool) -> [Element] {
        enumerated().sorted { less($0.element, $1.element) || (!less($1.element, $0.element) && $0.offset < $1.offset) }.map(\.element)
    }
}
extension Array where Element: Hashable { public func uniqued() -> [Element] { var s = Set<Element>(); return filter { s.insert($0).inserted } } }
