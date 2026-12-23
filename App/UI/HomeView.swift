import AuraCore
import SwiftUI

struct HomeView: View {
    @Environment(\.theme) private var t
    @Environment(Model.self) private var model
    @Environment(Nav.self) private var nav
    @State private var off = false

    var body: some View {
        // The countdown is the one thing that needs every second.
        TimelineView(.periodic(from: .now, by: 1)) { ctx in page(Moment(ctx.date)) }
            .task(id: model.settings.asked) { await check() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in Task { await check() } }
    }
    private func check() async {
        let allowed = await model.reminders.allowed()
        off = model.settings.asked && [.denied, .notDetermined].contains(allowed) && !ProcessInfo.processInfo.arguments.contains("-uitest")
    }

    private func page(_ now: Moment) -> some View {
        let all = model.all, today = now.day, next = Schedule.next(all, now)
        let pending = Schedule.filter(all, .today, now).filter { !$0.task.isEvent }, late = Schedule.filter(all, .overdue, now).filter { $0.date.map { $0 < today } ?? false }
        let events = all.filter(\.isEvent).flatMap { Schedule.occurrences($0, today, today.adding(days: 7)) }.filter { !Schedule.isDone($0) && ($0.dueBy.map { $0 > now } ?? false) }.sorted(by: Schedule.byTime)
        let done = model.store.completions.filter { $0.at.day == today }.count, name = model.settings.name.trimmingCharacters(in: .whitespaces)
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Phrases.greeting(now.clock) + (name.isEmpty ? "" : ", \(name)")).font(t, .display).accessibilityAddTraits(.isHeader)
                        Text("\(today.weekday.full), \(today.day) \(monthName(today))").font(t, .item).foregroundStyle(t.muted)
                    }
                    Spacer()
                    IconButton("gearshape", "Settings") { nav.sheet = .settings }
                }.padding(.top, 8)
                if let p = model.store.problem { notice("Your data", p) }
                if off { Button { nav.sheet = .settings } label: { notice("Reminders can't ring", "Notifications are turned off for AURA. Tap to fix it in Settings.") }.buttonStyle(.plain) }
                if t.ring {
                    DayRing(items: Schedule.onDay(all, today), next: next, now: now).padding(.top, 10)
                    HStack(spacing: 10) {
                        tile(done, "done", Theme.sun) { nav.tab = .insights }
                        tile(pending.count, "to go", Theme.sky) { nav.filter = .today; nav.tab = .tasks }
                        tile(events.filter { $0.date == today }.count, "events", Theme.coral) { nav.tab = .calendar }
                    }.padding(.top, 14)
                } else { classic(next, now, done, pending.count) }
                if !late.isEmpty {
                    HStack {
                        Text("\(Phrases.plural(late.count, "task")) from earlier still open").font(t, .body).foregroundStyle(t.danger)
                        Spacer()
                        Button("Reschedule") { nav.say("Suggest a reschedule for my overdue tasks") }.font(t, .section).foregroundStyle(t.light)
                    }.frame(minHeight: 44).padding(.top, 8)
                }
                SectionTitle("To do today", action: pending.count > 5 ? "See all" : pending.isEmpty ? nil : "Plan my day") {
                    if pending.count > 5 { nav.filter = .today; nav.tab = .tasks } else { nav.say("Plan my day") }
                }.padding(.top, 8)
                if pending.isEmpty { Text(done == 0 ? "Nothing on today's list." : "All done for today.").font(t, .body).foregroundStyle(t.muted) }
                ForEach(pending.prefix(5)) { TaskRow(o: $0, now: now, showDate: false) }
                SectionTitle("Appointments", action: "Calendar") { nav.tab = .calendar }.padding(.top, 12)
                if events.isEmpty { Text("No appointments in the next 7 days.").font(t, .body).foregroundStyle(t.muted) }
                ForEach(events.prefix(4)) { o in
                    Button { nav.open(o) } label: {
                        HStack(spacing: 14) {
                            Capsule().fill(t.ring ? Theme.coral : t.deep).frame(width: 4, height: 34)
                            VStack(alignment: .leading, spacing: 2) { Text(o.task.title).font(t, .item).lineLimit(1); Text(Phrases.when(o, today).capitalizedFirst).font(t, .small).foregroundStyle(t.muted) }
                            Spacer()
                        }.padding(14).background(t.raised, in: .rect(cornerRadius: 14))
                    }.buttonStyle(.plain).padding(.vertical, 4)
                }
            }.padding(.horizontal, 20).padding(.bottom, 16)
        }.scrollIndicators(.hidden)
    }

    private func monthName(_ d: Day) -> String { Calendar(identifier: .gregorian).monthSymbols[d.month - 1] }
    private func notice(_ a: String, _ b: String) -> some View { VStack(alignment: .leading, spacing: 4) { Text(a).font(t, .section).foregroundStyle(t.danger); Text(b).font(t, .body).foregroundStyle(t.muted) }.panel(t).padding(.top, 14) }
    private func tile(_ n: Int, _ label: String, _ c: Color, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            VStack(alignment: .leading) { Text("\(n)").font(t, .display); Text(label).font(t, .body) }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 10).foregroundStyle(t.ground).background(c, in: .rect(cornerRadius: 20))
        }.buttonStyle(.plain).accessibilityElement(children: .combine)
    }
    @ViewBuilder private func classic(_ next: Occurrence?, _ now: Moment, _ done: Int, _ left: Int) -> some View {
        Button { if let next { nav.open(next) } } label: {
            VStack(alignment: .leading, spacing: 4) {
                if let next {
                    Text("Next, in").font(t, .body).foregroundStyle(t.muted)
                    Text(Phrases.countdown(now, (next.start ?? next.deadline)!)).font(t, .huge).monospacedDigit().foregroundStyle(t.light)
                    Text(next.task.title).font(t, .title).lineLimit(2); Text(Phrases.when(next, now.day).capitalizedFirst).font(t, .body).foregroundStyle(t.muted)
                } else { Text("Nothing timed ahead").font(t, .title); Text("Say \"Remind me to call home at 8 PM\" and it will count down here.").font(t, .body).foregroundStyle(t.muted) }
            }.multilineTextAlignment(.leading).panel(t)
        }.buttonStyle(.plain).padding(.top, 22)
        HStack(spacing: 20) { ForEach([(done, "done today"), (left, "to go")], id: \.1) { n, l in HStack(alignment: .firstTextBaseline, spacing: 6) { Text("\(n)").font(t, .display); Text(l).font(t, .body).foregroundStyle(t.muted) } } }.padding(.top, 20)
        GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(t.higher); Capsule().fill(t.brush).frame(width: done + left == 0 ? 0 : g.size.width * CGFloat(done) / CGFloat(done + left)) } }.frame(height: 6).padding(.top, 10).accessibilityHidden(true)
    }
}

