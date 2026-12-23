import Foundation

/// Reads the backend's JSON. Anything malformed becomes `.unknown`, so a bad answer can't change data.
public enum AiIntent {
    public static func decode(_ data: Data) -> Parsed {
        guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return Parsed(intent: .unknown) }
        return Parsed(intent: read(o))
    }

    private static func read(_ o: [String: Any]) -> Intent {
        func str(_ k: String, _ from: [String: Any]? = nil) -> String? {
            let v = (from ?? o)[k]
            let s = (v as? String)?.trimmed ?? (v as? NSNumber).map { CFGetTypeID($0) == CFBooleanGetTypeID() ? ($0.boolValue ? "true" : "false") : "\($0)" }
            return s.flatMap { $0.isEmpty || $0 == "null" ? nil : $0 }
        }
        func day(_ k: String) -> Day? { str(k).flatMap { Day($0) } }
        func clock(_ k: String) -> Clock? { str(k).flatMap { Clock(String($0.prefix(5))) } }
        func ints(_ k: String) -> [Int] { ((o[k] as? [Any]) ?? []).compactMap { ($0 as? NSNumber)?.intValue ?? ($0 as? String).flatMap { Int($0) } }.filter { (0...525_600).contains($0) } }
        // The model is told to ask when unsure, and its question goes straight to the person.
        if let q = str("question") { return .say(q.hasSuffix("?") ? q : q + "?") }
        let sel = Selection(words: str("target") ?? "", date: day("targetDate"), time: clock("targetTime"))
        let usable = !sel.words.isBlank || sel.date != nil || sel.time != nil
        switch str("intent") {
        case "create":
            var d = Draft()
            d.title = str("title").map { String($0.prefix(200)) }; d.date = day("date"); d.time = clock("time")
            d.durationMinutes = str("durationMinutes").flatMap { Double($0) }.map { Int($0) }.flatMap { (1...10080).contains($0) ? $0 : nil }
            d.deadline = str("deadline").flatMap { Moment(String($0.prefix(16))) }; d.priority = str("priority").flatMap { Priority(code: $0) }
            d.category = str("category").map { String($0.prefix(40)) }; d.reminders = Array(ints("reminders").prefix(10)); d.notes = String((str("notes") ?? "").prefix(2000))
            d.isEvent = str("isEvent") == "true"; d.isReminder = str("isReminder") == "true"; d.toCalendar = str("toCalendar") == "true"
            if let r = o["recurrence"] as? [String: Any], let f = str("frequency", r).flatMap({ Frequency(rawValue: $0.uppercased()) }) {
                let days = ((r["days"] as? [Any]) ?? []).compactMap { ($0 as? String).flatMap(TextScanner.weekday) }
                d.recurrence = Recurrence(f, interval: min(max(str("interval", r).flatMap { Double($0) }.map { Int($0) } ?? 1, 1), 366), days: f == .weekly ? Set(days) : [], until: str("until", r).flatMap { Day($0) })
            }
            return .create(d)
        case "show_day": return day("date").map { .showDay($0) } ?? .unknown
        case "show_range": if let a = day("from"), let b = day("to"), b >= a, b.n < a.n + 400 { return .showRange(a, b, "that period") }; return .unknown
        case "show_overdue": return .showOverdue
        case "next_task": return .nextTask
        case "move_unfinished": return day("to").map { .moveUnfinished(from: day("from"), to: $0) } ?? .suggestReschedule
        case "suggest_reschedule": return .suggestReschedule
        case "plan_day": return day("date").map { .planDay($0) } ?? .unknown
        case "cancel": return usable ? .cancel(sel) : .unknown
        case "complete": return usable ? .complete(sel) : .unknown
        case "move": return usable && (day("date") != nil || clock("time") != nil) ? .move(sel, day("date"), clock("time")) : .unknown
        case "add_reminder": return usable && !ints("reminders").isEmpty ? .addReminder(sel, ints("reminders")) : .unknown
        case "search": return str("target").map { .search($0, day("from"), day("to")) } ?? .unknown
        case "stats": return .stats
        case "say": return str("text").map { .say(String($0.prefix(1500))) } ?? .unknown
        default: return .unknown
        }
    }
}
