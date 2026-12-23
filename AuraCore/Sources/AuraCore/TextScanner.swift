import Foundation

private let dayFull = "monday|tuesday|wednesday|thursday|friday|saturday|sunday"
private let dayAny = "(?:\(dayFull)|mon|tues?|wed|thurs?|thu|fri|sat|sun)"
private let monthAny = "january|february|march|april|may|june|july|august|september|october|november|december|jan|feb|mar|apr|jun|jul|aug|sept?|oct|nov|dec"
private let dateStart = #"day after tomorrow|tomorrow|tmrw|today|tonight|\#(dayAny)\b|week\b|month\b|(?:\#(monthAny))\s+\d|\d{1,2}(?:st|nd|rd|th)|\d{1,2}\s+(?:\#(monthAny))\b|\d{1,2}[/-]\d|\d{4}-"#
let CUT = "\u{1}"

/// Pulls dates, times and other details out of a sentence. Matched parts are cut, and what is left is the title.
final class TextScanner {
    private(set) var text: String
    private let now: Moment
    private var today: Day { now.day }
    var doubts: [Doubt] = []
    private(set) var date: Day?, time: Clock?, durationMinutes: Int?, deadlineDate: Day?, deadlineTime: Clock?
    private(set) var recurrence: Recurrence?, priority: Priority?, category: String?, notes = "", vaguePart: String?
    var reminders: [Int] = []

    init(_ input: String, _ now: Moment) { text = TextScanner.normalise(input); self.now = now }

    private func cut(_ r: NSRange) { text = (text as NSString).replacingCharacters(in: r, with: CUT) }
    private func take(_ p: String) -> [String]? { guard let m = rx(p).find(text) else { return nil }; cut(m.range); return m.groups }

    @discardableResult func scanAll() -> TextScanner {
        scanNotes(); scanReminders(); scanRecurrence(); scanPriority(); scanCategory()
        scanRelative(); scanDuration(); scanDeadline(); scanDate(); scanTime()
        finish()
        return self
    }
    @discardableResult func scanWhen() -> TextScanner { scanDate(); scanTime(); return self }

