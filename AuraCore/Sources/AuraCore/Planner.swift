import Foundation

public struct Slot: Sendable { public var occurrence: Occurrence; public var start: Clock; public var minutes: Int }
public struct DayPlan: Sendable { public var date: Day; public var fixed: [Occurrence]; public var suggested: [Slot]; public var unplaced: [Occurrence] }
public struct Suggestion: Hashable, Sendable { public var occurrence: Occurrence; public var date: Day; public var time: Clock?; public var reason: String }

public struct Completion: Hashable, Identifiable, Sendable {
    public var id: String, taskId: String, occurrence: Day?, title: String, priority: Priority, category: String, at: Moment, onTime: Bool, previousDoneThrough: Day?
    public init(id: String, taskId: String, occurrence: Day?, title: String, priority: Priority, category: String, at: Moment, onTime: Bool, previousDoneThrough: Day?) {
        self.id = id; self.taskId = taskId; self.occurrence = occurrence; self.title = title; self.priority = priority; self.category = category; self.at = at; self.onTime = onTime; self.previousDoneThrough = previousDoneThrough
    }
}
public struct Stats: Sendable {
    public var today: Int, week: [(date: Day, completed: Int)], onTimePercent: Int?, streak: Int, byCategory: [(name: String, count: Int)]
    public var weekTotal: Int { week.reduce(0) { $0 + $1.completed } }
}

/// Suggestions only. Nothing here changes a task.
public enum Planner {
    public static func planDay(_ tasks: [AuraTask], _ day: Day, _ now: Moment, from: Clock = Clock(9, 0), to: Clock = Clock(21, 0)) -> DayPlan {
        let today = now.day
        let all = Schedule.onDay(tasks, day).filter { !Schedule.isDone($0) }, fixed = all.filter { $0.start != nil }
        let earlier = day == today ? Schedule.open(tasks, today).filter { $0.date == nil || ($0.date! < today && !$0.task.isEvent) } : []
        let loose = (all.filter { $0.start == nil } + earlier).uniqued().stable(Schedule.byPriority)
        var busy = fixed.map { o -> (Int, Int) in let s = o.task.startTime!.minuteOfDay; return (s, s + (o.task.durationMinutes ?? 60)) }
        let open = day == today ? max(from.minuteOfDay, up(now.clock.minuteOfDay + 5)) : from.minuteOfDay
        var slots: [Slot] = [], left: [Occurrence] = []
        for o in loose {
            let need = min(max(o.task.durationMinutes ?? 60, 15), 600)
            let limit = o.deadline.flatMap { $0.day == day ? min($0.clock.minuteOfDay, to.minuteOfDay) : nil } ?? to.minuteOfDay
            var s = open, found: Int?
            while s + need <= limit {
                guard let hit = busy.first(where: { s < $0.1 + 10 && $0.0 < s + need + 10 }) else { found = s; break }
                s = max(up(hit.1 + 10), s + 5)
            }
            if let f = found { slots.append(Slot(occurrence: o, start: Clock(f / 60, f % 60), minutes: need)); busy.append((f, f + need)) } else { left.append(o) }
        }
        return DayPlan(date: day, fixed: fixed, suggested: slots.stable { $0.start < $1.start }, unplaced: left)
    }
    private static func up(_ m: Int) -> Int { (m + 14) / 15 * 15 }

    /// Where each unfinished item could go: soonest for urgent work, the lightest day for the rest.
    public static func suggestReschedule(_ tasks: [AuraTask], _ now: Moment) -> [Suggestion] {
        let today = now.day
        let late = Schedule.open(tasks, today).filter { $0.task.recurrence == nil && Schedule.isOverdue($0, now) }.stable(Schedule.byPriority)
        var load: [Day: Int] = [:]
        for k in 0...4 { let d = today.adding(days: k); load[d] = Schedule.onDay(tasks, d).filter { !Schedule.isDone($0) && !Schedule.isOverdue($0, now) }.count }
        return late.map { o in
            let urgent = o.task.priority >= .high
            let day: Day
            if urgent, now.clock < Clock(18, 0), o.task.startTime.map({ $0 > now.clock }) ?? true { day = today }
            else if urgent { day = today.adding(days: 1) }
            else { day = load.filter { $0.key > today }.min { ($0.value, $0.key.n) < ($1.value, $1.key.n) }!.key }
            load[day, default: 0] += 1
            return Suggestion(occurrence: o, date: day, time: o.task.startTime, reason: urgent ? "\(o.task.priority.label) priority, so as soon as possible" : "your lightest day coming up")
        }
    }

    public static func stats(_ done: [Completion], _ today: Day) -> Stats {
        let byDay = Dictionary(grouping: done) { $0.at.day }.mapValues(\.count)
        let week = (0...6).reversed().map { today.adding(days: -$0) }.map { (date: $0, completed: byDay[$0] ?? 0) }
        let recent = done.filter { $0.at.day >= today.adding(days: -6) }
        var streak = 0, d = byDay[today] != nil ? today : today.adding(days: -1)
        while byDay[d] != nil { streak += 1; d = d.adding(days: -1) }
        let cats = Dictionary(grouping: recent, by: \.category).map { (name: $0.key, count: $0.value.count) }.sorted { ($1.count, $0.name) < ($0.count, $1.name) }
        return Stats(today: byDay[today] ?? 0, week: week, onTimePercent: recent.isEmpty ? nil : recent.filter(\.onTime).count * 100 / recent.count, streak: streak, byCategory: cats)
    }

    public static func morningBriefing(_ tasks: [AuraTask], _ now: Moment) -> String {
        let today = now.day, items = Schedule.onDay(tasks, today).filter { !Schedule.isDone($0) }
        let late = Schedule.filter(tasks, .overdue, now).filter { $0.date != today }.count
        var s = items.isEmpty ? "Nothing is scheduled today." : "You have \(Phrases.plural(items.count, "item")) today."
        if let f = items.first(where: { ($0.start ?? $0.deadline).map { $0 > now } ?? false }) { s += " First up: \(f.task.title), \(Phrases.time((f.start ?? f.deadline)!.clock))." }
        if late > 0 { s += " \(Phrases.plural(late, "task")) from earlier \(late == 1 ? "is" : "are") still open." }
        return s
    }

    public static func eveningSummary(_ tasks: [AuraTask], _ done: [Completion], _ now: Moment) -> String {
        let today = now.day, open = Schedule.onDay(tasks, today).filter { !Schedule.isDone($0) && !$0.task.isEvent }
        let base = "You finished \(Phrases.plural(done.filter { $0.at.day == today }.count, "task")) today."
        if open.isEmpty { return "\(base) Nothing is left over." }
        return "\(base) Still open: \(Phrases.list(open.prefix(3).map(\.task.title)))\(open.count > 3 ? " and \(open.count - 3) more" : ""). Open AURA to reschedule."
    }
}
