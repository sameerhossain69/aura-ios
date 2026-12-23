import AuraCore
import SwiftUI

struct ScreenTitle<Trailing: View>: View {
    let text: String
    var back: (() -> Void)?
    @ViewBuilder var trailing: Trailing
    @Environment(\.theme) private var t
    init(_ text: String, back: (() -> Void)? = nil, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) { self.text = text; self.back = back; self.trailing = trailing() }
    var body: some View {
        HStack(spacing: 4) {
            if let back { IconButton("chevron.left", "Back", back) }
            Text(text).font(t, .display).accessibilityAddTraits(.isHeader)
            Spacer()
            trailing
        }.padding(.leading, back == nil ? 20 : 6).padding(.trailing, 10).frame(minHeight: 52)
    }
}

struct IconButton: View {
    let icon: String, label: String, action: () -> Void
    init(_ icon: String, _ label: String, _ action: @escaping () -> Void) { self.icon = icon; self.label = label; self.action = action }
    var body: some View { Button(action: action) { Image(systemName: icon).font(.system(size: 19, weight: .medium)).frame(width: 44, height: 44).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(label) }
}

struct SectionTitle: View {
    let text: String
    var action: String?
    var run: () -> Void = {}
    @Environment(\.theme) private var t
    init(_ text: String, action: String? = nil, run: @escaping () -> Void = {}) { self.text = text; self.action = action; self.run = run }
    var body: some View {
        HStack {
            Text(text).font(t, .section).accessibilityAddTraits(.isHeader)
            Spacer()
            if let action { Button(action, action: run).font(t, .section).foregroundStyle(t.light) }
        }.frame(minHeight: 44)
    }
}

struct Pill: View {
    let text: String, on: Bool, action: () -> Void
    @Environment(\.theme) private var t
    init(_ text: String, _ on: Bool, _ action: @escaping () -> Void) { self.text = text; self.on = on; self.action = action }
    var body: some View {
        Button(action: action) {
            Text(text).font(t, .body).padding(.horizontal, 14).frame(minHeight: 36).foregroundStyle(on ? t.ground : t.text)
                .background(on ? t.light : .clear, in: .capsule).overlay(Capsule().strokeBorder(on ? .clear : t.muted.opacity(0.6)))
        }.buttonStyle(.plain).padding(.vertical, 4).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Wraps its children onto as many lines as they need.
struct Flow: Layout {
    var gap: CGFloat = 8
    func sizeThatFits(proposal p: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { place(p.width ?? .infinity, subviews).0 }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, o) in zip(subviews, place(b.width, subviews).1) { v.place(at: CGPoint(x: b.minX + o.x, y: b.minY + o.y), proposal: ProposedViewSize(width: b.width, height: nil)) }
    }
    private func place(_ width: CGFloat, _ views: Subviews) -> (CGSize, [CGPoint]) {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, w: CGFloat = 0, out: [CGPoint] = []
        for v in views {
            let s = v.sizeThatFits(ProposedViewSize(width: width.isFinite ? width : nil, height: nil))
            if x > 0, x + s.width > width { x = 0; y += row; row = 0 }
            out.append(CGPoint(x: x, y: y)); x += s.width + gap; row = max(row, s.height); w = max(w, x - gap)
        }
        return (CGSize(width: w, height: y + row), out)
    }
}

/// One line in any list: tick, title, details.
struct TaskRow: View {
    let o: Occurrence, now: Moment
    var showDate = true
    @Environment(\.theme) private var t
    @Environment(Model.self) private var model
    @Environment(Nav.self) private var nav
    var body: some View {
        let done = Schedule.isDone(o), late = Schedule.isOverdue(o, now), task = o.task
        HStack(spacing: 4) {
            if task.isFromCalendar { Image(systemName: "calendar").foregroundStyle(t.deep).frame(width: 44, height: 44).accessibilityHidden(true) }
            else {
                Button { withAnimation(.snappy) { done ? model.store.undo(task.id) : model.store.complete(o) } } label: {
                    ZStack {
                        Circle().fill(done ? t.deep : .clear)
                        Circle().strokeBorder(done ? t.deep : task.priority.color, lineWidth: 2)
                        if done { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(t.ground) }
                    }.frame(width: 22, height: 22).frame(width: 44, height: 44).contentShape(.rect)
                }.buttonStyle(.plain).accessibilityLabel(done ? "Mark \(task.title) as not done" : "Mark \(task.title) as done")
            }
            Button { nav.open(o) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(task.title).font(t, .item).strikethrough(done).foregroundStyle(done ? t.muted : t.text).lineLimit(2)
                    let bits = details(late)
                    if !bits.isEmpty { HStack(spacing: 6) { Text(bits.joined(separator: ", ")).lineLimit(1); if task.recurrence != nil { Image(systemName: "repeat").accessibilityLabel("Repeats") } }.font(t, .small).foregroundStyle(late ? t.danger : t.muted) }
                }.frame(maxWidth: .infinity, minHeight: 56, alignment: .leading).contentShape(.rect)
            }.buttonStyle(.plain)
        }
    }
    private func details(_ late: Bool) -> [String] {
        var b: [String] = late ? ["Overdue"] : []
        if showDate { b.append(Phrases.when(o, now.day).capitalizedFirst) } else if let s = o.start { b.append(Phrases.time(s.clock)) } else if let d = o.deadline { b.append("Due \(Phrases.time(d.clock))") }
        if o.task.category != "General" { b.append(o.task.category) }
        if o.task.priority >= .high { b.append(o.task.priority.label) }
        return b
    }
}

struct MicOrb: View {
    var size: CGFloat = 64
    let action: () -> Void
    @Environment(\.theme) private var t
    @Environment(Model.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var breath = false
    var body: some View {
        let v = model.voice, r = t.round(size)
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: r).fill(t.deep.opacity(0.24)).scaleEffect(v.listening ? 1.12 + v.level * 0.35 : breath ? 1.07 : 1)
                RoundedRectangle(cornerRadius: r * 0.9).fill(t.brush).padding(size * 0.06)
                Image(systemName: v.listening ? "stop.fill" : "mic.fill").font(.system(size: size * 0.36)).foregroundStyle(t.ground)
            }.frame(width: size, height: size).frame(width: size * 1.2, height: size * 1.2)
        }.buttonStyle(.plain).accessibilityLabel(v.listening ? "Stop listening" : "Talk to AURA")
            .animation(.easeOut(duration: 0.12), value: v.level)
            .onAppear { if !still { withAnimation(.easeInOut(duration: 2.2).repeatForever()) { breath = true } } }
    }
}

