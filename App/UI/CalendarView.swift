import AuraCore
import SwiftUI

/// Weeks start on Sunday, as they do in Bangladesh.
private extension Day { var weekStart: Day { adding(days: -(weekday.rawValue % 7)) } }

struct CalendarView: View {
    @Environment(\.theme) private var t
    @Environment(Model.self) private var model
    @Environment(Nav.self) private var nav
    @State private var span = "Month"
    @State private var day = Moment.now().day
    private let months = Calendar(identifier: .gregorian).monthSymbols

    var body: some View {
        let now = Moment.now(), today = now.day, all = model.all
        VStack(alignment: .leading, spacing: 0) {
            ScreenTitle("Calendar") { IconButton("plus", "Add on \(Phrases.date(day))") { nav.sheet = .new(day) } }
            HStack(spacing: 8) { ForEach(["Day", "Week", "Month"], id: \.self) { s in Pill(s, span == s) { span = s } } }.padding(.horizontal, 20)
            HStack(spacing: 0) {
                IconButton("chevron.left", "Previous \(span.lowercased())") { step(-1) }
                Text(title).font(t, .section)
                Spacer()
                if day != today { Button("Today") { day = today }.font(t, .section).foregroundStyle(t.light).padding(8).accessibilityIdentifier("go-today") }
                IconButton("chevron.right", "Next \(span.lowercased())") { step(1) }
            }.padding(.horizontal, 8)
            switch span { case "Day": dayView(all, now); case "Week": week(all, now); default: month(all, now) }
        }
    }
    private func step(_ n: Int) { day = span == "Day" ? day.adding(days: n) : span == "Week" ? day.adding(days: 7 * n) : day.adding(months: n) }
    private var title: String {
        if span == "Day" { return long(day) }
        if span == "Month" { return "\(months[day.month - 1]) \(day.year)" }
        let a = day.weekStart, b = a.adding(days: 6)
        return "\(a.day) \(months[a.month - 1].prefix(3)) to \(b.day) \(months[b.month - 1].prefix(3)) \(b.year)"
    }
    private func long(_ d: Day) -> String { "\(d.weekday.full), \(d.day) \(months[d.month - 1])" }

