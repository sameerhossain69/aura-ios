import AuraCore
import SwiftUI

struct ChatView: View {
    @Environment(\.theme) private var t
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var askClear = false
    private let starters = ["What do I have today?", "Plan my day", "Remind me to study tomorrow at 9 AM", "Move my unfinished tasks to tomorrow", "What does my week look like?"]
    private func answer(_ s: String) { model.voice.stopAll(); model.chat.send(s) }

    var body: some View {
        let chat = model.chat, voice = model.voice, messages = model.store.messages
        VStack(spacing: 0) {
            ScreenTitle("AURA", back: { voice.stopAll(); dismiss() }) { if !messages.isEmpty { IconButton("trash", "Clear chat") { askClear = true } } }
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if messages.isEmpty {
                            Empty(title: "What's on your mind?", text: "Speak or type. I'll show you what I understood before anything important changes.")
                            ForEach(starters, id: \.self) { s in Button(s) { answer(s) }.font(t, .item).foregroundStyle(t.light).frame(minHeight: 40) }
                        }
                        ForEach(messages) { m in
                            if m.fromMe { Text(m.text).font(t, .item).padding(.horizontal, 16).padding(.vertical, 10).background(t.higher, in: .rect(topLeadingRadius: 20, bottomLeadingRadius: 20, bottomTrailingRadius: 6, topTrailingRadius: 20)).padding(.leading, 60).frame(maxWidth: .infinity, alignment: .trailing) }
                            else { Text(m.text).font(t, .item).padding(.trailing, 30).padding(.vertical, 4).textSelection(.enabled) }
                        }
                        if chat.thinking { Text("One moment").font(t, .body).foregroundStyle(t.muted) }
                        if let r = chat.latest { ReplyExtras(r: r, answer: answer) }
                        Color.clear.frame(height: 1).id("end")
                    }.padding(.horizontal, 20).padding(.vertical, 8)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: messages.count) { withAnimation { scroll.scrollTo("end") } }.onChange(of: chat.latest?.text) { withAnimation { scroll.scrollTo("end") } }.onAppear { scroll.scrollTo("end") }
            }
            if voice.listening { Text(voice.partial.isEmpty ? "Listening" : voice.partial).font(t, .title).foregroundStyle(t.light).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.vertical, 8) }
            else if let e = voice.error { Text(e).font(t, .body).foregroundStyle(t.danger).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.vertical, 8) }
            AskBar()
        }
        .background(t.ground.ignoresSafeArea())
        .alert("Clear this chat?", isPresented: $askClear) { Button("Clear", role: .destructive) { chat.clear() }; Button("Cancel", role: .cancel) {} } message: { Text("Your tasks and events stay as they are.") }
    }
}

private struct ReplyExtras: View {
    let r: Reply, answer: (String) -> Void
    @Environment(\.theme) private var t
    @Environment(Nav.self) private var nav
    var body: some View {
        let today = Moment.now().day
        VStack(alignment: .leading, spacing: 10) {
            if let a = r.action, !r.execute {
                VStack(alignment: .leading, spacing: 0) {
                    switch a {
                    case .create(let x), .delete(let x): Details(x: x, today: today)
                    case .skip(let o), .complete(let o): Details(x: o.task, today: today)
                    case .update(let c):
                        if !r.suggestions.isEmpty { ForEach(r.suggestions, id: \.self) { s in line(s.occurrence.task.title, "\(Phrases.date(s.date, today).capitalizedFirst): \(s.reason)") } }
                        else { ForEach(c, id: \.self) { line($0.to.title, change($0, today)) } }
                    }
                    HStack(spacing: 10) {
                        Button(yes(a)) { answer("Yes") }.buttonStyle(BigButton())
                        Button(deletes(a) ? "Keep it" : "Don't") { answer("No") }.buttonStyle(BigButton(filled: false))
                    }.padding(.top, 14)
                }.panel(t)
            } else if !r.choices.isEmpty { Flow { ForEach(r.choices, id: \.self) { c in Pill(c, false) { answer(c) } } } }
            if !r.items.isEmpty {
                let several = Set(r.items.map(\.date)).count > 1, shown = Array(r.items.prefix(30))
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(shown.enumerated()), id: \.offset) { i, o in
                        if several, i == 0 || shown[i - 1].date != o.date { Text(o.date.map { Phrases.date($0, today).capitalizedFirst } ?? "No date").font(t, .section).foregroundStyle(t.light).padding(.top, 8) }
                        Button { nav.sheet = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { nav.open(o) } } label: {
                            HStack { Text((o.start ?? o.deadline).map { Phrases.time($0.clock) } ?? "Any time").foregroundStyle(t.muted).frame(width: 84, alignment: .leading); Text(o.task.title + (Schedule.isDone(o) ? " (done)" : "")); Spacer() }.font(t, .item).frame(minHeight: 44).contentShape(.rect)
                        }.buttonStyle(.plain)
                    }
                }.panel(t)
            }
        }
    }
    private func deletes(_ a: Action) -> Bool { switch a { case .delete, .skip: true; default: false } }
    private func yes(_ a: Action) -> String { if case .create = a { return "Save" }; return deletes(a) ? "Delete" : "Confirm" }
    private func line(_ a: String, _ b: String) -> some View { VStack(alignment: .leading, spacing: 2) { Text(a).font(t, .section); Text(b).font(t, .body).foregroundStyle(t.muted) }.padding(.bottom, 10) }
    private func change(_ c: Action.Change, _ today: Day) -> String {
        let a = Phrases.when(Occurrence(c.from, c.from.date), today), b = Phrases.when(Occurrence(c.to, c.to.date), today)
        if a == b { return "Reminders: " + Phrases.list(c.to.reminders.map { Phrases.lead($0).lowercased() }) }
        return b.capitalizedFirst + (c.from.startTime == nil && c.from.date == c.to.date ? "" : ", was \(a)")
    }
}

/// Every detail that was understood, so nothing is saved unseen.
private struct Details: View {
    let x: AuraTask, today: Day
    @Environment(\.theme) private var t
    var body: some View {
        Text(x.title).font(t, .title).padding(.bottom, 6)
        ForEach(rows, id: \.0) { k, v in HStack(alignment: .firstTextBaseline) { Text(k).foregroundStyle(t.muted).frame(width: 88, alignment: .leading); Text(v) }.font(t, .body).padding(.vertical, 2) }
    }
    private var rows: [(String, String)] {
        var r: [(String, String)] = []
        if let d = x.date { r.append(("Date", Phrases.date(d, today).capitalizedFirst)) }
        if let s = x.startTime { r.append(("Time", Phrases.time(s) + (x.durationMinutes.map { ", for " + ($0 % 60 == 0 ? Phrases.plural($0 / 60, "hour") : Phrases.plural($0, "minute")) } ?? ""))) }
        if let d = x.deadline { r.append(("Deadline", "\(Phrases.date(d.day, today)) at \(Phrases.time(d.clock))".capitalizedFirst)) }
        if let k = x.recurrence { r.append(("Repeats", k.text)) }
        r.append(("Reminder", x.reminders.isEmpty ? "None" : Phrases.list(x.reminders.map { Phrases.lead($0) })))
        if x.priority != .medium { r.append(("Priority", x.priority.label)) }
        if x.category != "General" { r.append(("Category", x.category)) }
        if !x.notes.isEmpty { r.append(("Notes", x.notes)) }
        return r
    }
}