/// Add button, text box and microphone.
struct AskBar: View {
    var showAdd = false
    @State private var text = ""
    @Environment(\.theme) private var t
    @Environment(Model.self) private var model
    @Environment(Nav.self) private var nav
    var body: some View {
        HStack(spacing: 8) {
            if showAdd { IconButton("plus", "Add a task") { nav.sheet = .new(nil) }.background(t.raised, in: .rect(cornerRadius: t.round(44))) }
            HStack(spacing: 0) {
                TextField("", text: $text, prompt: Text("Ask or tell AURA").foregroundStyle(t.muted), axis: .vertical).lineLimit(1...4).font(t, .item).submitLabel(.send)
                    .onChange(of: text) { _, v in if v.hasSuffix("\n") { text = String(v.dropLast()); send() } }.onSubmit(send).padding(.vertical, 14).accessibilityIdentifier("ask")
                if !text.isEmpty { IconButton("paperplane.fill", "Send", send).foregroundStyle(t.light) }
            }.padding(.leading, 18).padding(.trailing, text.isEmpty ? 18 : 2).background(t.raised, in: .rect(cornerRadius: 24)).overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(t.line))
            MicOrb { model.voice.listening ? model.voice.finish() : nav.talk() }
        }.padding(.horizontal, 12).padding(.vertical, 4)
    }
    private func send() { let s = text; text = ""; if !s.trimmingCharacters(in: .whitespaces).isEmpty { model.voice.stopAll(); nav.say(s) } }
}

struct BigButton: ButtonStyle {
    var filled = true
    @Environment(\.theme) private var t
    @Environment(\.isEnabled) private var on
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(t, .section).padding(.horizontal, 20).frame(minHeight: 44).foregroundStyle(filled ? t.ground : t.light)
            .background(filled ? t.light : .clear, in: .capsule).overlay(Capsule().strokeBorder(filled ? .clear : t.muted.opacity(0.6))).opacity(on ? c.isPressed ? 0.7 : 1 : 0.4)
    }
}

struct Empty: View {
    let title: String, text: String
    @Environment(\.theme) private var t
    var body: some View { VStack(alignment: .leading, spacing: 6) { Text(title).font(t, .title); Text(text).font(t, .body).foregroundStyle(t.muted) }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 24) }
}
