import AuraCore
import SwiftUI

enum Tab: String, CaseIterable {
    case today = "Today", tasks = "Tasks", calendar = "Calendar", insights = "Insights"
    var icon: String { switch self { case .today: "sun.horizon.fill"; case .tasks: "checkmark.circle"; case .calendar: "calendar"; case .insights: "chart.bar.fill" } }
}
enum Sheet: Identifiable {
    case chat, settings, edit(AuraTask), new(Day?)
    var id: String { switch self { case .chat: "chat"; case .settings: "settings"; case .edit(let t): "e" + t.id; case .new(let d): "n" + (d?.description ?? "") } }
}

/// Which screen is open. Passed down so any screen can open another.
@MainActor @Observable
final class Nav {
    var tab = Tab.today
    var sheet: Sheet?
    var filter = TaskFilter.today
    func say(_ text: String) { Model.shared.chat.send(text); sheet = .chat }
    func talk() { sheet = .chat; Model.shared.chat.listen() }
    func open(_ o: Occurrence) { if !o.task.isFromCalendar { sheet = .edit(o.task) } }
}

struct RootView: View {
    @Environment(Model.self) private var model
    @State private var nav = Nav()

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { ctx in
            let theme = Theme.make(ring: model.settings.ring, hour: Moment(ctx.date).clock.hour)
            content(theme)
                .environment(nav).environment(\.theme, theme)
                .tint(theme.light).foregroundStyle(theme.text).preferredColorScheme(.dark)
                .fullScreenCover(item: $nav.sheet) { s in
                    Group {
                        switch s {
                        case .chat: ChatView()
                        case .settings: SettingsView()
                        case .edit(let t): EditView(original: t)
                        case .new(let d): EditView(original: AuraTask(title: "", date: d ?? Moment.now().day), isNew: true)
                        }
                    }
                    .environment(nav).environment(model).environment(\.theme, theme).tint(theme.light).foregroundStyle(theme.text).preferredColorScheme(.dark)
                }
        }
        .task { if !model.settings.asked { _ = await model.reminders.ask() } }
        .onChange(of: model.chat.openTask) { _, id in
            if let id, let t = model.store.tasks.first(where: { $0.id == id }) { nav.sheet = .edit(t) }
            model.chat.openTask = nil
        }
    }

    private func content(_ t: Theme) -> some View {
        VStack(spacing: 0) {
            Group {
                switch nav.tab { case .today: HomeView(); case .tasks: TasksView(); case .calendar: CalendarView(); case .insights: InsightsView() }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            if nav.tab == .today { AskBar(showAdd: true) }
            HStack {
                ForEach(Tab.allCases, id: \.self) { x in
                    let on = nav.tab == x
                    Button { nav.tab = x } label: {
                        VStack(spacing: 4) {
                            Image(systemName: x.icon).font(.system(size: 19)).frame(width: 60, height: 30).foregroundStyle(on ? t.ground : t.muted).background(on ? t.light : .clear, in: .capsule)
                            Text(x.rawValue).font(t, .tiny).foregroundStyle(on ? t.text : t.muted)
                        }.frame(maxWidth: .infinity).contentShape(.rect)
                    }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("tab-\(x.rawValue)")
                }
            }.padding(.top, 8).padding(.bottom, 2)
        }.background(t.ground.ignoresSafeArea())
    }
}
