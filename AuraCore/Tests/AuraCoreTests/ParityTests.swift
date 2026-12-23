import XCTest
@testable import AuraCore

/// Every answer in android-answers.json was recorded from the Android app's own logic. The iPhone must give the same ones.
final class ParityTests: XCTestCase {
    private static let json: [String: Any] = {
        let u = Bundle.module.url(forResource: "android-answers", withExtension: "json")!
        return try! JSONSerialization.jsonObject(with: Data(contentsOf: u)) as! [String: Any]
    }()
    private func n(_ x: Any?) -> String { x.map { "\($0)" } ?? "null" }
    private func ints(_ x: [Int]) -> String { x.map(String.init).joined(separator: ",") }

    private func text(_ i: Intent) -> String {
        func sel(_ s: Selection) -> String { "[\(s.words)|\(n(s.date))|\(n(s.time))|\(s.eventsOnly)]" }
        switch i {
        case .create(let x): return "create title=\(n(x.title))|date=\(n(x.date))|time=\(n(x.time))|dur=\(n(x.durationMinutes))|due=\(n(x.deadline))|pri=\(n(x.priority?.code))|cat=\(n(x.category))|rem=\(ints(x.reminders))|rec=\(n(x.recurrence?.rrule))|notes=\(x.notes)|event=\(x.isEvent)|remind=\(x.isReminder)|cal=\(x.toCalendar)|part=\(n(x.partOfDay))"
        case .showDay(let d): return "day \(d)"
        case let .showRange(a, b, l): return "range \(a) \(b) \(l)"
        case .showOverdue: return "overdue"
        case .showPriority(let p): return "priority \(p.code)"
        case .nextTask: return "next"
        case let .moveUnfinished(f, t): return "unfinished \(n(f)) \(t)"
        case .suggestReschedule: return "suggest"
        case .planDay(let d): return "plan \(d)"
        case .cancel(let s): return "cancel \(sel(s))"
        case .complete(let s): return "complete \(sel(s))"
        case let .move(s, d, t): return "move \(sel(s)) \(n(d)) \(n(t))"
        case let .addReminder(s, m): return "remind \(sel(s)) \(ints(m))"
        case let .search(w, a, b): return "search \(w)|\(n(a))|\(n(b))"
        case .stats: return "stats"
        case .help: return "help"
        case .say(let t): return "say \(t)"
        case .unknown: return "unknown"
        }
    }
    private func text(_ d: Doubt) -> String {
        switch d { case .amPm(let t): return "ampm \(t)"; case .whichDay(let o): return "which " + o.map(\.description).joined(separator: ",") }
    }
    private func text(_ t: AuraTask) -> String {
        "\(t.id.isEmpty ? "0" : t.id):\(t.title)@\(n(t.date)) \(n(t.startTime)) due=\(n(t.deadline)) dur=\(n(t.durationMinutes)) rem=\(ints(t.reminders)) pri=\(t.priority.code) cat=\(t.category) rec=\(n(t.recurrence?.rrule)) done=\(t.completed) thru=\(n(t.doneThrough)) ex=\(t.excludedDates.sorted().map(\.description).joined(separator: ",")) ev=\(t.isEvent) cal=\(t.syncToCalendar) notes=\(t.notes)"
    }
    private func text(_ a: Action?) -> String {
        switch a {
        case nil: return "none"
        case .create(let t)?: return "create \(text(t))"
        case .update(let c)?: return "update " + c.map { text($0.to) }.joined(separator: " ; ")
        case .delete(let t)?: return "delete \(t.id)"
        case .skip(let o)?: return "skip \(o.task.id) \(n(o.date))"
        case .complete(let o)?: return "complete \(o.task.id) \(n(o.date))"
        }
    }
    private func ids(_ o: [Occurrence]) -> String { o.map { "\($0.task.id)@\(n($0.date))" }.joined(separator: ",") }

