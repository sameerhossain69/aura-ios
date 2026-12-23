import Foundation

/// What was heard about a new item, before anything is saved.
public struct Draft: Hashable, Sendable {
    public var title: String?
    public var date: Day?
    public var time: Clock?
    public var durationMinutes: Int?
    public var deadline: Moment?
    public var priority: Priority?
    public var category: String?
    public var reminders: [Int] = []
    public var recurrence: Recurrence?
    public var notes = ""
    public var isEvent = false
    public var isReminder = false
    public var toCalendar = false
    /// "morning" or "evening" when that was all that was said about the time.
    public var partOfDay: String?
    public init() {}
    func with(_ f: (inout Draft) -> Void) -> Draft { var d = self; f(&d); return d }
}

/// Words that point at an existing item: "my 5 PM appointment", "the marketing meeting".
public struct Selection: Hashable, Sendable {
    public var words = "", date: Day?, time: Clock?, eventsOnly = false
    public init(words: String = "", date: Day? = nil, time: Clock? = nil, eventsOnly: Bool = false) { self.words = words; self.date = date; self.time = time; self.eventsOnly = eventsOnly }
}

/// Something the person must settle before the command can run.
public enum Doubt: Hashable, Sendable {
    /// "at 5" with no AM or PM. Holds the morning reading.
    case amPm(Clock)
    case whichDay([Day])
}

public enum Intent: Hashable, Sendable {
    case create(Draft), showDay(Day), showRange(Day, Day, String), showOverdue, showPriority(Priority), nextTask
    case moveUnfinished(from: Day?, to: Day), suggestReschedule, planDay(Day), cancel(Selection), complete(Selection)
    case move(Selection, Day?, Clock?), addReminder(Selection, [Int]), search(String, Day?, Day?), stats, help, say(String), unknown
}

public struct Parsed: Sendable { public var intent: Intent; public var doubts: [Doubt] = [] }
