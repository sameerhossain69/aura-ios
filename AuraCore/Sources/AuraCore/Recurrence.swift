import Foundation

public enum Frequency: String, CaseIterable, Sendable { case daily = "DAILY", weekly = "WEEKLY", monthly = "MONTHLY", yearly = "YEARLY" }

public struct Recurrence: Hashable, Sendable {
    public var frequency: Frequency
    public var interval: Int
    public var days: Set<Weekday>
    public var until: Day?
    public var count: Int?
    public init(_ frequency: Frequency, interval: Int = 1, days: Set<Weekday> = [], until: Day? = nil, count: Int? = nil) {
        self.frequency = frequency; self.interval = max(1, interval); self.days = days; self.until = until; self.count = count
    }

    public static let weekdays: Set<Weekday> = [.monday, .tuesday, .wednesday, .thursday, .friday]

    /// Every day from `start`, in order. Lazy and possibly endless.
    public func days(from start: Day) -> AnyIterator<Day> {
        var step = 0, queue: [Day] = [], given = 0
        let wanted = (days.isEmpty ? [start.weekday] : days).sorted(), monday = start.monday
        return AnyIterator {
            if let count, given >= count { return nil }
            while true {
                let next: Day?
                switch frequency {
                case .daily: next = start.adding(days: step * interval); step += 1
                case .weekly:
                    if queue.isEmpty {
                        let m = monday.adding(days: step * interval * 7); step += 1
                        queue = wanted.map { m.adding(days: $0.rawValue - 1) }.filter { $0 >= start }
                        if queue.isEmpty { continue }
                    }
                    next = queue.removeFirst()
                // Months without that day are skipped, the same as Google Calendar does.
                case .monthly, .yearly:
                    let k = start.year * 12 + start.month - 1 + step * interval * (frequency == .yearly ? 12 : 1); step += 1
                    if step > 6000 { return nil }
                    next = Day(k / 12, k % 12 + 1, start.day)
                }
                guard let d = next else { continue }
                if let until, d > until { return nil }
                given += 1
                return d
            }
        }
    }

    public func first(start: Day, onOrAfter from: Day) -> Day? {
        func scan(_ r: Recurrence, _ s: Day) -> Day? { for d in r.days(from: s) where d >= from && d >= start { return d }; return nil }
        if from <= start || count != nil { return scan(self, start) }
        if let until, from > until { return nil }
        // Skip ahead so an old series stays fast.
        switch frequency {
        case .daily: return scan(self, start.adding(days: (from.n - start.n) / interval * interval))
        case .weekly:
            var r = self
            if r.days.isEmpty { r.days = [start.weekday] }
            return scan(r, start.monday.adding(days: (from.n - start.monday.n) / 7 / interval * interval * 7))
        default: return scan(self, start)
        }
    }

    public var rrule: String {
        var s = "RRULE:FREQ=\(frequency.rawValue)"
        if interval > 1 { s += ";INTERVAL=\(interval)" }
        if frequency == .weekly, !days.isEmpty { s += ";BYDAY=" + days.sorted().map { String($0.name.prefix(2)) }.joined(separator: ",") }
        if let count { s += ";COUNT=\(count)" } else if let until { s += ";UNTIL=" + "\(until)".replacingOccurrences(of: "-", with: "") }
        return s
    }

    public var text: String {
        let names = days.sorted().map(\.full).joined(separator: ", ")
        let unit = ["DAILY": "day", "WEEKLY": "week", "MONTHLY": "month", "YEARLY": "year"][frequency.rawValue]!
        var s: String
        if frequency == .weekly, interval == 1, days == Recurrence.weekdays { s = "Every weekday" }
        else if frequency == .weekly, interval == 1, !days.isEmpty { s = "Every \(names)" }
        else if interval == 1 { s = "Every \(unit)" }
        else { s = "Every \(interval) \(unit)s" + (days.isEmpty ? "" : " on \(names)") }
        if let until { s += " until \(Phrases.date(until))" }
        if let count { s += ", \(count) times" }
        return s
    }

    /// Nil when the rule uses something AURA can't repeat faithfully.
    public init?(rrule: String, start: Day) {
        var parts: [String: String] = [:]
        for p in rrule.replacingOccurrences(of: "RRULE:", with: "").split(separator: ";") {
            let kv = p.split(separator: "=", maxSplits: 1).map { $0.uppercased() }
            if kv.count == 2 { parts[kv[0]] = kv[1] }
        }
        guard Set(parts.keys).isSubset(of: ["FREQ", "INTERVAL", "BYDAY", "COUNT", "UNTIL", "WKST", "BYMONTHDAY", "BYMONTH"]),
              let f = Frequency(rawValue: parts["FREQ"] ?? "") else { return nil }
        let interval = parts["INTERVAL"].flatMap { Int($0) } ?? 1
        guard interval >= 1 else { return nil }
        if let d = parts["BYMONTHDAY"], f != .monthly || d != "\(start.day)" { return nil }
        if let m = parts["BYMONTH"], f != .yearly || m != "\(start.month)" { return nil }
        if f == .weekly, interval > 1, let w = parts["WKST"], w != "MO" { return nil }
        var days: Set<Weekday> = []
        if let list = parts["BYDAY"] {
            guard f == .weekly else { return nil }
            for code in list.split(separator: ",") {
                guard let d = Weekday.allCases.first(where: { $0.name.prefix(2) == code }) else { return nil }
                days.insert(d)
            }
        }
        var until: Day?
        if let u = parts["UNTIL"] {
            let s = String(u.prefix(8))
            guard s.count == 8, let d = Day("\(s.prefix(4))-\(s.dropFirst(4).prefix(2))-\(s.suffix(2))") else { return nil }
            until = d
        }
        var count: Int?
        if let c = parts["COUNT"] { guard let n = Int(c) else { return nil }; count = n }
        self.init(f, interval: interval, days: days, until: until, count: count)
    }
}