/// The day as a 24-hour ring with noon at the top. Tap an arc to open it.
struct DayRing: View {
    let items: [Occurrence], next: Occurrence?, now: Moment
    @Environment(\.theme) private var t
    @Environment(Nav.self) private var nav
    @Environment(\.accessibilityReduceMotion) private var still
    private struct Arc { let o: Occurrence, from: Double, to: Double }

    private var arcs: [Arc] {
        items.compactMap { o in
            guard let c = (o.start ?? o.deadline)?.clock else { return nil }
            // Short items still get an arc big enough to see and tap.
            return Arc(o: o, from: Double(c.minuteOfDay), to: min(1440, Double(c.minuteOfDay + max(40, o.start != nil ? o.task.durationMinutes ?? 45 : 0))))
        }
    }

    var body: some View {
        let arcs = arcs
        VStack(spacing: 4) {
            Text("12 PM").font(t, .tiny).foregroundStyle(t.muted)
            GeometryReader { g in
                let size = g.size.width
                ZStack {
                    TimelineView(.animation(minimumInterval: 1 / 20, paused: still)) { ctx in
                        Canvas { c, s in draw(&c, s, arcs, still ? 1 : 1 + 0.15 * sin(ctx.date.timeIntervalSinceReferenceDate * 2.2)) }
                    }
                    .accessibilityElement().accessibilityLabel(arcs.isEmpty ? "Nothing has a time today" : "Today: " + arcs.map { "\($0.o.task.title) at \(Phrases.time(($0.o.start ?? $0.o.deadline)!.clock))" }.joined(separator: ", "))
                    .onTapGesture { p in
                        let x = p.x - size / 2, y = p.y - size / 2
                        guard hypot(x, y) > size * 0.34 else { return }
                        let at = (atan2(x, -y) / (2 * .pi) * 1440 + 720 + 1440).truncatingRemainder(dividingBy: 1440)
                        if let a = arcs.filter({ at >= $0.from - 25 && at <= $0.to + 25 }).min(by: { abs(($0.from + $0.to) / 2 - at) < abs(($1.from + $1.to) / 2 - at) }) { nav.open(a.o) }
                    }
                    Button { if let next { nav.open(next) } } label: {
                        VStack(spacing: 2) {
                            if let next {
                                Text("Next, in").font(t, .body).foregroundStyle(t.muted)
                                Text(Phrases.countdown(now, (next.start ?? next.deadline)!)).font(t, .huge).monospacedDigit().foregroundStyle(Theme.sun).lineLimit(1).minimumScaleFactor(0.6)
                                Text(next.task.title).font(t, .section).lineLimit(2); Text(Phrases.when(next, now.day).capitalizedFirst).font(t, .small).foregroundStyle(t.muted)
                            } else { Text("Clear ahead").font(t, .title).foregroundStyle(Theme.sun); Text("Tell me what's next").font(t, .body).foregroundStyle(t.muted) }
                        }.multilineTextAlignment(.center).frame(width: size * 0.56, height: size * 0.56).contentShape(.circle)
                    }.buttonStyle(.plain)
                }
            }.aspectRatio(1, contentMode: .fit).frame(maxWidth: 330)
            Text("12 AM").font(t, .tiny).foregroundStyle(t.muted)
        }.frame(maxWidth: .infinity)
    }