    private let now = Moment("2026-12-23T10:00")!
    private var tasks: [AuraTask] {
        let td = now.day
        return [
            AuraTask(id: "1", title: "Marketing meeting", date: td.adding(days: 2), startTime: Clock(16, 0), isEvent: true), AuraTask(id: "2", title: "Dentist", date: td, startTime: Clock(17, 0), durationMinutes: 30, isEvent: true),
            AuraTask(id: "3", title: "Write essay", date: td.adding(days: -1), priority: .high), AuraTask(id: "4", title: "Buy milk", date: td),
            AuraTask(id: "5", title: "Gym", date: td.adding(days: -2), startTime: Clock(6, 0), reminders: [15], recurrence: Recurrence(.weekly, days: [.monday, .wednesday])),
            AuraTask(id: "6", title: "Team meeting", date: td.adding(days: 1), startTime: Clock(11, 0), isEvent: true), AuraTask(id: "7", title: "Submit report", deadline: td.adding(days: 1).at(17, 0), reminders: [60, 1440]),
            AuraTask(id: "8", title: "Old thing", date: td.adding(days: -5), completed: true, completedAt: now.adding(days: -4)),
            AuraTask(id: "9", title: "Pay rent", date: Day(2026, 10, 31), reminders: [0], recurrence: Recurrence(.monthly), doneThrough: Day(2026, 10, 31)), AuraTask(id: "10", title: "Someday idea"),
            AuraTask(id: "11", title: "Clean room", date: td.adding(days: -3), startTime: Clock(9, 0)),
        ]
    }

    func testSentences() {
        let list = Self.json["parses"] as! [[String: String]]
        XCTAssertGreaterThan(list.count, 600)
        for p in list {
            let r = CommandParser.parse(p["say"]!, Moment(p["now"]!)!)
            XCTAssertEqual(text(r.intent) + " ? " + r.doubts.map(text).joined(separator: " & "), p["want"], "\(p["now"]!): \(p["say"]!)")
        }
    }

    func testConversations() {
        for chat in Self.json["chats"] as! [[[String: Any]]] {
            let a = Assistant(AssistantOptions(calendarConnected: (chat[0]["say"] as! String).lowercased().contains("calendar")))
            for turn in chat {
                let say = turn["say"] as! String, r = a.handle(say, now, tasks)
                XCTAssertEqual(r.text, turn["text"] as? String, say); XCTAssertEqual(text(r.action), turn["action"] as? String, say)
                XCTAssertEqual(r.execute, turn["run"] as? Bool, say); XCTAssertEqual(r.choices.joined(separator: "|"), turn["choices"] as? String, say)
                XCTAssertEqual(ids(r.items), turn["items"] as? String, say); XCTAssertEqual(r.understood, turn["ok"] as? Bool, say)
            }
        }
    }

    func testSchedule() {
        var got: [String] = []
        for m in ["2026-12-23T10:00", "2026-12-25T18:40", "2027-02-28T23:10", "2028-02-29T07:05"].map({ Moment($0)! }) {
            for f in TaskFilter.allCases { got.append("\(m) \(f.rawValue)=\(ids(Schedule.filter(tasks, f, m)))") }
            got.append("\(m) next=\(n(Schedule.next(tasks, m).map { ids([$0]) }))")
            func r(_ d: DueReminder) -> String { "\(d.occurrence.task.id) \(d.minutesBefore) \(d.at)" }
            got.append("\(m) reminder=\(n(Schedule.nextReminder(tasks, after: m).map(r)))")
            got.append("\(m) between=\(Schedule.reminders(tasks, after: m.adding(days: -3), until: m.adding(days: 9)).map(r).joined(separator: ","))")
            let p = Planner.planDay(tasks, m.day, m)
            got.append("\(m) plan=\(p.suggested.map { "\($0.occurrence.task.id) \($0.start)" }.joined(separator: ","))/\(p.unplaced.map(\.task.id).joined(separator: ","))")
            got.append("\(m) suggest=\(Planner.suggestReschedule(tasks, m).map { "\($0.occurrence.task.id) \($0.date) \(n($0.time)) \($0.reason)" }.joined(separator: ","))")
            got.append("\(m) morning=\(Planner.morningBriefing(tasks, m))"); got.append("\(m) evening=\(Planner.eveningSummary(tasks, [], m))")
            for w in ["marketing", "high priority", "meeting on Friday", "today", "mil", "zebra", "overdue", "report", "pay"] { got.append("\(m) find \(w)=\(ids(Assistant().search(w, m, tasks)))") }
        }
        let want = Self.json["schedule"] as! [String]
        XCTAssertEqual(got.count, want.count)
        for (g, w) in zip(got, want) { XCTAssertEqual(g, w) }
    }
}

