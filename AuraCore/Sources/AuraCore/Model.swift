import Foundation

public enum Priority: Int, CaseIterable, Comparable, Sendable {
    case low, medium, high, urgent
    public var label: String { ["Low", "Medium", "High", "Urgent"][rawValue] }
    /// The spelling shared with Android and the backend.
    public var code: String { label.uppercased() }
    public init?(code: String) { guard let p = Priority.allCases.first(where: { $0.code == code.uppercased() }) else { return nil }; self = p }
    public static func < (a: Priority, b: Priority) -> Bool { a.rawValue < b.rawValue }
}

public let defaultCategories = ["General", "Study", "Work", "Personal", "Health", "Shopping", "Finance"]

/// One row in the list. A repeating task is a single row: `date` is its first day and never moves, and
/// `doneThrough` is the last day that was ticked off.
public struct AuraTask: Hashable, Identifiable, Sendable {
    /// Shared by every phone, so the same task is never doubled.
    public var id: String
    public var title: String
    public var details = ""
    public var date: Day?
    public var startTime: Clock?
    public var durationMinutes: Int?
    public var deadline: Moment?
    public var priority: Priority = .medium
    public var category = "General"
    /// Minutes before the start, or before the deadline when there is no start.
    public var reminders: [Int] = []
    public var completed = false
    public var completedAt: Moment?
    public var recurrence: Recurrence?
    public var doneThrough: Day?
    public var excludedDates: Set<Day> = []
    public var notes = ""
    public var isEvent = false
    public var syncToCalendar = false
    /// Reminder times earlier than this never ring. Set when the timing is made or edited.
    public var remindersActiveFrom: Moment?

    public init(id: String = "", title: String, details: String = "", date: Day? = nil, startTime: Clock? = nil, durationMinutes: Int? = nil, deadline: Moment? = nil,
                priority: Priority = .medium, category: String = "General", reminders: [Int] = [], completed: Bool = false, completedAt: Moment? = nil, recurrence: Recurrence? = nil,
                doneThrough: Day? = nil, excludedDates: Set<Day> = [], notes: String = "", isEvent: Bool = false, syncToCalendar: Bool = false, remindersActiveFrom: Moment? = nil) {
        self.id = id; self.title = title; self.details = details; self.date = date; self.startTime = startTime; self.durationMinutes = durationMinutes; self.deadline = deadline
        self.priority = priority; self.category = category; self.reminders = reminders; self.completed = completed; self.completedAt = completedAt; self.recurrence = recurrence
        self.doneThrough = doneThrough; self.excludedDates = excludedDates; self.notes = notes; self.isEvent = isEvent; self.syncToCalendar = syncToCalendar; self.remindersActiveFrom = remindersActiveFrom
    }

    public func with(_ change: (inout AuraTask) -> Void) -> AuraTask { var t = self; change(&t); return t }
}

/// A task on one real day.
public struct Occurrence: Hashable, Identifiable, Sendable {
    public var task: AuraTask
    public var date: Day?
    public init(_ task: AuraTask, _ date: Day?) { self.task = task; self.date = date }
    public var id: String { "\(task.id)@\(date.map { "\($0)" } ?? "")" }

    public var start: Moment? { date.flatMap { d in task.startTime.map { d.at($0) } } }
    public var deadline: Moment? {
        guard let due = task.deadline else { return nil }
        guard task.recurrence != nil, let first = task.date, let date else { return due }
        return due.adding(days: date.n - first.n)
    }
    /// The moment reminders count back from. Items with only a date use 9 AM.
    public var anchor: Moment? { start ?? deadline ?? date?.at(9, 0) }
    /// After this an unfinished item is overdue.
    public var dueBy: Moment? {
        deadline ?? start?.adding(minutes: task.durationMinutes ?? 0) ?? date?.adding(days: max(1, (task.durationMinutes ?? 0) / 1440)).start
    }
    var sortMoment: Moment { start ?? deadline ?? date?.at(23, 59) ?? Moment(secs: Int.max / 2) }
}
