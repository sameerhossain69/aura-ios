import Foundation

public enum Action: Hashable, Sendable {
    case create(AuraTask), update([Change]), delete(AuraTask), skip(Occurrence), complete(Occurrence)
    public struct Change: Hashable, Sendable { public var from: AuraTask; public var to: AuraTask; public init(_ f: AuraTask, _ t: AuraTask) { from = f; to = t } }
}

public struct Reply: Sendable {
    public var text: String
    /// Shown on a card. Runs only when `execute` is true or the person confirms.
    public var action: Action?
    public var execute = false
    public var choices: [String] = []
    public var items: [Occurrence] = []
    public var suggestions: [Suggestion] = []
    /// False when the sentence made no sense offline and the AI backend should try.
    public var understood = true
    public init(_ text: String, action: Action? = nil, execute: Bool = false, choices: [String] = [], items: [Occurrence] = [], suggestions: [Suggestion] = [], understood: Bool = true) {
        self.text = text; self.action = action; self.execute = execute; self.choices = choices; self.items = items; self.suggestions = suggestions; self.understood = understood
    }
    public var expectsAnswer: Bool { (action != nil && !execute) || !choices.isEmpty || text.hasSuffix("?") }
}

public struct AssistantOptions: Sendable {
    public var confirmNewItems = true, defaultEventReminders = [30], calendarConnected = false, autoAddToCalendar = false
    public init(confirmNewItems: Bool = true, defaultEventReminders: [Int] = [30], calendarConnected: Bool = false, autoAddToCalendar: Bool = false) {
        self.confirmNewItems = confirmNewItems; self.defaultEventReminders = defaultEventReminders; self.calendarConnected = calendarConnected; self.autoAddToCalendar = autoAddToCalendar
    }
}

/// Holds one conversation. It never touches storage: it proposes an action and the app carries it out.
public final class Assistant {
    private enum Pending {
        case confirm(Action, Draft?), title(Draft), when(Draft), settle(Intent, Doubt, [Doubt]), which([Occurrence], (Occurrence) -> Reply), scope(Occurrence)
    }
    public var options: AssistantOptions
    private var pending: Pending?
    public init(_ options: AssistantOptions = AssistantOptions()) { self.options = options }
    public var awaiting: Bool { pending != nil }
    public func reset() { pending = nil }

