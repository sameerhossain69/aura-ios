import Foundation

private let eventWords = "meeting|appointment|interview|class|lecture|exam|quiz|viva|presentation|conference|seminar|workshop|party|wedding|flight|event|session|webinar|dinner|lunch|call"
private let generic = "task|tasks|item|appointment|event|meeting|reminder|one"
private let weekdayWords = "monday|tuesday|wednesday|thursday|friday|saturday|sunday"

/// Turns an English sentence into an intent with no network. Unsure means `.unknown`, never a guess.
public enum CommandParser {
    public static func parse(_ raw: String, _ now: Moment) -> Parsed {
        var text = TextScanner.normalise(raw)
        text = rx(#"^(?:(?:hey|hi|hello|ok|okay)\s+)?aura\b[,!.\s]*"#).replace(text, "")
        text = rx(#"^(?:please|can you|could you|would you|will you|hey)\s+(?:please\s+)?"#).replace(text, "")
        text = rx(#"[,\s]*\bplease\b[.?!]*$"#).replace(text, "").trimmed
        if text.isEmpty { return Parsed(intent: .unknown) }
        if rx(#"^(?:help|what can you do|how do you work)\b.*"#).matches(text) { return Parsed(intent: .help) }
        return unfinished(text, now) ?? questions(text, now) ?? changes(text, now) ?? create(text, now) ?? Parsed(intent: .unknown)
    }

    private static func unfinished(_ text: String, _ now: Moment) -> Parsed? {
        let today = now.day
        if rx(#"\b(?:suggest|recommend|help me)\b.*\breschedul|\bwhen should i (?:do|reschedule)\b.*\b(?:unfinished|overdue|missed)"#).hit(text) { return Parsed(intent: .suggestReschedule) }
        guard let g = rx(#"^(?:move|shift|push|reschedule|carry over|postpone)\s+(?:all\s+)?(?:of\s+)?(?:my\s+|the\s+)?(today'?s\s+|yesterday'?s\s+)?(?:unfinished|incomplete|pending|remaining|overdue|undone|missed)\s+(?:tasks?|items?|to-?dos?|work)\b(.*)$"#).find(text)?.groups else { return nil }
        let from: Day? = g[1].lowercased().hasPrefix("today") ? today : g[1].lowercased().hasPrefix("yesterday") ? today.adding(days: -1) : nil
        if rx(#"\bnext day\b"#).hit(g[2]) { return Parsed(intent: .moveUnfinished(from: from, to: max(today, (from ?? today).adding(days: 1)))) }
        let s = TextScanner(g[2], now); s.scanDate()
        if s.date == nil && s.doubts.isEmpty { return Parsed(intent: .suggestReschedule) }
        return Parsed(intent: .moveUnfinished(from: from, to: s.date ?? today.adding(days: 1)), doubts: s.doubts)
    }

    private static func questions(_ text: String, _ now: Moment) -> Parsed? {
        let today = now.day
        guard rx(#"^(?:what|what's|whats|which|when|when's|show|list|tell me|give me|do i|did i|have i|am i|is there|are there|any|read|how|find|search|look for|where|plan|my|summar)"#).hit(text) else { return nil }
        if rx(#"\b(?:what'?s|what is|show|tell me|which is|when is)\b.*\bnext\s+(?:task|thing|item|appointment|meeting|event|up)\b|\bwhat'?s next\b|\bwhat (?:should|do) i do (?:next|now)\b|^my next (?:task|appointment|event)$"#).hit(text) { return Parsed(intent: .nextTask) }
        if rx(#"\b(?:overdue|late|missed)\b"#).hit(text) { return Parsed(intent: .showOverdue) }
        if let m = rx(#"\b(high|top|urgent|important)(?:[- ]priority)?\s+(?:tasks?|items?|things?|to-?dos?)\b|^find (?:(high|top|urgent) priority|(urgent))$"#).find(text) { return Parsed(intent: .showPriority(m.value.lowercased().contains("urgent") ? .urgent : .high)) }
        if rx(#"\bhow (?:productive|am i doing|did i do)\b|\b(?:statistics|stats|productivity)\b|\bhow many\b.*\b(?:complete|finish|done)"#).hit(text) { return Parsed(intent: .stats) }
        if rx(#"^plan\s+(?:my|the|out)\b|\b(?:help me plan|how should i plan)\b"#).hit(text), rx(#"\b(?:day|today|tomorrow|\#(weekdayWords))\b"#).hit(text) {
            let s = TextScanner(text, now); s.scanDate()
            return Parsed(intent: .planDay(s.date ?? today), doubts: s.doubts)
        }
        if text.lowercased().hasPrefix("plan") { return nil }
        if let g = rx(#"^(?:find|search(?: for)?|look for)\s+(?:my\s+|the\s+|all\s+)?(?:tasks?\s+(?:about|for|with|on|related to)\s+)?(.+)$"#).find(text)?.groups { return search(g[1], now) }
        if let g = rx(#"^(?:show|list|what)\s+(?:me\s+)?(?:all\s+)?(?:my\s+)?(?:tasks?|items?|appointments?)\s+(?:do i have\s+)?(?:about|related to|with|for)\s+(?!today|tomorrow|this|next|the day|\#(weekdayWords))(.+)$"#).find(text)?.groups { return search(g[1], now) }
        if let g = rx(#"^(?:when is|when's|when do i have|what time is|do i have)\s+(?:my\s+|the\s+|an?\s+|any\s+)?(.+)$"#).find(text)?.groups {
            let s = TextScanner(g[1], now); s.scanDate()
            if !rx(#"\b(?:tasks?|anything|something|things?|plans?|scheduled|planned|to do|on my (?:calendar|schedule))\b"#).replace(s.leftover(), " ").isBlank { return search(g[1], now) }
        }
        guard rx(#"\b(?:schedule|agenda|calendar|tasks?|to-?dos?|to do|appointments?|meetings?|events?|day|week|month|plans?|planned|briefing|summary|have|happening|coming up|upcoming|anything|due|on|for|busy|free)\b"#).hit(text) else { return nil }
        if let r = range(text, today) { return Parsed(intent: .showRange(r.0, r.1, r.2)) }
        let s = TextScanner(text, now); s.scanDate()
        if case .whichDay(let o)? = s.doubts.first { return Parsed(intent: .showDay(o[0])) }
        if let d = s.date { return Parsed(intent: .showDay(d)) }
        if rx(#"\b(?:upcoming|coming up)\b"#).hit(text) { return Parsed(intent: .showRange(today, today.adding(days: 6), "the next 7 days")) }
        if rx(#"\b(?:my|do i|i have)\b.*\b(?:schedule|agenda|calendar|tasks?|to-?dos?|to do|appointments?|meetings?|events?|day|briefing|plans?|planned)\b|^(?:briefing|agenda)$"#).hit(text) { return Parsed(intent: .showDay(today)) }
        return nil
    }

    private static func range(_ text: String, _ today: Day) -> (Day, Day, String)? {
        let monday = today.monday.adding(days: 7)
        if rx(#"\bnext week\b"#).hit(text), !rx(#"\b(?:\#(weekdayWords))\b"#).hit(text) { return (monday, monday.adding(days: 6), "next week") }
        if rx(#"\b(?:this|the|my|weekly)\s*(?:week|schedule summary|summary)\b|\bweekly\b"#).hit(text), rx("week").hit(text) { return (today, today.adding(days: 6), "the next 7 days") }
        if rx(#"\b(?:this|the|my) month\b|\bmonthly\b"#).hit(text) { return (today, today.monthEnd, "the rest of this month") }
        if rx(#"\bnext month\b"#).hit(text) { let m = today.adding(months: 1); return (m.monthStart, m.monthEnd, "next month") }
        return nil
    }

    private static func search(_ words: String, _ now: Moment) -> Parsed {
        let r = range(words, now.day)
        let s = TextScanner(rx(#"\b(?:this|next) (?:week|month)\b"#).replace(words, CUT), now); s.scanDate()
        let left = s.leftover()
        return Parsed(intent: .search(left.isBlank ? words : left, r?.0 ?? s.date, r?.1 ?? s.date))
    }

    private static func changes(_ text: String, _ now: Moment) -> Parsed? {
        if rx(#"^(?:cancel|delete|remove|clear)\s+(?:all|every|everything)\b"#).hit(text) { return Parsed(intent: .say("I only cancel one item at a time, so nothing important disappears by accident. Which one should go first?")) }
        if let m = rx(#"^(?:cancel|delete|remove|drop|clear)\s+(.+)$"#).find(text) {
            let s = TextScanner(m.groups[1], now).scanWhen()
            return Parsed(intent: .cancel(selector(s, m.value)), doubts: s.doubts)
        }
        if let m = rx(#"^(?:mark|set|tick(?: off)?|check(?: off)?)\s+(.+?)\s*(?:as\s+)?(?:done|complete|completed|finished|off)$"#).find(text)
            ?? rx(#"^(?:complete|finish|i(?:'ve| have)?\s+(?:just\s+)?(?:finished|completed|done|did))\s+(.+)$"#).find(text) {
            // "Finish the plan by Friday" is something still to do, not something done.
            if rx(#"^(?:complete|finish)\b"#).hit(text) {
                let a = TextScanner(text, now).scanAll()
                if a.date != nil || a.time != nil || a.deadlineDate != nil || a.deadlineTime != nil || !a.doubts.isEmpty { return nil }
            }
            let s = TextScanner(m.groups[1], now).scanWhen()
            return Parsed(intent: .complete(selector(s, m.value)), doubts: s.doubts)
        }
        if let m = rx(#"^(?:move|reschedule|shift|push|postpone|change)\s+(.+?)\s+(?:back\s+)?(?:to|until|till|for)\s+(.+)$"#).find(text) {
            let from = TextScanner(m.groups[1], now).scanWhen(), to = TextScanner(m.groups[2], now).scanWhen()
            if to.date == nil && to.time == nil && to.doubts.isEmpty { return nil }
            return Parsed(intent: .move(selector(from, m.groups[1]), to.date, to.time), doubts: to.doubts)
        }
        // "Remind me 30 minutes before the meeting"
        if let m = rx(#"^(?:also\s+)?(?:(?:remind|alert|notify)\s+me|(?:add|set)\s+(?:a\s+|another\s+)?reminders?(?:\s+for)?)\s+((?:(?:\d+(?:\.\d+)?\s*(?:minutes?|mins?|hours?|hrs?|days?|weeks?))(?:\s*(?:,|and)\s*)?)+)\s+before\s+(.+)$"#).find(text) {
            let mins = rx(#"(\d+(?:\.\d+)?)\s*(minutes?|mins?|hours?|hrs?|days?|weeks?)"#).all(m.groups[1]).map { TextScanner.minutes($0.groups[1], $0.groups[2]) }
            let s = TextScanner(m.groups[2], now).scanWhen()
            return Parsed(intent: .addReminder(selector(s, m.groups[2]), mins), doubts: s.doubts)
        }
        return nil
    }

    private static func selector(_ s: TextScanner, _ original: String) -> Selection {
        let events = rx(#"\b(?:appointment|meeting|event)s?\b"#).hit(original)
        var w = rx(#"^(?:my|the|a|an|that|this|it)\s+|^(?:it|that|this|my|the)$"#).replace(s.leftover(), "")
        w = rx(#"^(?:\#(generic))(?:\s+(?:called|named|about|with|to))?(?:\s+|$)"#).replace(w, "")
        w = rx(#"\s+(?:task|item|reminder|appointment)$"#).replace(w, "").trimmed
        // Bare "meeting" is a real word to look for; "appointment" only narrows the kind.
        let bare = w.isEmpty && rx(#"\bmeeting\b"#).hit(original)
        return Selection(words: bare ? "meeting" : w, date: s.date, time: s.time, eventsOnly: events && !bare)
    }

    static func create(_ text: String, _ now: Moment) -> Parsed? {
        let lead = rx(#"^(?:(?:wake me(?: up)?|remind me(?:\s+(?:to|about|that|of))?|set (?:a |an )?(?:reminder|alarm)(?:\s+(?:to|for|about))?)|(?:add|create|make|schedule|book|set up|put|new|note down|i (?:have|have got|need|want|must|gotta|should)|i'?ve got|i'?ve|i got|there(?:'s| is)|don'?t let me forget))\b"#).hit(text)
        let s = TextScanner(text, now).scanAll()
        guard lead || s.date != nil || s.time != nil || s.deadlineDate != nil || s.deadlineTime != nil || s.recurrence != nil || !s.doubts.isEmpty else { return nil }
        let isReminder = rx(#"^(?:wake me|remind me|set (?:a |an )?(?:reminder|alarm)|don'?t let me forget)"#).hit(text)
        let title = title(s)
        if rx(#"\d\s*(?:am|pm)\b|\bat\s+\d{1,2}\b(?!\s+[a-z])"#).hit(title) { return Parsed(intent: .say("That sounds like more than one thing. Tell me one at a time and I'll add each of them.")) }
        // Questions and chat that merely mention a day are not tasks.
        if !lead, text.hasSuffix("?") || rx(#"^(?:who|why|where|how|is|are|does|do|did|can|should|will|would|hello|hi|thanks|thank)\b"#).hit(text) { return nil }
        var d = Draft()
        d.title = title.isBlank ? nil : title; d.date = s.date; d.time = s.time; d.durationMinutes = s.durationMinutes
        if let day = s.deadlineDate { d.deadline = day.at(s.deadlineTime ?? Clock(23, 59)) } else if let t = s.deadlineTime { d.deadline = (s.date ?? now.day).at(t) }
        d.priority = s.priority; d.category = s.category ?? guessCategory(title); d.reminders = s.reminders.uniqued(); d.recurrence = s.recurrence; d.notes = s.notes
        d.isEvent = !isReminder && rx(#"\b(?:\#(eventWords))\b"#).hit(title) && !rx(#"^(?:call|prepare|study|submit|finish|write|send|attend to|plan|book|buy|read|review|revise)\b"#).hit(title)
        d.isReminder = isReminder; d.toCalendar = rx(#"\b(?:to|in|on|into)\s+(?:my\s+|the\s+)?(?:google\s+)?calendar\b"#).hit(s.text); d.partOfDay = s.vaguePart
        return Parsed(intent: .create(d), doubts: s.doubts)
    }

    private static func title(_ s: TextScanner) -> String {
        var t = rx(#"\b(?:to|in|on|into)\s+(?:my\s+|the\s+)?(?:google\s+)?(?:calendar|to-?do list|task list|list|schedule)\b"#).replace(s.leftover(), " ").trimmed
        t = rx(#"^(?:and\s+|also\s+|that\s+)?(?:remind me(?:\s+(?:to|about|that|of))?|set (?:a |an )?(?:reminder|alarm)(?:\s+(?:to|for|about))?|don'?t let me forget(?:\s+(?:to|about))?|i (?:have|have got|need|want|must|gotta|should)(?:\s+to)?|i'?ve(?: got)?(?:\s+to)?|i got(?:\s+to)?|there(?:'s| is)|note down|(?:add|create|make|schedule|book|set up|put|new)(?=\s+(?:an?|the|my|new)\s|\s+(?:\#(generic))\b|\s*$|\s+(?:\#(eventWords))\b)|add|schedule|create)(?:\s+|$)"#).replace(t, "").trimmed
        t = rx(#"^(?:an?|the|my)\s+(?:new\s+)?"#).replace(t, "").trimmed
        t = rx(#"^(?:new\s+)?(?:task|to-?do|item|reminder|event)s?(?:\s*(?:called|named|titled|to|for|about|:)\s*|\s+|$)"#).replace(t, "").trimmed
        t = rx(#"\s+(?:and|to|with|at|on|for)$"#).replace(rx(#"^(?:to|about|that)\s+"#).replace(t, ""), "")
        t = rx(#"^wake me(?: up)?$"#).replace(t, "Wake up")
        return t.trim(" ,.;:-!\"'").capitalizedFirst
    }

    public static func guessCategory(_ title: String) -> String? {
        if rx(#"\b(?:study|assignment|exam|quiz|class|lecture|homework|course|revise|revision|presentation|thesis|research|viva|chapter|lab report)\b"#).hit(title) { return "Study" }
        if rx(#"\b(?:doctor|dentist|gym|workout|medicine|hospital|exercise)\b"#).hit(title) { return "Health" }
        if rx(#"\b(?:buy|groceries|grocery|shopping|purchase)\b"#).hit(title) { return "Shopping" }
        if rx(#"\b(?:pay|bill|rent|invoice|bank|salary)\b"#).hit(title) { return "Finance" }
        if rx(#"\b(?:meeting|client|office|project|report|interview)\b"#).hit(title) { return "Work" }
        return nil
    }
}
