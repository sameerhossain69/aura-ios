import AuraCore
import SwiftUI

struct TasksView: View {
    @Environment(\.theme) private var t
    @Environment(Model.self) private var model
    @Environment(Nav.self) private var nav
    @State private var query = ""
    @State private var byPriority = false
    private let finder = Assistant()

    var body: some View {
        @Bindable var nav = nav
        let now = Moment.now(), all = model.store.tasks, searching = !query.trimmingCharacters(in: .whitespaces).isEmpty
        let base = searching ? finder.search(query, now, all) : Schedule.filter(all, nav.filter, now)
        let list = byPriority && (searching || nav.filter != .completed) ? base.sorted { a, b in let x = Schedule.isDone(a), y = Schedule.isDone(b); return x != y ? !x : Schedule.byPriority(a, b) } : base
        VStack(alignment: .leading, spacing: 0) {
            ScreenTitle("Tasks") { IconButton("plus", "Add a task") { nav.sheet = .new(nil) } }
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(t.muted)
                TextField("", text: $query, prompt: Text("Search, like \"marketing next week\"").foregroundStyle(t.muted)).font(t, .item).autocorrectionDisabled().accessibilityIdentifier("search")
                if !query.isEmpty { IconButton("xmark", "Clear search") { query = "" } }
            }.padding(.leading, 16).frame(minHeight: 50).overlay(Capsule().strokeBorder(t.muted.opacity(0.6))).padding(.horizontal, 20)
            if !searching {
                ScrollView(.horizontal) { HStack(spacing: 8) { ForEach(TaskFilter.allCases, id: \.self) { f in Pill(f.label, nav.filter == f) { nav.filter = f } } }.padding(.horizontal, 20) }.scrollIndicators(.hidden).padding(.top, 8)
            }
            HStack {
                Button(byPriority ? "Sorted by priority" : "Sorted by time") { byPriority.toggle() }
                Spacer()
                if nav.filter == .overdue, !searching, !list.isEmpty { Button("Suggest new days") { nav.say("Suggest a reschedule for my overdue tasks") } }
            }.font(t, .section).foregroundStyle(t.light).frame(minHeight: 44).padding(.horizontal, 24)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if list.isEmpty {
                        let (a, b) = searching ? ("No matches", "Try fewer words, or a day like \"tomorrow\".") : nav.filter == .overdue ? ("Nothing is overdue", "Unfinished tasks show up here once their time has passed.")
                            : nav.filter == .completed ? ("Nothing completed yet", "Tick a task and it moves here.") : ("Nothing here", "Tap + to add a task.")
                        Empty(title: a, text: b).padding(.horizontal, 12)
                    }
                    ForEach(list) { TaskRow(o: $0, now: now) }
                }.padding(.horizontal, 10).padding(.bottom, 20)
            }.scrollDismissesKeyboard(.immediately)
        }
    }
}
