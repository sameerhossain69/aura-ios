import AuraCore
import Foundation
import SwiftData

/// One task or one tick. The fields are kept exactly as the server and the Android app spell them.
@Model
final class Record {
    @Attribute(.unique) var uid: String
    var kind: String
    var data: Data
    /// The fields as the server last knew them. Comparing shows what still has to be sent.
    var shadow: Data?
    /// Milliseconds, the same clock Android uses.
    var changedAt: Int
    var gone: Bool

    init(uid: String, kind: String, data: Data, changedAt: Int) { self.uid = uid; self.kind = kind; self.data = data; self.changedAt = changedAt; gone = false }
}

@Model
final class Message {
    var fromMe: Bool
    var text: String
    var at: Date
    init(fromMe: Bool, text: String) { self.fromMe = fromMe; self.text = text; at = .now }
}

func jsonData(_ f: [String: Any]) -> Data { (try? JSONSerialization.data(withJSONObject: f, options: .sortedKeys)) ?? Data("{}".utf8) }
func jsonFields(_ d: Data?) -> [String: Any]? { d.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } }

/// Every change passes through here, so reminders and sync can't be forgotten.
@MainActor @Observable
final class Store {
    private(set) var tasks: [AuraTask] = []
    private(set) var completions: [Completion] = []
    private(set) var messages: [Message] = []
    @ObservationIgnored var onChange: (_ mine: Bool) -> Void = { _ in }
    @ObservationIgnored let context: ModelContext
    /// Set when the database couldn't be opened, so nothing is lost without a word.
    private(set) var problem: String?