    public func handle(_ input: String, _ now: Moment, _ tasks: [AuraTask]) -> Reply {
        let text = TextScanner.normalise(input)
        if let p = pending {
            if rx(#"^(?:no|nope|nah)?[,\s]*(?:cancel|cancel (?:it|that)|never ?mind|forget it|stop|don'?t|no|nope|nah)[.!\s]*$"#).matches(text) { pending = nil; return Reply("Okay, I've left everything as it was.") }
            if let r = answer(p, text, now, tasks) { return r }
            pending = nil
        }
        if rx(#"^(?:thanks|thank you|thx|great|nice|cool)\b.{0,12}$"#).matches(text) { return Reply("Any time.") }
        if rx(#"^(?:hi|hello|hey|salam|assalamu alaikum|good (?:morning|afternoon|evening))(?:\s+aura)?[.!]*$"#).matches(text) { return Reply("\(Phrases.greeting(now.clock)). \(Planner.morningBriefing(tasks, now))") }
        let p = CommandParser.parse(text, now)
        return run(p.intent, p.doubts, now, tasks)
    }

    /// Runs an intent from the offline parser or the AI backend.
    public func run(_ intent: Intent, _ doubts: [Doubt], _ now: Moment, _ tasks: [AuraTask]) -> Reply {
        if let d = doubts.first { pending = .settle(intent, d, Array(doubts.dropFirst())); return ask(d) }
        let today = now.day
        switch intent {
        case .create(let d): return create(d, now)
        case .showDay(let d): return showDay(d, now, tasks)
        case let .showRange(from, to, label):
            let items = tasks.flatMap { Schedule.occurrences($0, from, to) }.filter { !Schedule.isDone($0) }.stable(Schedule.byTime)
            if items.isEmpty { return Reply("Nothing is scheduled for \(label).") }
            // The earliest of equally busy days, as on Android.
            let days = items.compactMap(\.date).uniqued().map { d in (d, items.filter { $0.date == d }.count) }
            let top = days.dropFirst().reduce(days[0]) { $1.1 > $0.1 ? $1 : $0 }
            let extra = top.1 > 1 && items.count > 2 ? " \(Phrases.date(top.0, today).capitalizedFirst) is the busiest with \(top.1)." : ""
            return Reply("You have \(Phrases.plural(items.count, "item")) in \(label).\(extra)", items: items)
        case .showOverdue:
            let late = Schedule.filter(tasks, .overdue, now)
            return late.isEmpty ? Reply("Nothing is overdue.") : Reply("\(Phrases.plural(late.count, "task")) \(late.count == 1 ? "is" : "are") overdue. Say \"suggest a reschedule\" and I'll propose new days.", items: late)
        case .showPriority(let p):
            let hot = Schedule.open(tasks, today).filter { $0.task.priority >= p }.stable(Schedule.byPriority), word = p == .urgent ? "urgent" : "high-priority"
            return hot.isEmpty ? Reply("You have no open \(word) tasks.") : Reply("You have \(Phrases.plural(hot.count, "open \(word) task")).", items: hot)
        case .nextTask:
            if let n = Schedule.next(tasks, now) { return Reply("Next is \(n.task.title), \(Phrases.when(n, today)). That's in \(Phrases.countdown(now, (n.start ?? n.deadline)!)).", items: [n]) }
            guard let f = Schedule.onDay(tasks, today).filter({ !Schedule.isDone($0) }).stable(Schedule.byPriority).first else { return Reply("You have nothing coming up.") }
            return Reply("Nothing has a set time, but \(f.task.title) is on today's list.", items: [f])
        case let .moveUnfinished(from, to):
            let open = Schedule.open(tasks, today).filter { o in o.task.recurrence == nil && !o.task.isEvent && o.date != nil && o.date != to && (from != nil ? o.date == from : o.date! <= today) }.stable(Schedule.byTime)
            if open.isEmpty { return Reply("You have no unfinished tasks to move.") }
            return propose(.update(open.map { .init($0.task, Schedule.move($0.task, to, nil, now)) }), "Move \(Phrases.plural(open.count, "unfinished task")) to \(Phrases.date(to, today)): \(Phrases.list(open.map(\.task.title)))?")
        case .suggestReschedule:
            let s = Planner.suggestReschedule(tasks, now)
            if s.isEmpty { return Reply("Nothing is overdue, so there's nothing to reschedule.") }
            var r = propose(.update(s.map { .init($0.occurrence.task, Schedule.move($0.occurrence.task, $0.date, $0.time, now)) }),
                            "Here's what I suggest: \(Phrases.list(s.map { "\($0.occurrence.task.title) to \(Phrases.date($0.date, today))" })). Shall I move \(s.count == 1 ? "it" : "them")?")
            r.suggestions = s
            return r
        case .planDay(let d): return plan(d, now, tasks)
        case .cancel(let s): return pick(s, now, tasks, "cancel") { [self] o in
            if o.task.recurrence != nil {
                pending = .scope(o)
                return Reply("\(o.task.title) repeats. Cancel only \(Phrases.date(o.date!, today)), or the whole series?", choices: ["Only this one", "Whole series"])
            }
            return propose(.delete(o.task), "Cancel \(o.task.title), \(Phrases.when(o, today))? This deletes it.")
        }
        case .complete(let s): return pick(s, now, tasks, "mark as done") { [self] o in pending = nil; return Reply("Done: \(o.task.title).", action: .complete(o), execute: true) }
        case let .move(s, d, t): return pick(s, now, tasks, "move") { [self] in move($0, d, t, now) }
        case let .addReminder(s, m): return pick(s, now, tasks, "remind you about") { [self] in addReminder($0, m, now) }
        case let .search(w, a, b):
            let found = searchFor(w, a, b, now, tasks)
            if found.isEmpty { return Reply("I couldn't find anything matching \"\(w)\".") }
            if found.count == 1 { return Reply("\(found[0].task.title): \(Phrases.when(found[0], today))\(Schedule.isDone(found[0]) ? ", already done" : "").", items: found) }
            return Reply("I found \(found.count) matches.", items: found)
        case .stats: return Reply("") // The app fills this in, because completions live in its database.
        case .help: return Reply("Try \"Remind me to study marketing tomorrow at 9 AM\", \"What do I have today?\", \"Move my unfinished tasks to tomorrow\", \"Cancel my 5 PM appointment\", or \"Plan my day\".")
        case .say(let t): return Reply(t)
        case .unknown: return Reply("I didn't catch a task or a question in that. Try something like \"Remind me to call Rafi tomorrow at 6 PM\".", understood: false)
        }
    }

    private func ask(_ d: Doubt) -> Reply {
        switch d {
        case .amPm(let t): let c = [Phrases.time(t), Phrases.time(t.adding(minutes: 720))]; return Reply("Is that \(c[0]) or \(c[1])?", choices: c)
        case .whichDay(let o): let c = o.map { Phrases.date($0) }; return Reply("Which day do you mean, \(c[0]) or \(c[1])?", choices: c)
        }
    }

    private func answer(_ p: Pending, _ text: String, _ now: Moment, _ tasks: [AuraTask]) -> Reply? {
        let today = now.day
        switch p {
        case let .confirm(action, draft):
            if rx(#"^(?:yes|yeah|yep|yup|sure|ok|okay|confirm|correct|right|do it|go ahead|save(?: it)?|please do|sounds good|absolutely)\b[\s,.!]*(?:please|do it|save it|go ahead|aura)?[.!]*$"#).matches(text) {
                pending = nil; return Reply(doneText(action, today), action: action, execute: true)
            }
            guard let draft, rx(#"^(?:no[,\s]+)?(?:make it|change (?:it|that|the time|the date) to|actually|i meant|at|on|not .+ but)\b\s*(.*)$"#).hit(text) else { return nil }
            let s = TextScanner(text, now); s.scanReminders(); s.scanPriority(); s.scanDate(); s.scanTime()
            guard s.date != nil || s.time != nil || !s.doubts.isEmpty || s.priority != nil || !s.reminders.isEmpty else { return nil }
            return run(.create(draft.with { $0.date = s.date ?? draft.date; $0.time = s.time ?? draft.time; $0.priority = s.priority ?? draft.priority; if !s.reminders.isEmpty { $0.reminders = s.reminders } }), s.doubts, now, tasks)
        case .title(let d):
            let other = CommandParser.parse(text, now)
            var extra: Draft?
            switch other.intent { case .create(let x): extra = x; case .unknown: break; default: return nil }
            let title = extra?.title ?? text.trim(" .!").capitalizedFirst
            return run(.create(d.with { $0.title = title; $0.date = extra?.date ?? d.date; $0.time = extra?.time ?? d.time; $0.category = d.category ?? CommandParser.guessCategory(title) }), other.doubts, now, tasks)
        case .when(let d):
            if rx(#"^(?:no (?:date|time)|any ?time|whenever|not sure|doesn'?t matter|skip)\b.*"#).matches(text) { return finishCreate(d.with { $0.isReminder = false }, now) }
            var said = text
            if let part = d.partOfDay, rx(#"\d"#).hit(text), !rx(#"\b(?:am|pm)\b"#).hit(text) { said = (rx(#"^\d"#).hit(text) ? "at \(text)" : text) + " in the \(part)" }
            else if rx(#"^\d{1,2}(?::\d{2})?$"#).matches(text) { said = "at \(text)" }
            let s = TextScanner(said, now).scanAll()
            if s.date == nil, s.time == nil, s.recurrence == nil, s.doubts.isEmpty, s.deadlineTime == nil {
                guard let v = s.vaguePart else { return nil }
                pending = .when(d.with { $0.partOfDay = v }); return Reply("What time in the \(v)?")
            }
            // "Buy milk tomorrow at 5 PM" while waiting for a time is a new command, not an answer.
            let left = s.leftover()
            if rx(#"^(?:remind me|add|create|schedule|book|set|move|cancel|delete|show|what|i have|i need)\b\s+\S*[a-z]"#).hit(left) || left.split(separator: " ").filter({ $0.count > 2 }).count > 2 { return nil }
            return run(.create(d.with { $0.date = s.date ?? d.date; $0.time = s.time ?? s.deadlineTime ?? d.time; $0.recurrence = s.recurrence ?? d.recurrence; $0.partOfDay = s.vaguePart ?? d.partOfDay }), s.doubts, now, tasks)
        case let .settle(intent, doubt, rest):
            var day: Day?, time: Clock?
            switch doubt {
            case .amPm(let am):
                let s = TextScanner(text, now); s.scanTime()
                let pm = am.adding(minutes: 720)
                if rx(#"\b(?:am|morning)\b"#).hit(text) || s.time == am { time = am }
                else if rx(#"\b(?:pm|afternoon|evening|night)\b"#).hit(text) || s.time == pm { time = pm }
                else if rx(#"^(?:the )?first\b"#).hit(text) { time = am } else if rx(#"^(?:the )?second\b"#).hit(text) { time = pm } else { return nil }
                if let t = s.time, t != am, t != pm { time = t }
            case .whichDay(let o):
                if let d = o.first(where: { text.same(Phrases.date($0)) }) { day = d }
                else if rx(#"\b(?:first|this|today|tomorrow|coming|sooner)\b"#).hit(text) { day = o.first }
                else if rx(#"\b(?:second|next|later|after)\b"#).hit(text) { day = o.last }
                else { let s = TextScanner(text, now); s.scanDate(); guard let d = s.date else { return nil }; day = d }
            }
            return run(patch(intent, day, time), rest, now, tasks)
        case let .which(options, then):
            var i = options.firstIndex { choice($0, today).same(text) }
            if i == nil { i = ["first|1|one|1st", "second|2|two|2nd", "third|3|three|3rd", "fourth|4|four|4th", "fifth|5|five|5th"].firstIndex { rx(#"^(?:the )?(?:\#($0))(?: one)?[.!]?$"#).matches(text) }.flatMap { $0 < options.count ? $0 : nil } }
            if i == nil {
                let s = TextScanner(text, now).scanWhen()
                let sel = Selection(words: rx(#"^(?:the|my)\s+|\s+one$"#).replace(s.leftover(), ""), date: s.date, time: s.time)
                let m = options.indices.filter { matches(options[$0], sel) }
                guard m.count == 1 else { return nil }
                i = m[0]
            }
            pending = nil
            return then(options[i!])
        case .scope(let o):
            if rx(#"\b(?:whole|all|series|every|entire|everything)\b"#).hit(text) { return propose(.delete(o.task), "Cancel every \(o.task.title)? This deletes the whole series.") }
            if rx(#"\b(?:only|just|this|one|once)\b"#).hit(text) { return propose(.skip(o), "Skip \(o.task.title) on \(Phrases.date(o.date!, today)) and keep the rest?") }
            return nil
        }
    }

    private func patch(_ i: Intent, _ date: Day?, _ time: Clock?) -> Intent {
        func fix(_ s: Selection) -> Selection { Selection(words: s.words, date: date ?? s.date, time: time ?? s.time, eventsOnly: s.eventsOnly) }
        switch i {
        case .create(let d): return .create(d.with { $0.date = d.date ?? date; $0.time = time ?? d.time })
        case .cancel(let s): return .cancel(fix(s))
        case .complete(let s): return .complete(fix(s))
        case let .addReminder(s, m): return .addReminder(fix(s), m)
        case let .move(s, d, t): return .move(s, date ?? d, time ?? t)
        case let .moveUnfinished(f, t): return .moveUnfinished(from: f, to: date ?? t)
        case .planDay(let d): return .planDay(date ?? d)
        default: return i
        }
    }

    private func create(_ d: Draft, _ now: Moment) -> Reply {
        let today = now.day, needsTime = d.isReminder || d.isEvent
        func wait(_ x: Draft, _ q: String, _ c: [String] = []) -> Reply { pending = .when(x); return Reply(q, choices: c) }
        guard let title = d.title, !title.isBlank else { pending = .title(d); return Reply("What should I call it\(d.date.map { " for \(Phrases.date($0, today))" } ?? "")?") }
        if d.date == nil, d.time == nil, d.deadline == nil, needsTime { return wait(d, d.isReminder ? "When should I remind you?" : "When is it?") }
        // A reminder or appointment needs a clock time; a plain task doesn't.
        if d.time == nil, d.deadline == nil, needsTime {
            let part = d.partOfDay.map { d.date == today && $0 == "night" ? "" : " in the \($0)" } ?? ""
            return wait(d, "What time \(Phrases.onDate(d.date!, today))\(part)?")
        }
        if d.date == nil, let t = d.time {
            if t > now.clock { return finishCreate(d.with { $0.date = today }, now) }
            return wait(d, "\(Phrases.time(t)) has already passed today. Which day do you mean?", ["Tomorrow"])
        }
        if d.recurrence == nil, (d.time.flatMap { t in d.date.map { $0.at(t) < now } } ?? false) || (d.date.map { $0 < today } ?? false) { return wait(d.with { $0.date = nil }, "That time has already passed. When should it be instead?") }
        return finishCreate(d, now)
    }

    private func finishCreate(_ d: Draft, _ now: Moment) -> Reply {
        let today = now.day, timed = d.time != nil || d.deadline != nil
        let rem = !d.reminders.isEmpty ? d.reminders : d.isReminder ? [0] : d.isEvent && timed ? options.defaultEventReminders : defaultReminders(hasStart: d.time != nil, hasDeadline: d.deadline != nil)
        let task = AuraTask(title: d.title!, date: d.date, startTime: d.time, durationMinutes: d.durationMinutes, deadline: d.deadline, priority: d.priority ?? .medium, category: d.category ?? "General", reminders: rem.sorted(),
                            recurrence: d.recurrence, notes: d.notes, isEvent: d.isEvent, syncToCalendar: options.calendarConnected && (d.date != nil || d.deadline != nil) && (d.toCalendar || options.autoAddToCalendar), remindersActiveFrom: now)
        let first = Schedule.current(task, today) ?? Occurrence(task, d.date)
        let past = rem.filter { m in task.recurrence == nil && (first.anchor.map { $0.adding(minutes: -m) < now } ?? false) }
        var warn = ""
        if let m = past.max() { warn += " The reminder \(Phrases.lead(m).lowercased()) has already passed, so that one won't ring." }
        if d.toCalendar, !options.calendarConnected { warn += " Google Calendar isn't connected, so it will stay in AURA. You can connect it in Settings." }
        let action = Action.create(task)
        if !options.confirmNewItems, warn.isEmpty { pending = nil; return Reply(doneText(action, today), action: action, execute: true) }
        pending = .confirm(action, d)
        return Reply("\(summary(task, today)).\(warn) Shall I save it?", action: action, choices: ["Yes", "No"])
    }

    private func repeats(_ t: AuraTask, _ r: Recurrence) -> String { r.text.lowercasedFirst + (t.startTime.map { " at \(Phrases.time($0))" } ?? "") }

    private func summary(_ t: AuraTask, _ today: Day) -> String {
        var p = ["\(t.title), \(t.recurrence.map { repeats(t, $0) } ?? Phrases.when(Occurrence(t, t.date), today))"]
        if let d = t.deadline, t.startTime != nil { p.append("due \(Phrases.date(d.day, today)) at \(Phrases.time(d.clock))") }
        if t.priority != .medium { p.append("\(t.priority.label.lowercased()) priority") }
        if t.reminders.contains(where: { $0 > 0 }) { p.append("reminder " + Phrases.list(t.reminders.map { Phrases.lead($0).lowercased() })) }
        return p.joined(separator: ", ")
    }

    private func propose(_ a: Action, _ text: String) -> Reply { pending = .confirm(a, nil); return Reply(text, action: a, choices: ["Yes", "No"]) }

    public func doneText(_ a: Action, _ today: Day) -> String {
        switch a {
        case .create(let t):
            let at = t.recurrence.map { repeats(t, $0) } ?? Phrases.when(Occurrence(t, t.date), today)
            if t.reminders == [0] { return "Your reminder \"\(t.title)\" is set for \(at)." }
            return at == "no date" ? "\(t.title) is on your list." : "\(t.title) is on your schedule, \(at)."
        case .update(let c): return c.count == 1 ? "\(c[0].to.title) is updated: \(Phrases.when(Occurrence(c[0].to, c[0].to.date), today))." : "Moved \(c.count) tasks."
        case .delete(let t): return "\(t.title) is cancelled."
        case .skip(let o): return "\(o.task.title) is cancelled for \(Phrases.date(o.date!, today)) only."
        case .complete(let o): return "Done: \(o.task.title)."
        }
    }

    private func showDay(_ day: Day, _ now: Moment, _ tasks: [AuraTask]) -> Reply {
        let today = now.day, all = Schedule.onDay(tasks, day), items = all.filter { !Schedule.isDone($0) }, name = Phrases.onDate(day, today)
        let late = day == today ? Schedule.filter(tasks, .overdue, now).filter { $0.date != today }.count : 0
        let tail = late > 0 ? " \(Phrases.plural(late, "earlier task")) \(late == 1 ? "is" : "are") overdue." : ""
        if items.isEmpty { return Reply((all.isEmpty ? "Nothing is scheduled \(name)." : "Everything \(name) is done.") + tail) }
        let spoken = Phrases.list(items.prefix(4).map { o in o.task.title + ((o.start ?? o.deadline).map { " at \(Phrases.time($0.clock))" } ?? "") })
        return Reply("You have \(Phrases.plural(items.count, "item")) \(name): \(spoken)\(items.count > 4 ? ", plus \(items.count - 4) more" : "").\(tail)", items: items)
    }

    private func plan(_ day: Day, _ now: Moment, _ tasks: [AuraTask]) -> Reply {
        let p = Planner.planDay(tasks, day, now), name = Phrases.date(day, now.day), none = Phrases.list(p.unplaced.map(\.task.title))
        if p.fixed.isEmpty, p.suggested.isEmpty, p.unplaced.isEmpty { return Reply("There's nothing to plan for \(name) yet. Tell me what you want to get done.") }
        if p.suggested.isEmpty { return Reply(p.unplaced.isEmpty ? "Everything for \(name) already has a time." : "There's no free time left \(name) for \(none).", items: p.fixed) }
        let changes = p.suggested.filter { $0.occurrence.task.recurrence == nil }.map { Action.Change($0.occurrence.task, place($0.occurrence.task, day, $0.start, now)) }
        let steps = Phrases.list(p.suggested.map { "\($0.occurrence.task.title) at \(Phrases.time($0.start))" }), left = p.unplaced.isEmpty ? "" : " There's no room for \(none)."
        if changes.isEmpty { return Reply("A plan for \(name): \(steps).\(left)", items: p.fixed) }
        var r = propose(.update(changes), "A plan for \(name) around your fixed items: \(steps).\(left) Shall I set these times?")
        r.items = p.fixed
        return r
    }

    /// Gives a task a slot. A task that only had a deadline gains a start time and keeps its deadline.
    private func place(_ t: AuraTask, _ day: Day, _ start: Clock, _ now: Moment) -> AuraTask {
        t.date == nil ? t.with { $0.date = day; $0.startTime = start; $0.remindersActiveFrom = now } : Schedule.move(t, day, start, now)
    }

    private func move(_ o: Occurrence, _ date: Day?, _ time: Clock?, _ now: Moment) -> Reply {
        let today = now.day, t = o.task, day = date ?? o.date ?? today
        if let c = time ?? t.startTime, day.at(c) < now { return Reply("\(Phrases.date(day, today).capitalizedFirst) at \(Phrases.time(c)) has already passed. Tell me a later time and I'll move \(t.title).") }
        if t.recurrence != nil {
            guard date == nil, let time else { return Reply("\(t.title) repeats, so I can only change its time by voice. Open it to change the days.") }
            return propose(.update([.init(t, t.with { $0.startTime = time; $0.remindersActiveFrom = now })]), "Move every \(t.title) to \(Phrases.time(time))?")
        }
        let to = Schedule.move(t, day, time, now)
        return propose(.update([.init(t, to)]), "Move \(t.title) from \(Phrases.when(o, today)) to \(Phrases.when(Occurrence(to, to.date), today))?")
    }

    private func addReminder(_ o: Occurrence, _ minutes: [Int], _ now: Moment) -> Reply {
        let t = o.task
        guard let at = o.start ?? o.deadline else { return Reply("\(t.title) has no set time, so I can't count back from it. Give it a time first.") }
        if let late = minutes.filter({ t.recurrence == nil && at.adding(minutes: -$0) < now }).max() { return Reply("\(Phrases.lead(late)) \(t.title) has already passed.") }
        let to = t.with { $0.reminders = (t.reminders + minutes).uniqued().sorted(); $0.remindersActiveFrom = now }
        return propose(.update([.init(t, to)]), "Remind you \(Phrases.list(minutes.map { Phrases.lead($0).lowercased() })) \(t.title), \(Phrases.when(o, now.day))?")
    }

    // MARK: Finding items

    private func pick(_ s: Selection, _ now: Moment, _ tasks: [AuraTask], _ verb: String, _ then: @escaping (Occurrence) -> Reply) -> Reply {
        let found = find(s, tasks, now), today = now.day
        if found.isEmpty {
            let what = (!s.words.isBlank ? "\"\(s.words)\"" : s.eventsOnly ? "an appointment" : "an item") + (s.time.map { " at \(Phrases.time($0))" } ?? "") + (s.date.map { " \(Phrases.onDate($0, today))" } ?? "")
            return Reply("I couldn't find \(what) to \(verb).")
        }
        if found.count == 1 { return then(found[0]) }
        let top = Array(found.prefix(5))
        pending = .which(top, then)
        return Reply("Which one should I \(verb)?", choices: top.map { choice($0, today) })
    }
    private func choice(_ o: Occurrence, _ today: Day) -> String { "\(o.task.title), \(Phrases.when(o, today))" }

    private func searchFor(_ w: String, _ a: Day?, _ b: Day?, _ now: Moment, _ tasks: [AuraTask]) -> [Occurrence] {
        find(Selection(words: w), tasks, now, includeDone: true).filter { o in o.date.map { d in (a.map { d >= $0 } ?? true) && (b.map { d <= $0 } ?? true) } ?? (a == nil) }
    }

    /// For the search box: "marketing next week" or "high priority" work as well as plain words.
    public func search(_ text: String, _ now: Moment, _ tasks: [AuraTask]) -> [Occurrence] {
        switch CommandParser.parse("find \(text)", now).intent {
        case .showPriority(let p): return Schedule.open(tasks, now.day).filter { $0.task.priority >= p }.stable(Schedule.byPriority)
        case .showOverdue: return Schedule.filter(tasks, .overdue, now)
        case let .search(w, a, b):
            let s = TextScanner(text, now); s.scanDate()
            // Only a day was typed, such as "tomorrow".
            if let a, a == b, s.leftover().isBlank { return Schedule.onDay(tasks, a) }
            return searchFor(w, a, b, now, tasks)
        default: return searchFor(text, nil, nil, now, tasks)
        }
    }

    private func find(_ s: Selection, _ tasks: [AuraTask], _ now: Moment, includeDone: Bool = false) -> [Occurrence] {
        let today = now.day
        let pool = tasks.filter { includeDone || !$0.completed }.compactMap { t -> Occurrence? in
            if let d = s.date { return Schedule.occurs(t, on: d) ? Occurrence(t, d) : nil }
            if t.completed { return Occurrence(t, t.date) }
            let c = Schedule.current(t, today)
            // For a repeating item, today's is over by now: mean the next one.
            if t.recurrence != nil, let due = c?.dueBy, due < now { return Schedule.first(t, from: today.adding(days: 1)).map { Occurrence(t, $0) } ?? c }
            return c
        }.filter { (includeDone || !Schedule.isDone($0)) && matches($0, s) }.stable(Schedule.byTime)
        // Prefer what is still ahead over an old appointment with the same name.
        let ahead = pool.filter { !($0.anchor.map { $0 < now } ?? false) }
        let best = !includeDone && pool.count > 1 && !ahead.isEmpty && pool.contains { $0.task.isEvent } ? ahead : pool
        let exact = best.filter { $0.task.title.same(s.words) }
        if !exact.isEmpty, !includeDone { return exact }
        if best.isEmpty, s.eventsOnly { return find(Selection(words: s.words, date: s.date, time: s.time), tasks, now, includeDone: includeDone) }
        return best
    }

    private func matches(_ o: Occurrence, _ s: Selection) -> Bool {
        if let t = s.time, (o.start ?? o.deadline)?.clock != t { return false }
        if let d = s.date, o.date != d { return false }
        if s.eventsOnly, !o.task.isEvent { return false }
        let hay = stems("\(o.task.title) \(o.task.category) \(o.task.details) \(o.task.notes)")
        return stems(s.words).allSatisfy { w in hay.contains { $0 == w || (w.count >= 3 && $0.hasPrefix(w)) } }
    }
    private func stems(_ s: String) -> [String] {
        let stop: Set<String> = ["the", "a", "an", "my", "to", "for", "with", "of", "and", "about", "on", "at", "in", "is", "me"]
        return rx(#"[^\p{L}\p{N}]+"#).replace(s.lowercased(), " ").split(separator: " ").map(String.init).filter { !stop.contains($0) }.map { w in
            guard w.count > 4 else { return w }
            var x = w
            if x.hasSuffix("ing") { x.removeLast(3) }
            if x.hasSuffix("s") { x.removeLast() }
            return x
        }
    }
}