    private func draw(_ c: inout GraphicsContext, _ s: CGSize, _ arcs: [Arc], _ pulse: Double) {
        let track = 30.0, bar = 18.0, mid = CGPoint(x: s.width / 2, y: s.height / 2), r = s.width / 2 - track / 2
        func angle(_ m: Double) -> Double { (m - 720) / 1440 * 2 * .pi }
        func point(_ m: Double, _ d: Double) -> CGPoint { CGPoint(x: mid.x + d * sin(angle(m)), y: mid.y - d * cos(angle(m))) }
        func line(_ a: CGPoint, _ b: CGPoint, _ col: Color, _ w: Double) { var p = Path(); p.move(to: a); p.addLine(to: b); c.stroke(p, with: .color(col), style: .init(lineWidth: w, lineCap: .round)) }
        c.stroke(Path(ellipseIn: CGRect(x: mid.x - r, y: mid.y - r, width: r * 2, height: r * 2)), with: .color(t.raised), lineWidth: track)
        for h in 0..<24 { let long = h % 6 == 0; line(point(Double(h) * 60, r - track / 2 - 10), point(Double(h) * 60, r - track / 2 - (long ? 19 : 15)), long ? t.muted : Theme.tick, 2) }
        // Round ends stick out by half the bar, so each arc is drawn that much shorter.
        let cap = bar / 2 / r * 1440 / (2 * .pi), minute = Double(now.clock.minuteOfDay)
        func isNext(_ a: Arc) -> Bool { a.o.id == next?.id }
        for a in arcs.filter({ !isNext($0) }) + arcs.filter(isNext) {
            let col = Schedule.isDone(a.o) || a.to < minute ? Theme.past : isNext(a) ? Theme.sun : a.o.task.isEvent ? Theme.coral : Theme.sky
            let from = a.from + cap, to = max(from + 1, a.to - cap)
            var p = Path(); p.addArc(center: mid, radius: r, startAngle: .radians(angle(from) - .pi / 2), endAngle: .radians(angle(to) - .pi / 2), clockwise: false)
            c.stroke(p, with: .color(col), style: .init(lineWidth: bar, lineCap: .round))
        }
        line(point(minute, r - track * 0.75), point(minute, r + track * 0.5), t.text, 3)
        let q = point(minute, r), k = 9 * pulse
        c.fill(Path(ellipseIn: CGRect(x: q.x - k, y: q.y - k, width: k * 2, height: k * 2)), with: .color(t.text))
    }
}