    init(inMemory: Bool = false) {
        let schema = Schema([Record.self, Message.self])
        do {
            context = ModelContext(try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)))
        } catch {
            context = ModelContext(try! ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)))
            problem = "AURA couldn't open its database, so changes made now won't be kept. Restart your iPhone and open AURA again."
        }
        context.autosaveEnabled = false
        reload()
    }

    func records() -> [Record] { (try? context.fetch(FetchDescriptor<Record>())) ?? [] }
    func record(_ uid: String) -> Record? { try? context.fetch(FetchDescriptor<Record>(predicate: #Predicate { $0.uid == uid })).first }

    func commit() { do { try context.save() } catch { problem = "The last change couldn't be saved. Check that your iPhone has free space." }; reload() }

    private func reload() {
        let live = records().filter { !$0.gone }
        tasks = live.filter { $0.kind == "task" }.compactMap { r in jsonFields(r.data).flatMap { Wire.task(r.uid, $0) } }.sorted { $0.id < $1.id }
        completions = live.filter { $0.kind == "completion" }.compactMap { r in jsonFields(r.data).flatMap { Wire.completion(r.uid, $0) } }.sorted { $0.at > $1.at }
        messages = (try? context.fetch(FetchDescriptor<Message>(sortBy: [SortDescriptor(\.at)]))) ?? []
    }

    static func millis() -> Int { Int(Date().timeIntervalSince1970 * 1000) }

    private func write(_ uid: String, _ kind: String, _ fields: [String: Any]) {
        let d = jsonData(fields)
        if let r = record(uid) { r.data = d; r.gone = false; r.changedAt = max(Self.millis(), r.changedAt + 1) }
        else { context.insert(Record(uid: uid, kind: kind, data: d, changedAt: Self.millis())) }
    }
    private func remove(_ uid: String) {
        guard let r = record(uid) else { return }
        // Something the server knows about must be deleted there too, so it stays as a marker until then.
        if r.shadow == nil { context.delete(r) } else { r.gone = true; r.changedAt = max(Self.millis(), r.changedAt + 1) }
    }

    @discardableResult func save(_ task: AuraTask) -> String {
        var t = task
        if t.id.isEmpty { t.id = UUID().uuidString.lowercased() }
        let old = tasks.first { $0.id == t.id }
        if old == nil || old!.date != t.date || old!.startTime != t.startTime || old!.deadline != t.deadline || old!.reminders != t.reminders || old!.recurrence != t.recurrence { t.remindersActiveFrom = .now() }
        write(t.id, "task", Wire.fields(t)); commit(); onChange(true)
        return t.id
    }
    func delete(_ t: AuraTask) { remove(t.id); commit(); onChange(true) }

    func complete(_ o: Occurrence, now: Moment = .now()) {
        guard let t = tasks.first(where: { $0.id == o.task.id }) else { return }
        let fresh = Occurrence(t, o.date)
        guard !Schedule.isDone(fresh) else { return }
        let c = Completion(id: UUID().uuidString.lowercased(), taskId: t.id, occurrence: o.date, title: t.title, priority: t.priority, category: t.category, at: now, onTime: fresh.dueBy.map { now <= $0 } ?? true, previousDoneThrough: t.doneThrough)
        write(c.id, "completion", Wire.fields(c)); write(t.id, "task", Wire.fields(Schedule.complete(fresh, now)))
        commit(); onChange(true)
    }

    /// Takes back the latest tick on this task.
    func undo(_ id: String) {
        guard let t = tasks.first(where: { $0.id == id }) else { return }
        let last = completions.first { $0.taskId == id }
        write(id, "task", Wire.fields(t.with { $0.completed = false; $0.completedAt = nil; $0.doneThrough = last?.previousDoneThrough }))
        if let last { remove(last.id) }
        commit(); onChange(true)
    }

    func apply(_ a: Action) {
        switch a {
        case .create(let t): save(t)
        // A task deleted in the meantime stays deleted.
        case .update(let c): for x in c where tasks.contains(where: { $0.id == x.to.id }) { save(x.to) }
        case .delete(let t): delete(t)
        case .skip(let o): if let t = tasks.first(where: { $0.id == o.task.id }), let d = o.date { save(t.with { $0.excludedDates.insert(d) }) }
        case .complete(let o): complete(o)
        }
    }

    func add(_ text: String, fromMe: Bool) {
        context.insert(Message(fromMe: fromMe, text: text))
        messages.prefix(max(0, messages.count - 199)).forEach { context.delete($0) }
        commit()
    }
    func clearMessages() { messages.forEach { context.delete($0) }; commit() }
    func wipe() { records().forEach { context.delete($0) }; messages.forEach { context.delete($0) }; commit() }

    func exportJson() -> Data {
        let all: [String: Any] = ["app": "AURA", "exportedAt": Moment.now().description, "tasks": tasks.map { Wire.fields($0).merging(["uid": $0.id]) { $1 } }, "completions": completions.map { Wire.fields($0) }]
        return (try? JSONSerialization.data(withJSONObject: all, options: [.prettyPrinted, .sortedKeys])) ?? Data()
    }
}

/// Sample items for the automated tests and screenshots.
enum Demo {
    @MainActor static func fill(_ s: Store, _ settings: Settings) {
        settings.name = "Sameer"; settings.asked = true; settings.speakReplies = false
        guard ProcessInfo.processInfo.arguments.contains("-demo") else { return }
        let now = Moment.now(), today = now.day, soon = now.adding(minutes: 119).toMinute
        s.save(AuraTask(title: "Group meeting", date: soon.day, startTime: soon.clock, durationMinutes: 60, category: "Work", isEvent: true))
        s.save(AuraTask(title: "Write report introduction", date: today, priority: .high, category: "Study")); s.save(AuraTask(title: "Buy groceries", date: today, category: "Shopping"))
        s.save(AuraTask(title: "Return library books", date: today.adding(days: -2))); s.save(AuraTask(title: "Gym", date: today, startTime: Clock(23, 30), category: "Health", recurrence: Recurrence(.daily)))
        s.save(AuraTask(id: "demo-phone-bill", title: "Pay phone bill", date: today, category: "Finance"))
        if let t = s.tasks.first(where: { $0.title == "Pay phone bill" }) { s.complete(Occurrence(t, today)) }
    }
}
