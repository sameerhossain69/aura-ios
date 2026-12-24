import Foundation

/// Plain dates and times with no time zone, the same idea as Java's LocalDate and LocalTime on Android.
public enum Weekday: Int, CaseIterable, Comparable, Sendable {
    case monday = 1, tuesday, wednesday, thursday, friday, saturday, sunday
    public var name: String { ["MONDAY", "TUESDAY", "WEDNESDAY", "THURSDAY", "FRIDAY", "SATURDAY", "SUNDAY"][rawValue - 1] }
    public var full: String { name.prefix(1) + name.dropFirst().lowercased() }
    public var short: String { String(full.prefix(3)) }
    public static func < (a: Weekday, b: Weekday) -> Bool { a.rawValue < b.rawValue }
}

public let monthNames = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]

public struct Day: Hashable, Comparable, CustomStringConvertible, Sendable {
    /// Days since 1 January 1970.
    public let n: Int
    public init(n: Int) { self.n = n }

    /// Nil when there is no such day, like 30 February.
    public init?(_ y: Int, _ m: Int, _ d: Int) {
        guard (1...12).contains(m), d >= 1, d <= Day.length(y, m), (1...9999).contains(y) else { return nil }
        let yy = m <= 2 ? y - 1 : y
        let era = yy / 400, yoe = yy - era * 400, doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1
        n = era * 146097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719468
    }

    public init?(_ s: String) {
        let p = s.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, let d = Day(p[0], p[1], p[2]) else { return nil }
        self = d
    }

    private var ymd: (Int, Int, Int) {
        let z = n + 719468, era = (z >= 0 ? z : z - 146096) / 146097, doe = z - era * 146097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365, doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153, m = mp < 10 ? mp + 3 : mp - 9
        return (yoe + era * 400 + (m <= 2 ? 1 : 0), m, doy - (153 * mp + 2) / 5 + 1)
    }
    public var year: Int { ymd.0 }
    public var month: Int { ymd.1 }
    public var day: Int { ymd.2 }
    public var weekday: Weekday { Weekday(rawValue: ((n + 3) % 7 + 7) % 7 + 1)! }

    public static func length(_ y: Int, _ m: Int) -> Int {
        m == 2 ? (y % 4 == 0 && (y % 100 != 0 || y % 400 == 0) ? 29 : 28) : [4, 6, 9, 11].contains(m) ? 30 : 31
    }
    public var monthLength: Int { Day.length(year, month) }
    public var monthStart: Day { adding(days: 1 - day) }
    public var monthEnd: Day { adding(days: monthLength - day) }
    public func adding(days: Int) -> Day { Day(n: n + days) }
    /// The last day of the month is used when the target month is shorter.
    public func adding(months: Int) -> Day {
        let k = year * 12 + month - 1 + months, y = k / 12, m = k % 12 + 1
        return Day(y, m, min(day, Day.length(y, m)))!
    }
    public func at(_ t: Clock) -> Moment { Moment(secs: n * 86400 + t.secs) }
    public func at(_ h: Int, _ m: Int) -> Moment { at(Clock(h, m)) }
    public var start: Moment { at(0, 0) }
    /// Monday of this week.
    public var monday: Day { adding(days: 1 - weekday.rawValue) }

    public static func < (a: Day, b: Day) -> Bool { a.n < b.n }
    public var description: String { let (y, m, d) = ymd; return String(format: "%04d-%02d-%02d", y, m, d) }
}

public struct Clock: Hashable, Comparable, CustomStringConvertible, Sendable {
    public let secs: Int
    public init(secs: Int) { self.secs = ((secs % 86400) + 86400) % 86400 }
    public init(_ h: Int, _ m: Int) { self.init(secs: h * 3600 + m * 60) }
    public init?(_ s: String) {
        let p = s.split(separator: ":").compactMap { Double($0) }.map { Int($0) }
        guard p.count >= 2, (0...23).contains(p[0]), (0...59).contains(p[1]) else { return nil }
        self.init(secs: p[0] * 3600 + p[1] * 60 + (p.count > 2 ? p[2] : 0))
    }
    public var hour: Int { secs / 3600 }
    public var minute: Int { secs / 60 % 60 }
    public var minuteOfDay: Int { secs / 60 }
    public func adding(minutes: Int) -> Clock { Clock(secs: secs + minutes * 60) }
    public static func < (a: Clock, b: Clock) -> Bool { a.secs < b.secs }
    public var description: String { secs % 60 == 0 ? String(format: "%02d:%02d", hour, minute) : String(format: "%02d:%02d:%02d", hour, minute, secs % 60) }
}

public struct Moment: Hashable, Comparable, CustomStringConvertible, Sendable {
    /// Seconds since 1970 on the wall clock, ignoring time zones.
    public let secs: Int
    public init(secs: Int) { self.secs = secs }
    public init?(_ s: String) {
        let p = s.split(separator: "T", maxSplits: 1).map(String.init)
        guard p.count == 2, let d = Day(p[0]), let t = Clock(p[1]) else { return nil }
        self = d.at(t)
    }
    public init(_ date: Date, zone: TimeZone = .current) { secs = Int(date.timeIntervalSince1970.rounded(.down)) + zone.secondsFromGMT(for: date) }
    /// The real instant in a time zone.
    public func date(in zone: TimeZone = .current) -> Date {
        let guess = Date(timeIntervalSince1970: Double(secs - zone.secondsFromGMT()))
        return Date(timeIntervalSince1970: Double(secs - zone.secondsFromGMT(for: guess)))
    }
    public static func now() -> Moment { Moment(Date()) }
    public var day: Day { Day(n: Int((Double(secs) / 86400).rounded(.down))) }
    public var clock: Clock { Clock(secs: secs) }
    public func adding(minutes: Int) -> Moment { Moment(secs: secs + minutes * 60) }
    public func adding(days: Int) -> Moment { Moment(secs: secs + days * 86400) }
    public var toMinute: Moment { Moment(secs: secs - clock.secs % 60) }
    public static func < (a: Moment, b: Moment) -> Bool { a.secs < b.secs }
    public var description: String { "\(day)T\(clock)" }
}
