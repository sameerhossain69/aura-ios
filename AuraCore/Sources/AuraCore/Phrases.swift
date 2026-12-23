import Foundation

/// Wording shared by the screens, notifications and spoken replies.
public enum Phrases {
    public static func time(_ t: Clock) -> String {
        let h = t.hour % 12 == 0 ? 12 : t.hour % 12, half = t.hour < 12 ? "AM" : "PM"
        return t.minute == 0 ? "\(h) \(half)" : "\(h):" + String(format: "%02d", t.minute) + " \(half)"
    }

    public static func date(_ d: Day, _ today: Day? = nil) -> String {
        let plain = "\(d.weekday.short), \(d.day) \(monthNames[d.month - 1].prefix(3))"
        guard let today else { return plain }
        switch d.n - today.n {
        case 0: return "today"
        case 1: return "tomorrow"
        case -1: return "yesterday"
        default: return d.year != today.year ? "\(plain) \(d.year)" : plain
        }
    }

    static func isRelative(_ s: String) -> Bool { ["today", "tomorrow", "yesterday"].contains(s) }
    static func onDate(_ d: Day, _ today: Day) -> String { let s = date(d, today); return isRelative(s) ? s : "on \(s)" }

    public static func when(_ o: Occurrence, _ today: Day) -> String {
        if let s = o.start { return "\(date(s.day, today)) at \(time(s.clock))" }
        if let d = o.deadline { return "due \(date(d.day, today)) at \(time(d.clock))" }
        return o.date.map { date($0, today) } ?? "no date"
    }

    public static func lead(_ m: Int) -> String {
        if m == 0 { return "At the time" }
        if m % 10080 == 0 { return plural(m / 10080, "week") + " before" }
        if m % 1440 == 0 { return plural(m / 1440, "day") + " before" }
        if m % 60 == 0 { return plural(m / 60, "hour") + " before" }
        return plural(m, "minute") + " before"
    }

    public static func plural(_ n: Int, _ unit: String) -> String { n == 1 ? "1 \(unit)" : "\(n) \(unit)s" }

    public static func countdown(_ from: Moment, _ to: Moment) -> String {
        let t = to.secs - from.secs
        if t <= 0 { return "now" }
        let d = t / 86400, h = t / 3600 % 24, m = t / 60 % 60, s = t % 60
        if d > 0 { return "\(d)d \(h)h" }
        if h > 0 { return "\(h)h \(m)m" }
        if m >= 10 { return "\(m)m" }
        return m > 0 ? "\(m)m \(s)s" : "\(s)s"
    }

    public static func greeting(_ t: Clock) -> String {
        switch t.hour { case 5...11: return "Good morning"; case 12...16: return "Good afternoon"; default: return "Good evening" }
    }

    public static func list(_ items: [String]) -> String {
        guard items.count > 1 else { return items.first ?? "" }
        return items.dropLast().joined(separator: ", ") + " and " + items.last!
    }
}

public extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
