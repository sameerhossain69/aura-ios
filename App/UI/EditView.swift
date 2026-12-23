import AuraCore
import SwiftUI

extension Day {
    /// The pickers work in the phone's calendar.
    var picker: Date { Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? .now }
    init(picker d: Date) { let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: d); self = Day(c.year!, c.month!, c.day!) ?? Moment.now().day }
}
extension Clock {
    var picker: Date { Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: .now) ?? .now }
    init(picker d: Date) { let c = Calendar.current.dateComponents([.hour, .minute], from: d); self.init(c.hour ?? 0, c.minute ?? 0) }
}

struct EditView: View {
    let original: AuraTask
    var isNew = false
    @State private var x: AuraTask
    @State private var ask: Ask?
    @State private var number = ""
    @State private var unit = 1
    @Environment(\.theme) private var t
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    private enum Ask { case discard, delete, lead, length, category }

    init(original: AuraTask, isNew: Bool = false) { self.original = original; self.isNew = isNew; _x = State(initialValue: original) }

    private var early: Bool { if let d = x.deadline, let a = x.date, let s = x.startTime { return d < a.at(s) }; return false }
    private var problem: String? {
        if x.title.trimmingCharacters(in: .whitespaces).isEmpty { return "Give it a name to save." }
        if early { return "The deadline is before the start time." }
        if x.recurrence != nil, x.date == nil, x.deadline == nil { return "A repeating item needs a date." }
        return x.isEvent && x.date == nil ? "An appointment needs a date." : nil
    }