    private func month(_ all: [AuraTask], _ now: Moment) -> some View {
        let first = day.monthStart.weekStart, weeks = (day.monthEnd.n - first.n) / 7 + 1
        let items = Dictionary(grouping: all.flatMap { Schedule.occurrences($0, first, first.adding(days: weeks * 7 - 1)) }) { $0.date! }
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) { ForEach(0..<7, id: \.self) { i in Text(first.adding(days: i).weekday.short).font(t, .tiny).foregroundStyle(t.muted).frame(maxWidth: .infinity) } }.padding(.bottom, 4)
                ForEach(0..<weeks, id: \.self) { w in
                    HStack(spacing: 4) { ForEach(0..<7, id: \.self) { i in cell(first.adding(days: w * 7 + i), items[first.adding(days: w * 7 + i)] ?? [], now.day) } }.padding(.vertical, 2)
                }
                SectionTitle(long(day)).padding(.top, 10)
                list(Schedule.onDay(all, day), now)
            }.padding(.horizontal, 16).padding(.bottom, 20)
        }
    }
    private func cell(_ d: Day, _ items: [Occurrence], _ today: Day) -> some View {
        let on = d == day, out = d.month != day.month
        return Button { day = d } label: {
            VStack(spacing: 4) {
                Text("\(d.day)").font(t, d == today ? .section : .item).foregroundStyle(on ? t.ground : d == today ? t.light : out ? t.muted.opacity(0.6) : t.text)
                HStack(spacing: 3) { ForEach(Array(items.prefix(3).enumerated()), id: \.offset) { _, o in Circle().fill(on ? t.ground : o.task.isEvent ? (t.ring ? Theme.coral : t.deep) : o.task.priority.color).frame(width: 5, height: 5) } }.frame(height: 5)
            }.frame(maxWidth: .infinity, minHeight: 48).background(on ? t.light : .clear, in: .rect(cornerRadius: 12)).contentShape(.rect)
        }.buttonStyle(.plain).accessibilityLabel("\(long(d)), \(Phrases.plural(items.count, "item"))").accessibilityAddTraits(on ? .isSelected : [])
    }
    @ViewBuilder private func list(_ items: [Occurrence], _ now: Moment) -> some View {
        if items.isEmpty { Text("Nothing scheduled.").font(t, .body).foregroundStyle(t.muted).padding(.bottom, 10) }
        ForEach(items) { TaskRow(o: $0, now: now, showDate: false) }
    }

    private func week(_ all: [AuraTask], _ now: Moment) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    let d = day.weekStart.adding(days: i), items = Schedule.onDay(all, d)
                    HStack(alignment: .top, spacing: 4) {
                        VStack { Text(d.weekday.short).font(t, .tiny).foregroundStyle(t.muted); Text("\(d.day)").font(t, .title).foregroundStyle(d == now.day ? t.light : t.text) }.frame(width: 52).padding(.top, 8)
                        VStack(alignment: .leading, spacing: 0) {
                            if items.isEmpty { Text("Free").font(t, .body).foregroundStyle(t.muted).frame(minHeight: 56).padding(.leading, 12) }
                            ForEach(items) { TaskRow(o: $0, now: now, showDate: false) }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.padding(.vertical, 6).overlay(alignment: .top) { t.line.frame(height: 1) }
                }
            }.padding(.horizontal, 12).padding(.bottom, 20)
        }
    }

    private func dayView(_ all: [AuraTask], _ now: Moment) -> some View {
        let items = Schedule.onDay(all, day), timed = items.filter { $0.start != nil }, loose = items.filter { $0.start == nil }, h: CGFloat = 60, lanes = lanes(timed)
        return VStack(spacing: 0) {
            if !loose.isEmpty { VStack(alignment: .leading, spacing: 0) { list(loose, now) }.padding(.horizontal, 12) }
            ScrollViewReader { scroll in
                ScrollView {
                    ZStack(alignment: .topLeading) {
                        VStack(spacing: 0) { ForEach(0..<24, id: \.self) { k in HStack(alignment: .top, spacing: 10) { Text(Phrases.time(Clock(k, 0))).font(t, .tiny).foregroundStyle(t.muted).frame(width: 52, alignment: .trailing); t.line.frame(height: 1) }.frame(height: h, alignment: .top).id(k) } }
                        GeometryReader { g in
                            let w = (g.size.width - 64) / CGFloat(max(1, lanes.count))
                            ForEach(Array(lanes.enumerated()), id: \.offset) { i, lane in
                                ForEach(lane) { o in
                                    let from = o.task.startTime!.minuteOfDay, len = min(max(o.task.durationMinutes ?? 45, 30), 1440 - min(from, 1410))
                                    Button { nav.open(o) } label: {
                                        VStack(alignment: .leading, spacing: 0) { Text(o.task.title).font(t, .section).foregroundStyle(Schedule.isDone(o) ? t.muted : t.light).lineLimit(len >= 60 ? 2 : 1); if len >= 45 { Text(Phrases.time(o.task.startTime!)).font(t, .tiny).foregroundStyle(t.muted) } }
                                            .padding(.horizontal, 10).padding(.vertical, 4).frame(width: w - 2, height: h * CGFloat(len) / 60 - 2, alignment: .topLeading).background(t.higher, in: .rect(cornerRadius: 10))
                                    }.buttonStyle(.plain).offset(x: 64 + w * CGFloat(i), y: h * CGFloat(from) / 60)
                                }
                            }
                            if day == now.day { t.danger.frame(width: g.size.width - 62, height: 2).offset(x: 62, y: h * CGFloat(now.clock.minuteOfDay) / 60) }
                        }
                    }.frame(height: h * 24).padding(.trailing, 16).padding(.top, 8)
                }.onAppear { scroll.scrollTo(max(0, (timed.first?.task.startTime?.hour ?? 8) - 1), anchor: .top) }.id(day)
            }
        }
    }
    /// Overlapping items sit side by side.
    private func lanes(_ items: [Occurrence]) -> [[Occurrence]] {
        var out: [[Occurrence]] = []
        func end(_ o: Occurrence) -> Moment { o.start!.adding(minutes: max(30, o.task.durationMinutes ?? 45)) }
        for o in items.sorted(by: { $0.start! < $1.start! }) { if let i = out.firstIndex(where: { end($0.last!) <= o.start! }) { out[i].append(o) } else { out.append([o]) } }
        return out
    }
}
