import AuraCore
import Foundation

/// Connects the conversation engine to storage, the AI backend and speech.
@MainActor @Observable
final class Chat {
    /// The card, choices and list that go with the newest reply.
    private(set) var latest: Reply?
    private(set) var thinking = false
    /// A task to open, set when a notification is tapped.
    var openTask: String?
    @ObservationIgnored private let engine = Assistant()
    @ObservationIgnored private let store: Store
    @ObservationIgnored private let settings: Settings
    @ObservationIgnored private let voice: Voice
    @ObservationIgnored private var history: String?
    @ObservationIgnored private var queue: Task<Void, Never>?

    init(store: Store, settings: Settings, voice: Voice) { self.store = store; self.settings = settings; self.voice = voice }

    func send(_ raw: String, byVoice: Bool = false) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        // One at a time, in the order they were said.
        let before = queue
        queue = Task {
            await before?.value
            latest = nil; store.add(text, fromMe: true); thinking = true
            let r = await respond(text)
            thinking = false; store.add(r.text, fromMe: false); latest = r
            if byVoice, settings.speakReplies { voice.speak(r.text) { if r.expectsAnswer { self.listen() } } }
        }
    }
    func listen() { Task { await voice.listen { self.send($0, byVoice: true) } } }

    private func respond(_ text: String) async -> Reply {
        engine.options = AssistantOptions(confirmNewItems: settings.confirmNewItems, defaultEventReminders: settings.eventReminders)
        let now = Moment.now(), tasks = Model.shared.all, past = history, sync = Model.shared.sync
        history = nil
        var r = past != nil ? Reply("", understood: false) : engine.handle(text, now, tasks)
        if !r.understood {
            if sync.aiReady {
                do {
                    let p = try await sync.interpret(text, now, past)
                    let x = engine.run(p.intent, p.doubts, now, tasks)
                    // The AI asked something back, so the next sentence needs this exchange as context.
                    if case .say = p.intent, x.text.hasSuffix("?") { history = "Owner: \(text)\nYou: \(x.text)" }
                    r = x
                } catch {
                    let offline = past != nil ? engine.handle(text, now, tasks) : r
                    r = offline.understood ? offline : Reply("\((error as? Failure)?.text ?? "I couldn't reach the AI backend.") I can still handle everyday commands, like \"Remind me to call Rafi tomorrow at 6 PM\".")
                }
            } else { r.text += " Free-form questions need the AI backend, which isn't set up yet." }
        }
        if r.text.isEmpty { r = stats(now) }
        if let a = r.action {
            // Calendar events belong to the Calendar app.
            if touchesCalendar(a) { engine.reset(); return Reply("That one comes from your iPhone's calendar. You can change it in the Calendar app.") }
            if r.execute { store.apply(a) }
        }
        return r
    }

    private func touchesCalendar(_ a: Action) -> Bool {
        switch a {
        case .create: return false
        case .update(let c): return c.contains { $0.from.isFromCalendar }
        case .delete(let t): return t.isFromCalendar
        case .skip(let o), .complete(let o): return o.task.isFromCalendar
        }
    }

    private func stats(_ now: Moment) -> Reply {
        let s = Planner.stats(store.completions, now.day)
        guard s.weekTotal > 0 else { return Reply("You haven't finished any tasks in the last 7 days yet.") }
        let best = s.week.dropFirst().reduce(s.week[0]) { $1.completed > $0.completed ? $1 : $0 }
        return Reply("You finished \(Phrases.plural(s.today, "task")) today and \(s.weekTotal) in the last 7 days.\(s.onTimePercent.map { " \($0)% were on time." } ?? "") Your best day was \(Phrases.date(best.date, now.day)) with \(best.completed).")
    }

    func clear() { reset(); store.clearMessages() }
    func reset() { engine.reset(); history = nil; latest = nil }
}