final class CoreTests: XCTestCase {
    func testDates() {
        // Every day for 200 years, checked against the system calendar.
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        for k in stride(from: -25000, to: 48000, by: 7) {
            let c = cal.dateComponents([.year, .month, .day, .weekday], from: Date(timeIntervalSince1970: Double(k) * 86400)), d = Day(n: k)
            XCTAssertEqual([d.year, d.month, d.day, d.weekday.rawValue % 7 + 1], [c.year, c.month, c.day, c.weekday]); XCTAssertEqual(Day(d.year, d.month, d.day), d); XCTAssertEqual(Day("\(d)"), d)
        }
        XCTAssertNil(Day(2027, 2, 29)); XCTAssertNotNil(Day(2028, 2, 29))
        let dhaka = TimeZone(identifier: "Asia/Dhaka")!, m = Moment("2026-12-23T10:00")!
        XCTAssertEqual(m.date(in: dhaka).timeIntervalSince1970, 1797998400); XCTAssertEqual(Moment(m.date(in: dhaka), zone: dhaka), m)
        XCTAssertEqual("\(Moment("2026-12-23T10:00:05.123")!)", "2026-12-23T10:00:05")
    }

    func testRepeats() {
        let start = Day(2026, 12, 23)!, r = Recurrence(.weekly, interval: 2, days: [.tuesday, .friday])
        let slow = Array(r.days(from: start).prefix(40))
        for k in 0...60 { let from = start.adding(days: k); XCTAssertEqual(r.first(start: start, onOrAfter: from), slow.first { $0 >= from }) }
        XCTAssertEqual(Recurrence(rrule: r.rrule, start: start), r); XCTAssertNil(Recurrence(rrule: "RRULE:FREQ=MONTHLY;BYDAY=2MO", start: start))
        XCTAssertEqual(Array(Recurrence(.monthly).days(from: Day(2026, 12, 31)!).prefix(3)), [Day(2026, 12, 31)!, Day(2027, 1, 31)!, Day(2027, 3, 31)!])
        XCTAssertEqual(Array(Recurrence(.daily, count: 3).days(from: start)).count, 3)
    }

    func testAiAnswers() {
        func d(_ s: String) -> Intent { AiIntent.decode(Data(s.utf8)).intent }
        guard case .create(let x) = d(#"{"intent":"create","title":"Tutoring","date":"2026-12-26","time":"17:30","reminders":[15],"recurrence":{"frequency":"weekly","days":["SATURDAY"]},"isEvent":true}"#) else { return XCTFail() }
        XCTAssertEqual(x.time, Clock(17, 30)); XCTAssertEqual(x.recurrence?.days, [.saturday]); XCTAssertTrue(x.isEvent)
        XCTAssertEqual(d("nope"), .unknown); XCTAssertEqual(d(#"{"intent":"cancel"}"#), .unknown); XCTAssertEqual(d(#"{"question":"Which class?"}"#), .say("Which class?"))
    }

    func testSyncFields() throws {
        let t = AuraTask(id: "abc", title: "Study", details: "x", date: Day(2026, 12, 24), startTime: Clock(9, 5), deadline: Moment("2026-12-25T17:00"), priority: .high, reminders: [0, 30], recurrence: Recurrence(.weekly, days: [.thursday]), excludedDates: [Day(2026, 12, 31)!], notes: "n", isEvent: true)
        // Through real JSON, as it travels.
        let sent = try JSONSerialization.jsonObject(with: JSONSerialization.data(withJSONObject: Wire.fields(t))) as! [String: Any]
        XCTAssertEqual(Wire.task("abc", sent), t)
        XCTAssertTrue(Wire.changed(Wire.fields(t), since: sent).isEmpty)
        XCTAssertEqual(Set(Wire.changed(Wire.fields(t.with { $0.completed = true; $0.date = nil }), since: sent).keys), ["completed", "date"])
        XCTAssertEqual(Wire.task("abc", ["completed": true], over: t)?.title, "Study")
        let c = Completion(id: "c1", taskId: "abc", occurrence: nil, title: "Study", priority: .low, category: "Study", at: Moment("2026-12-23T10:00")!, onTime: true, previousDoneThrough: nil)
        XCTAssertEqual(Wire.completion("c1", Wire.fields(c)), c)
    }

    func testStats() {
        let now = Moment("2026-12-23T10:00")!
        func c(_ i: Int, _ ago: Int, _ ok: Bool) -> Completion { Completion(id: "\(i)", taskId: "1", occurrence: nil, title: "a", priority: .low, category: i == 3 ? "Work" : "Study", at: now.adding(days: -ago), onTime: ok, previousDoneThrough: nil) }
        let s = Planner.stats([c(1, 0, true), c(2, 1, false), c(3, 3, true)], now.day)
        XCTAssertEqual([s.today, s.weekTotal, s.streak, s.onTimePercent], [1, 3, 2, 66]); XCTAssertEqual(s.byCategory.first?.name, "Study")
    }
}