    var body: some View {
        let today = Moment.now().day
        VStack(spacing: 0) {
            ScreenTitle(isNew ? "New item" : "Edit", back: { if x != original { ask = .discard } else { dismiss() } }) { if !isNew { IconButton("trash", "Delete") { ask = .delete } } }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 8) { Pill("Task", !x.isEvent) { x.isEvent = false }; Pill("Appointment", x.isEvent) { x.isEvent = true; if x.reminders.isEmpty { x.reminders = model.settings.eventReminders } } }
                    TextField("", text: $x.title, prompt: Text("Name").foregroundStyle(t.muted), axis: .vertical).font(t, .title).lineLimit(1...3).padding(14).background(t.raised, in: .rect(cornerRadius: 14)).padding(.top, 8).accessibilityIdentifier("name")

                    SectionTitle("When").padding(.top, 14)
                    row("Date", x.date != nil, { x.date = today }, { x.date = nil; x.startTime = nil; x.durationMinutes = nil }) { DatePicker("Date", selection: Binding { (x.date ?? today).picker } set: { x.date = Day(picker: $0) }, displayedComponents: .date) }
                    row("Start time", x.startTime != nil, { start(Clock(9, 0)) }, { x.startTime = nil; x.durationMinutes = nil }) { DatePicker("Start time", selection: Binding { (x.startTime ?? Clock(9, 0)).picker } set: { start(Clock(picker: $0)) }, displayedComponents: .hourAndMinute) }
                    row("Deadline", x.deadline != nil, { due((x.date ?? today).at(17, 0)) }, { x.deadline = nil }) {
                        DatePicker("Deadline", selection: Binding { let d = x.deadline ?? today.at(17, 0); return Calendar.current.date(bySettingHour: d.clock.hour, minute: d.clock.minute, second: 0, of: d.day.picker) ?? .now } set: { due(Day(picker: $0).at(Clock(picker: $0))) })
                    }
                    if x.startTime != nil {
                        Text("Length").font(t, .item).padding(.top, 12)
                        Flow { ForEach((([15, 30, 60, 90, 120] + [x.durationMinutes].compactMap { $0 }).uniqued()).sorted(), id: \.self) { m in Pill(length(m), x.durationMinutes == m) { x.durationMinutes = x.durationMinutes == m ? nil : m } }; Pill("Other", false) { open(.length) } }
                    }

                    SectionTitle("Remind me").padding(.top, 12)
                    Text(x.startTime != nil ? "Counted back from the start time." : x.deadline != nil ? "Counted back from the deadline." : x.date != nil ? "With no time set, these count back from 9 AM." : "Set a date first, and reminders will count back from it.").font(t, .small).foregroundStyle(t.muted)
                    if x.reminders.isEmpty { Text("No reminder is set, so this item won't ring.").font(t, .small).foregroundStyle(t.danger) }
                    Flow { ForEach(([0, 5, 10, 15, 30, 60, 1440] + x.reminders).uniqued().sorted(), id: \.self) { m in Pill(Phrases.lead(m), x.reminders.contains(m)) { x.reminders = x.reminders.contains(m) ? x.reminders.filter { $0 != m } : (x.reminders + [m]).sorted() } }; Pill("Custom", false) { open(.lead) } }

                    SectionTitle("Repeat").padding(.top, 12)
                    repeats
                    SectionTitle("Priority").padding(.top, 12)
                    Flow { ForEach(Priority.allCases, id: \.self) { p in Pill(p.label, x.priority == p) { x.priority = p } } }
                    SectionTitle("Category").padding(.top, 12)
                    Flow { ForEach((defaultCategories + [x.category]).uniqued(), id: \.self) { c in Pill(c, x.category == c) { x.category = c } }; Pill("New", false) { open(.category) } }
                    box("Description", $x.details); box("Notes", $x.notes)
                }.padding(.horizontal, 20).padding(.bottom, 24)
            }.scrollDismissesKeyboard(.interactively)
            VStack(alignment: .leading, spacing: 6) {
                if let problem, x != original { Text(problem).font(t, .small).foregroundStyle(early ? t.danger : t.muted) }
                Button { x.title = x.title.trimmingCharacters(in: .whitespacesAndNewlines); model.store.save(x); dismiss() } label: { Text("Save").frame(maxWidth: .infinity) }.buttonStyle(BigButton()).disabled(problem != nil || (x == original && !isNew))
            }.padding(.horizontal, 20).padding(.vertical, 10)
        }
        .background(t.ground.ignoresSafeArea())
        .alert("Discard your changes?", isPresented: on(.discard)) { Button("Discard", role: .destructive) { dismiss() }; Button("Keep editing", role: .cancel) {} } message: { Text("What you entered here won't be saved.") }
        .alert("Delete \"\(original.title)\"?", isPresented: on(.delete)) { Button("Delete", role: .destructive) { model.store.delete(original); dismiss() }; Button("Cancel", role: .cancel) {} } message: { Text((original.recurrence != nil ? "This deletes the whole repeating series." : "This can't be undone.") + (model.sync.signedIn ? " It disappears from your other phones too." : "")) }
        .alert("New category", isPresented: on(.category)) { TextField("Name", text: $number); Button("Use it") { let s = number.trimmingCharacters(in: .whitespaces); if !s.isEmpty { x.category = String(s.prefix(30)) } }; Button("Cancel", role: .cancel) {} }
        .sheet(isPresented: Binding { ask == .lead || ask == .length } set: { if !$0 { ask = nil } }) { amount }
    }

    private func on(_ a: Ask) -> Binding<Bool> { Binding { ask == a } set: { if !$0, ask == a { ask = nil } } }
    private func open(_ a: Ask) { number = ""; unit = 1; ask = a }
    private func start(_ c: Clock) {
        if x.startTime == nil, x.reminders.isEmpty { x.reminders = x.isEvent ? model.settings.eventReminders : defaultReminders(hasStart: true, hasDeadline: false) }
        x.startTime = c; if x.date == nil { x.date = Moment.now().day }
    }
    private func due(_ m: Moment) { if x.deadline == nil, x.startTime == nil, x.reminders.isEmpty { x.reminders = defaultReminders(hasStart: false, hasDeadline: true) }; x.deadline = m }
    private func length(_ m: Int) -> String { m < 60 ? "\(m) min" : m % 1440 == 0 ? Phrases.plural(m / 1440, "day") : m % 60 == 0 ? Phrases.plural(m / 60, "hour") : "\(m / 60) h \(m % 60) min" }

    private func row<P: View>(_ label: String, _ set: Bool, _ add: @escaping () -> Void, _ clear: @escaping () -> Void, @ViewBuilder picker: () -> P) -> some View {
        HStack {
            Text(label).font(t, .item)
            Spacer()
            if set { picker().labelsHidden(); IconButton("xmark", "Clear \(label.lowercased())", clear).foregroundStyle(t.muted) }
            else { Button("Add", action: add).font(t, .section).foregroundStyle(t.light).frame(minWidth: 44, minHeight: 44).accessibilityLabel("Add \(label.lowercased())") }
        }.frame(minHeight: 54).overlay(alignment: .bottom) { t.line.frame(height: 1) }
    }
    private func box(_ label: String, _ text: Binding<String>) -> some View { TextField("", text: text, prompt: Text(label).foregroundStyle(t.muted), axis: .vertical).font(t, .item).lineLimit(2...8).padding(14).background(t.raised, in: .rect(cornerRadius: 14)).padding(.top, 14).accessibilityLabel(label) }

    @ViewBuilder private var repeats: some View {
        let day = (x.date ?? x.deadline?.day ?? Moment.now().day).weekday, r = x.recurrence
        Flow {
            Pill("Never", r == nil) { x.recurrence = nil }
            ForEach([("Daily", Frequency.daily), ("Weekly", .weekly), ("Monthly", .monthly), ("Yearly", .yearly)], id: \.1) { l, f in Pill(l, r?.frequency == f) { x.recurrence = Recurrence(f, days: f == .weekly ? [day] : []) } }
        }
        if let r {
            if r.frequency == .weekly { Flow { ForEach(Weekday.allCases, id: \.self) { d in Pill(d.short, r.days.contains(d)) { let n = r.days.symmetricDifference([d]); if !n.isEmpty { x.recurrence?.days = n } } } } }
            let unit = [Frequency.daily: "day", .weekly: "week", .monthly: "month", .yearly: "year"][r.frequency]!
            Flow { ForEach([1, 2, 3, 4, r.interval].uniqued().sorted(), id: \.self) { n in Pill(n == 1 ? "Every \(unit)" : "Every \(n) \(unit)s", r.interval == n) { x.recurrence?.interval = n } } }
            Text(r.text + ".").font(t, .small).foregroundStyle(t.muted)
        }
    }

    private var amount: some View {
        let units = ask == .length ? [("minutes", 1), ("hours", 60)] : [("minutes", 1), ("hours", 60), ("days", 1440)], total = Int(number).flatMap { (1...999).contains($0) ? $0 * unit : nil }
        return VStack(alignment: .leading, spacing: 16) {
            Text(ask == .length ? "How long is it?" : "Remind me before").font(t, .title)
            TextField("Number", text: $number).keyboardType(.numberPad).font(t, .title).padding(14).background(t.higher, in: .rect(cornerRadius: 14))
            HStack(spacing: 8) { ForEach(units, id: \.1) { l, u in Pill(l, unit == u) { unit = u } } }
            Button { if let total { if ask == .length { x.durationMinutes = total } else { x.reminders = (x.reminders + [total]).uniqued().sorted() } }; ask = nil } label: { Text("Add").frame(maxWidth: .infinity) }.buttonStyle(BigButton()).disabled(total == nil)
        }.padding(24).foregroundStyle(t.text).presentationDetents([.height(300)]).presentationBackground(t.raised).environment(\.theme, t)
    }
}
