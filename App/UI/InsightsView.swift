import AuraCore
import SwiftUI

struct InsightsView: View {
    @Environment(\.theme) private var t
    @Environment(Model.self) private var model
    @Environment(Nav.self) private var nav

    var body: some View {
        let now = Moment.now(), today = now.day, all = model.all, s = Planner.stats(model.store.completions, today), late = Planner.suggestReschedule(model.store.tasks, now)
        let week = (0..<7).map { today.adding(days: $0) }.map { d in (d, Schedule.onDay(all, d).filter { !Schedule.isDone($0) }.count) }, top = week.dropFirst().reduce(week[0]) { $1.1 > $0.1 ? $1 : $0 }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ScreenTitle("Insights").padding(.horizontal, -20)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Finished in the last 7 days").font(t, .body).foregroundStyle(t.muted)
                    Text("\(s.weekTotal)").font(t, .huge)
                    bars(s.week.map { ($0.date.weekday.short, $0.completed) }, "completed")
                    if s.weekTotal == 0 { Text("Tick off a task and it will show up here.").font(t, .body).foregroundStyle(t.muted).padding(.top, 6) }
                }.panel(t)
                if s.weekTotal > 0 {
                    fact("On time", s.onTimePercent.map { "\($0)%" } ?? "No data"); fact("Days in a row with something finished", "\(s.streak)")
                    ForEach(s.byCategory.prefix(4), id: \.name) { fact($0.name, Phrases.plural($0.count, "task")) }
                }
                SectionTitle("The next 7 days").padding(.top, 16)
                VStack(alignment: .leading, spacing: 10) {
                    bars(week.map { ($0.0 == today ? "Today" : $0.0.weekday.short, $0.1) }, "scheduled")
                    Text(top.1 == 0 ? "Your week is open." : "\(Phrases.date(top.0, today).capitalizedFirst) is the fullest, with \(Phrases.plural(top.1, "item")).").font(t, .body).foregroundStyle(t.muted)
                }.panel(t)
                HStack(spacing: 10) { Button("Plan today") { nav.say("Plan my day") }.buttonStyle(BigButton()); Button("Plan tomorrow") { nav.say("Plan my day tomorrow") }.buttonStyle(BigButton(filled: false)) }.padding(.top, 14)
                if !late.isEmpty {
                    SectionTitle("Worth rescheduling", action: "Review and move") { nav.say("Suggest a reschedule for my overdue tasks") }.padding(.top, 16)
                    ForEach(late.prefix(6), id: \.self) { x in VStack(alignment: .leading, spacing: 2) { Text(x.occurrence.task.title).font(t, .item); Text("\(Phrases.date(x.date, today).capitalizedFirst): \(x.reason)").font(t, .small).foregroundStyle(t.muted) }.padding(.vertical, 8) }
                }
            }.padding(.horizontal, 20).padding(.bottom, 24)
        }
    }
    private func fact(_ a: String, _ b: String) -> some View { HStack { Text(a).font(t, .item).foregroundStyle(t.muted); Spacer(); Text(b).font(t, .section) }.padding(.vertical, 8) }
    private func bars(_ d: [(String, Int)], _ what: String) -> some View {
        let top = max(1, d.map(\.1).max() ?? 1)
        return HStack(alignment: .bottom) {
            ForEach(Array(d.enumerated()), id: \.offset) { _, x in
                VStack(spacing: 4) { Text(x.1 > 0 ? "\(x.1)" : " ").font(t, .tiny).foregroundStyle(t.muted); RoundedRectangle(cornerRadius: 6).fill(x.1 > 0 ? t.brush : AnyShapeStyle(t.higher)).frame(width: 22, height: 4 + 84 * CGFloat(x.1) / CGFloat(top)); Text(x.0).font(t, .tiny).foregroundStyle(t.muted).lineLimit(1).minimumScaleFactor(0.7) }.frame(maxWidth: .infinity)
            }
        }.padding(.top, 10).accessibilityElement(children: .ignore).accessibilityLabel(d.map { "\($0.0): \($0.1) \(what)" }.joined(separator: ", "))
    }
}