    func scanNotes() { if let g = take(#"[,;.]?\s*\b(?:notes?|note that|additional notes?)\s*:\s*(.+)$"#) { notes = g[1].trimmed } }

    func scanReminders() {
        let amount = #"(\d+(?:\.\d+)?)\s*(minutes?|mins?|hours?|hrs?|days?|weeks?)"#
        let one = #"(?:\b(?:and\s+)?(?:also\s+)?(?:please\s+)?(?:remind me|alert me|notify me|with (?:a )?reminders?|reminders?)\s+(?:at\s+)?)?\b(?:and\s+)?\#(amount)\s+(?:before(?:hand)?|earlier|prior|in advance)\b(?!\s+(?:today|tomorrow|\d|noon|midnight))"#
        while true {
            // "1 hour and 10 minutes before" style lists share one "before".
            if let m = rx(#"\b\#(amount)\s*(?:,|and)\s*(?=\#(amount)\s+(?:before|earlier))"#).find(text) { reminders.append(TextScanner.minutes(m.groups[1], m.groups[2])); cut(m.range); continue }
            guard let g = take(one) else { break }
            reminders.append(TextScanner.minutes(g[1], g[2]))
        }
    }

    func scanRecurrence() {
        let dayList = #"(?:\#(dayAny)(?:s)?\b(?:\s*(?:,|and|&)\s*(?:every\s+)?)?)+"#
        if let g = take(#"\b(?:every|each)\s+(?:other|second|(\d+))\s+(day|week|month|year)s?(?:\s+on\s+(\#(dayList)))?"#) {
            recurrence = Recurrence(freq(g[2]), interval: Int(g[1]).map { max(1, $0) } ?? 2, days: days(g[3])); return
        }
        if take(#"\b(?:every|each)\s+(?:weekday|working day|work day)s?\b|\bon weekdays\b"#) != nil { recurrence = Recurrence(.weekly, days: Recurrence.weekdays); return }
        if let g = take(#"\b(?:every|each)\s+(\#(dayList))"#) { recurrence = Recurrence(.weekly, days: days(g[1])); return }
        if let g = take(#"\bon\s+((?:\#(dayFull))s(?:\s*(?:,|and|&)\s*(?:\#(dayFull))s)*)\b"#) { recurrence = Recurrence(.weekly, days: days(g[1])); return }
        if let g = take(#"\b(?:every|each)\s+(morning|afternoon|evening|night)\b"#) { recurrence = Recurrence(.daily); text += " in the \(g[1])"; return }
        if let g = take(#"\b(?:every|each)\s+(day|week|month|year)\b|\b(daily|weekly|monthly|yearly|annually)\b(?!\s+(?:report|review|meeting|plan|summary|budget|test|quiz|goals?))"#) {
            recurrence = Recurrence(freq(g[1].isEmpty ? g[2] : g[1]))
        }
    }

    func scanPriority() {
        if let g = take(#"[,]?\s*\b(?:(?:with|as|it'?s|this is|mark(?:ed)? (?:it )?as)\s+)?(?:an?\s+)?(low|medium|normal|high|urgent|top|highest)\s+priority\b|\bpriority\s*(?:is|:)?\s*(low|medium|normal|high|urgent)\b"#) {
            switch (g[1].isEmpty ? g[2] : g[1]).lowercased() { case "low": priority = .low; case "medium", "normal": priority = .medium; case "high": priority = .high; default: priority = .urgent }
            return
        }
        if let g = take(#"[,]?\s*\b(?:(?:it'?s|this is|mark(?:ed)? (?:it )?as)\s+)?(?:very\s+)?(urgent(?:ly)?|asap|important)\b(?!\s+\w+\s+(?:meeting|call))"#) { priority = g[1].same("important") ? .high : .urgent }
    }

    func scanCategory() {
        if let g = take(#"[,]?\s*\b(?:in|under|category)\s*(?:the\s+)?(?:category\s*:?\s*)?(\#(defaultCategories.joined(separator: "|")))(?:\s+category)\b|\bcategory\s*:?\s*(\w+)|#(\w+)"#) {
            category = g.dropFirst().first { !$0.isEmpty }!.lowercased().capitalizedFirst
        }
    }

    private func scanRelative() {
        if let g = take(#"\b(?:in|after)\s+(\d+(?:\.\d+)?)\s*(minutes?|mins?|hours?|hrs?)(?:\s+(?:and\s+)?(\d+)\s*(?:minutes?|mins?))?\b(?:\s+from now)?"#) {
            let at = now.adding(minutes: TextScanner.minutes(g[1], g[2]) + (Int(g[3]) ?? 0)).toMinute
            date = at.day; time = at.clock; return
        }
        if let g = take(#"\b(?:in|after)\s+(\d+)\s*(days?|weeks?|months?)\b"#), let n = Int(g[1]), n < 5000 {
            switch g[2].lowercased().prefix(1) { case "d": date = today.adding(days: n); case "w": date = today.adding(days: n * 7); default: date = today.adding(months: n) }
        }
    }

    private func scanDuration() {
        if let g = take(#"\bfor\s+(\d+(?:\.\d+)?)\s*(minutes?|mins?|hours?|hrs?)\b(?:\s+(?:and\s+)?(\d+)\s*(?:minutes?|mins?))?"#) { durationMinutes = TextScanner.minutes(g[1], g[2]) + (Int(g[3]) ?? 0) }
    }

    private func scanDeadline() {
        guard let m = rx(#"\b(?:(?:with\s+)?(?:a\s+)?deadline\s*(?:is|of|:|on|at|by)?|(?:is\s+)?due(?:\s+(?:on|by|at))?|by|before|no later than)\s+(?=(?:the\s+|next\s+|this\s+|coming\s+)?(?:\#(dateStart)|\d{1,2}(?::\d{2})?\s*(?:am|pm)\b|noon|midnight))"#).find(text) else { return }
        let ns = text as NSString
        let sub = TextScanner(ns.substring(from: m.range.location + m.range.length), now)
        sub.scanDate(); sub.scanTime(onlyLeading: true)
        if sub.date == nil && sub.time == nil { return }
        deadlineDate = sub.date; deadlineTime = sub.time; doubts += sub.doubts
        text = ns.substring(to: m.range.location) + CUT + sub.text
    }

    func scanDate() {
        if date != nil { return }
        // "tomorrow morning", "Friday evening"
        text = rx(#"\b(tomorrow|tmrw|today|\#(dayFull))\s+(morning|afternoon|evening|night)\b"#).replace(text, "$1 in the $2")
        if take(#"\bday after tomorrow\b"#) != nil { date = today.adding(days: 2); return }
        if take(#"\b(tomorrow|tmrw|tmr)\b"#) != nil { date = today.adding(days: 1); return }
        if take(#"\byesterday\b"#) != nil { date = today.adding(days: -1); return }
        if take(#"\btonight\b"#) != nil { date = today; text += " in the night"; return }
        if let g = take(#"\b(?:today\b|this\s(?=(?:morning|afternoon|evening)\b))"#) {
            date = today
            if !g[0].trimmed.same("today"), let r = text.range(of: CUT) { text.replaceSubrange(r, with: " in the ") }
            return
        }
        if let g = take(#"\b(\d{4})-(\d{1,2})-(\d{1,2})\b"#) { date = Day(Int(g[1])!, Int(g[2])!, Int(g[3])!); return }
        // Day first, as written in Bangladesh.
        if let g = take(#"\b(\d{1,2})[/-](\d{1,2})(?:[/-](\d{4}|\d{2}))?\b(?!\s*(?:am|pm))"#) { date = dayMonth(Int(g[1])!, Int(g[2])!, g[3]); return }
        if let g = take(#"\b(?:the\s+)?(\d{1,2})(?:st|nd|rd|th)?\s+(?:of\s+)?(\#(monthAny))\b\.?(?:,?\s*(\d{4}))?"#) { date = dayMonth(Int(g[1])!, month(g[2]), g[3]); return }
        if let g = take(#"\b(\#(monthAny))\b\.?\s+(?:the\s+)?(\d{1,2})(?:st|nd|rd|th)?\b(?!:)(?:,?\s*(\d{4}))?"#) { date = dayMonth(Int(g[2])!, month(g[1]), g[3]); return }
        if let g = take(#"\bthe\s+(\d{1,2})(?:st|nd|rd|th)\b"#) {
            let d = Int(g[1])!
            for k in 0...12 {
                let m = today.monthStart.adding(months: k)
                if let x = Day(m.year, m.month, d), x >= today { date = x; break }
            }
            return
        }
        if let g = take(#"\b(?:on\s+)?(?:(next|this|coming|upcoming)\s+)?(\#(dayAny))\b(?:\s+next week)?"#) {
            let dow = TextScanner.weekday(g[2])!, ahead = (dow.rawValue - today.weekday.rawValue + 7) % 7, soon = today.adding(days: ahead)
            if g[0].lowercased().hasSuffix("next week") { date = ahead == 0 ? soon.adding(days: 7) : today.monday.adding(days: 7 + dow.rawValue - 1) }
            else if g[1].same("next"), ahead == 0 { date = soon.adding(days: 7) }
            // "next Friday" said on a Wednesday means different days to different people.
            else if g[1].same("next"), (1...3).contains(ahead) { doubts.append(.whichDay([soon, soon.adding(days: 7)])) }
            // A bare "Friday" said on a Friday.
            else if ahead == 0, g[1].isEmpty { doubts.append(.whichDay([soon, soon.adding(days: 7)])) }
            else { date = soon }
            return
        }
        if take(#"\bnext week\b"#) != nil { date = today.adding(days: 7); return }
        if take(#"\bnext month\b"#) != nil { date = today.adding(months: 1) }
    }

    func scanTime(onlyLeading: Bool = false) {
        if time != nil { return }
        let part = take(#"\b(?:in the|at|this|during the)\s+(morning|afternoon|evening|night)\b|(?<=\s|\#(CUT))(morning|afternoon|evening)(?=\s*$)"#).map { g in (g[1].isEmpty ? g[2] : g[1]).lowercased() }
        if part == nil || rx(#"\d|noon|midnight"#).hit(text) {
            // "from 3 to 5 pm", "3-5pm"
            if let g = take(#"\b(?:from\s+|between\s+)?(\d{1,2})(?:[:.](\d{2}))?\s*(am|pm)?\s*(?:-|–|to|until|till|and)\s*(\d{1,2})(?:[:.](\d{2}))?\s*(am|pm)\b"#),
               let end = clock(g[4], g[5], g[6]), var start = clock(g[1], g[2], g[3].isEmpty ? g[6] : g[3]) {
                if g[3].isEmpty, start >= end { start = clock(g[1], g[2], g[6].same("pm") ? "am" : "pm") ?? start }
                time = start
                let m = ((end.secs - start.secs) / 60 + 1440) % 1440
                durationMinutes = m > 0 ? m : nil
                return
            }
            let lead = onlyLeading ? #"^[\s\#(CUT)]*(?:at\s+|by\s+)?"# : #"\b(?:at\s+|by\s+|around\s+)?"#
            if let g = take(#"\#(lead)(\d{1,2})(?:[:.](\d{2}))?\s*(am|pm)\b"#), let c = clock(g[1], g[2], g[3]) { time = c; return }
            if let g = take(#"\b(?:at\s+|by\s+)?(?:12\s+)?(noon|midday|midnight)\b"#) { time = g[1].same("midnight") ? Clock(23, 59) : Clock(12, 0); return }
            if let g = take(#"\b(?:at\s+|by\s+)?(half past|quarter past|quarter to)\s+(\d{1,2})\s*(am|pm)?\b"#), let base = clock(g[2], "", g[3].isEmpty ? "am" : g[3]) {
                let t = base.adding(minutes: ["half past": 30, "quarter past": 15][g[1].lowercased()] ?? -15)
                if g[3].isEmpty { settle(t, part) } else { time = t }
                return
            }
            if let g = take(#"\b(?:at|by|around)\s+(\d{1,2})(?:[:.](\d{2}))?(?:\s*o'?clock)?(?!\s*[%/\d])\b|\b(\d{1,2})\s*o'?clock\b|\b(\d{1,2}):(\d{2})\b"#) {
                let h = Int(g[1] + g[3] + g[4])!, m = Int(g[2] + g[5]) ?? 0
                if h <= 23, m <= 59 { if h > 12 || h == 0 { time = Clock(h, m) } else { settle(Clock(h % 12, m), part) }; return }
            }
        }
        // "in the morning" alone gives no exact time, so it stays unknown and the assistant asks.
        vaguePart = part
    }

    private func settle(_ am: Clock, _ part: String?) {
        let pm = am.adding(minutes: 720)
        switch part {
        case "morning": time = am
        case "afternoon", "evening": time = pm
        case "night": time = (1...4).contains(am.hour) ? am : am.hour == 0 ? Clock(23, 59) : pm
        default: doubts.append(.amPm(am))
        }
    }

    private func finish() {
        if deadlineDate != nil, deadlineTime == nil, time != nil, date == nil { deadlineTime = time; time = nil }
        guard let r = recurrence else { return }
        if let d = date { if r.days.isEmpty, r.frequency == .weekly { recurrence!.days = [d.weekday] } }
        else {
            let from = (time.map { now.clock >= $0 } ?? false) ? today.adding(days: 1) : today
            date = r.days.isEmpty ? from : (0...6).map { from.adding(days: $0) }.first { r.days.contains($0.weekday) }
        }
    }

    /// What is left once the details are cut away.
    func leftover() -> String {
        var t = text
        for _ in 0..<3 { t = rx(#"\b(?:on|at|by|from|for|in|before|due|this|the|and|to|with|until|of|is)\s*(?=\#(CUT))"#).replace(t, CUT) }
        return rx(#"\s+"#).replace(t.replacingOccurrences(of: CUT, with: " "), " ").trim(" ,.;:-!?")
    }

    private func dayMonth(_ d: Int, _ m: Int, _ year: String) -> Day? {
        if let y = Int(year) { return Day(y < 100 ? 2000 + y : y, m, d) }
        guard let here = Day(today.year, m, d) else { return Day(today.year + 1, m, d) }
        return here < today ? Day(today.year + 1, m, d) : here
    }

    static func normalise(_ s: String) -> String {
        var t = s.trimmed.replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "\u{A0}", with: " ").replacingOccurrences(of: CUT, with: " ")
        t = rx(#"\b([ap])\.\s?m\.?(?=\W|$)"#).replace(t, "$1m")
        t = rx(#"\bhalf an hour\b|\bhalf hour\b"#).replace(t, "30 minutes")
        t = rx(#"\ban hour and a half\b"#).replace(t, "90 minutes")
        t = rx(#"\ban hour\b"#).replace(t, "1 hour")
        // Spoken numbers matter only next to a unit or a clock word, so titles keep theirs.
        for (w, n) in [("fifteen", 15), ("twenty", 20), ("thirty", 30), ("forty five", 45), ("forty-five", 45), ("forty", 40), ("fifty", 50)] { t = rx(#"\b\#(w)(?=\s*(?:minutes?|mins?|hours?|days?)\b)"#).replace(t, "\(n)") }
        for (i, w) in ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"].enumerated() {
            t = rx(#"\b\#(w)(?=\s*(?:minutes?|mins?|hours?|days?|weeks?|months?|am|pm|o'?clock)\b)"#).replace(t, "\(i + 1)")
            t = rx(#"(?<=\bat\s|\bpast\s|\bquarter to\s)\#(w)\b"#).replace(t, "\(i + 1)")
        }
        t = rx(#"(?<=\b(?:in|after|every|for)\s)an?(?=\s+(?:minute|day|week|month)\b)"#).replace(t, "1")
        t = rx(#"\ba(?=\s+(?:minute|day|week)\s+(?:before|earlier))"#).replace(t, "1")
        return rx(#"\s+"#).replace(t, " ")
    }

    static func minutes(_ n: String, _ unit: String) -> Int {
        let per = (["m": 1, "h": 60, "d": 1440] as [String: Double])[String(unit.lowercased().prefix(1))] ?? 10080
        return Int(min(Double(n)! * per, 5_000_000))
    }
    static func weekday(_ s: String) -> Weekday? { s.count >= 3 ? Weekday.allCases.first { $0.name.hasPrefix(s.prefix(3).uppercased()) } : nil }

    private func freq(_ s: String) -> Frequency { switch s.lowercased() { case "day", "daily": return .daily; case "week", "weekly": return .weekly; case "month", "monthly": return .monthly; default: return .yearly } }
    private func days(_ s: String) -> Set<Weekday> { Set(rx(#"\b\#(dayAny)"#).all(s).compactMap { TextScanner.weekday($0.value) }) }
    private func month(_ s: String) -> Int { monthNames.firstIndex { $0.lowercased().hasPrefix(s.prefix(3).lowercased()) }! + 1 }
    private func clock(_ h: String, _ m: String, _ half: String) -> Clock? {
        guard let hour = Int(h), let min = Int(m.isEmpty ? "0" : m), min <= 59, hour <= 23 else { return nil }
        return hour > 12 || hour == 0 ? Clock(hour, min) : Clock(hour % 12 + (half.same("pm") ? 12 : 0), min)
    }
}
