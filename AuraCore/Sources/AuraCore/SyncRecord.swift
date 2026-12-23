import Foundation

/// The field values the backend and the Android app use. Both phones must spell every value the same way.
public enum Wire {
    public static func fields(_ t: AuraTask) -> [String: Any] {
        func v(_ x: Any?) -> Any { x ?? NSNull() }
        return ["title": t.title, "description": t.details, "date": v(t.date?.description), "startTime": v(t.startTime?.description), "durationMinutes": v(t.durationMinutes), "deadline": v(t.deadline?.description),
                "priority": t.priority.code, "category": t.category, "reminders": t.reminders.map(String.init).joined(separator: ","), "completed": t.completed, "completedAt": v(t.completedAt?.description),
                "recurrence": v(t.recurrence?.rrule), "doneThrough": v(t.doneThrough?.description), "excludedDates": t.excludedDates.sorted().map(\.description).joined(separator: ","), "notes": t.notes, "isEvent": t.isEvent,
                "syncToCalendar": t.syncToCalendar, "remindersActiveFrom": v(t.remindersActiveFrom?.description)]
    }

    /// Lays received fields over what is already here, so a field this version doesn't get stays as it was.
    public static func task(_ id: String, _ f: [String: Any], over old: AuraTask? = nil) -> AuraTask? {
        var t = old ?? AuraTask(id: id, title: "")
        func s(_ k: String) -> String? { f[k] as? String }
        func set<T>(_ k: String, _ p: WritableKeyPath<AuraTask, T>, _ make: (Any) -> T?) { if let x = f[k], let y = make(x) { t[keyPath: p] = y } }
        func opt<T>(_ k: String, _ p: WritableKeyPath<AuraTask, T?>, _ make: (Any) -> T?) { if let x = f[k] { t[keyPath: p] = x is NSNull ? nil : make(x) } }
        func bool(_ x: Any) -> Bool? { x as? Bool ?? (x as? NSNumber)?.boolValue }
        set("title", \.title) { $0 as? String }; set("description", \.details) { $0 as? String }; set("category", \.category) { $0 as? String }; set("notes", \.notes) { $0 as? String }
        opt("date", \.date) { ($0 as? String).flatMap { Day($0) } }; opt("startTime", \.startTime) { ($0 as? String).flatMap { Clock($0) } }; opt("durationMinutes", \.durationMinutes) { $0 as? Int ?? ($0 as? NSNumber)?.intValue }
        opt("deadline", \.deadline) { ($0 as? String).flatMap { Moment($0) } }; opt("completedAt", \.completedAt) { ($0 as? String).flatMap { Moment($0) } }; opt("doneThrough", \.doneThrough) { ($0 as? String).flatMap { Day($0) } }
        opt("remindersActiveFrom", \.remindersActiveFrom) { ($0 as? String).flatMap { Moment($0) } }
        set("priority", \.priority) { ($0 as? String).flatMap { Priority(code: $0) } }
        set("reminders", \.reminders) { ($0 as? String)?.split(separator: ",").compactMap { Int($0) } }
        set("excludedDates", \.excludedDates) { ($0 as? String).map { Set($0.split(separator: ",").compactMap { Day(String($0)) }) } }
        set("completed", \.completed, bool); set("isEvent", \.isEvent, bool); set("syncToCalendar", \.syncToCalendar, bool)
        if f["recurrence"] != nil { t.recurrence = s("recurrence").flatMap { r in (t.date ?? t.deadline?.day).flatMap { Recurrence(rrule: r, start: $0) } } }
        return t.title.isEmpty ? nil : t
    }

    public static func fields(_ c: Completion) -> [String: Any] {
        ["taskUid": c.taskId, "occurrence": c.occurrence?.description ?? NSNull(), "title": c.title, "priority": c.priority.code, "category": c.category, "at": c.at.description, "onTime": c.onTime, "previousDoneThrough": c.previousDoneThrough?.description ?? NSNull()]
    }
    public static func completion(_ id: String, _ f: [String: Any]) -> Completion? {
        guard let task = f["taskUid"] as? String, let at = (f["at"] as? String).flatMap({ Moment($0) }) else { return nil }
        return Completion(id: id, taskId: task, occurrence: (f["occurrence"] as? String).flatMap { Day($0) }, title: f["title"] as? String ?? "", priority: (f["priority"] as? String).flatMap { Priority(code: $0) } ?? .medium,
                          category: f["category"] as? String ?? "General", at: at, onTime: f["onTime"] as? Bool ?? true, previousDoneThrough: (f["previousDoneThrough"] as? String).flatMap { Day($0) })
    }

    /// Only what changed since the last sync is sent, so an edit here can't undo a different edit made elsewhere.
    public static func changed(_ now: [String: Any], since old: [String: Any]?) -> [String: Any] {
        guard let old else { return now }
        return now.filter { k, v in old[k].map { plain($0) != plain(v) } ?? true }
    }
    /// JSON values read back from disk have other Swift types than fresh ones, so they are compared by meaning.
    private static func plain(_ v: Any) -> String {
        if v is NSNull { return "null" }
        if let s = v as? String { return "s" + s }
        return (v as? NSNumber).map { "n\($0.doubleValue)" } ?? "\(v)"
    }
}
