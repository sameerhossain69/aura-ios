import AuraCore
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

struct SettingsView: View {
    @Environment(\.theme) private var t
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var status = UNAuthorizationStatus.notDetermined
    @State private var waiting = 0
    @State private var testing = false
    @State private var export: ExportFile?
    @State private var exporting = false
    @State private var note: String?
    @State private var askWipe = false

    var body: some View {
        @Bindable var s = model.settings
        VStack(spacing: 0) {
            ScreenTitle("Settings", back: { dismiss() })
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    TextField("", text: $s.name, prompt: Text("Your name").foregroundStyle(t.muted)).font(t, .item).padding(14).background(t.raised, in: .rect(cornerRadius: 14)).accessibilityLabel("Your name")
                    SectionTitle("Look").padding(.top, 14)
                    HStack(spacing: 8) { Pill("Day ring", s.ring) { s.ring = true }; Pill("Classic", !s.ring) { s.ring = false } }

                    SectionTitle("Reminders").padding(.top, 14)
                    HStack {
                        VStack(alignment: .leading, spacing: 2) { Text("Notifications").font(t, .item); Text(ok ? "On. \(waiting) lined up on this iPhone." : "Off, so no reminder can appear.").font(t, .small).foregroundStyle(ok ? t.muted : t.danger) }
                        Spacer()
                        if !ok { Button("Fix") { Task { if status == .notDetermined { _ = await model.reminders.ask(); await check() } else if let u = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(u) } } }.font(t, .section).foregroundStyle(t.light) }
                    }.frame(minHeight: 52)
                    Text("iPhone keeps up to 64 waiting reminders for an app. AURA adds the next ones whenever it runs, so open it now and then. A Focus or the silent switch can mute the sound.").font(t, .small).foregroundStyle(t.muted)
                    Button("Test a reminder") { testing = true; Task { await model.reminders.testSoon() } }.buttonStyle(BigButton(filled: false)).padding(.vertical, 10)
                    if testing { Text(ok ? "Lock your iPhone now. A test reminder arrives in 10 seconds." : "Turn on notifications first, or nothing can appear.").font(t, .body).foregroundStyle(ok ? t.light : t.danger) }
                    time("Morning briefing", $s.morning, Clock(7, 30)); time("Evening summary", $s.evening, Clock(21, 0))
                    Text("New appointments remind me").font(t, .item).padding(.top, 12)
                    Flow { ForEach([5, 10, 15, 30, 60, 1440], id: \.self) { m in Pill(Phrases.lead(m), s.eventReminders.contains(m)) { s.eventReminders = s.eventReminders.contains(m) ? s.eventReminders.filter { $0 != m } : (s.eventReminders + [m]).sorted() } } }

                    SectionTitle("Assistant").padding(.top, 14)
                    toggle("Show me before saving", "Clear requests wait for your yes. Moves and deletions always do.", $s.confirmNewItems)
                    toggle("Speak replies", "After you use the microphone.", $s.speakReplies)

                    SectionTitle("iPhone calendars").padding(.top, 14)
                    toggle("Show my calendar events", "Reads the calendars on this iPhone, including Google if that account is in iPhone Settings. AURA doesn't change them.", Binding { s.showCalendar } set: { v in if v { Task { await model.calendar.turnOn() } } else { model.calendar.turnOff() } })
                    if let p = model.calendar.problem { Text(p).font(t, .body).foregroundStyle(t.danger) }

                    SectionTitle("Sync and AI").padding(.top, 14)
                    AccountSection()

                    SectionTitle("Your data").padding(.top, 14)
                    Text(model.sync.signedIn ? "Tasks are stored on this iPhone and on your own backend, so your phones can share them." : "Tasks are stored only on this iPhone.").font(t, .body).foregroundStyle(t.muted)
                    HStack(spacing: 14) {
                        Button("Export") { export = ExportFile(data: model.store.exportJson()); exporting = true }.buttonStyle(BigButton(filled: false))
                        Button("Delete everything") { askWipe = true }.font(t, .section).foregroundStyle(t.danger)
                    }.padding(.vertical, 10)
                    if let note { Text(note).font(t, .small).foregroundStyle(t.muted) }
                }.padding(.horizontal, 20).padding(.bottom, 30)
            }.scrollDismissesKeyboard(.interactively)
        }
        .background(t.ground.ignoresSafeArea())
        .task { await check() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in Task { await check() } }
        .onChange(of: [s.morning, s.evening]) { Task { await model.reminders.refresh(); await check() } }
        .fileExporter(isPresented: $exporting, document: export, contentType: .json, defaultFilename: "aura-export-\(Moment.now().day)") { r in if case .success = r { note = "Exported." } else { note = "The file couldn't be written. Try another folder." } }
        .alert("Delete everything?", isPresented: $askWipe) { Button("Delete everything", role: .destructive) { model.deleteEverything(); dismiss() }; Button("Cancel", role: .cancel) {} } message: { Text("All tasks, history, chats and settings leave this iPhone for good. Your calendars" + (model.sync.signedIn ? ", your backend and your other phones" : "") + " aren't touched.") }
    }

    private var ok: Bool { [.authorized, .provisional, .ephemeral].contains(status) }
    private func check() async { status = await model.reminders.allowed(); waiting = await model.reminders.waitingCount() }
    private func toggle(_ a: String, _ b: String, _ v: Binding<Bool>) -> some View { Toggle(isOn: v) { VStack(alignment: .leading, spacing: 2) { Text(a).font(t, .item); Text(b).font(t, .small).foregroundStyle(t.muted) } }.tint(t.ring ? Theme.sky : t.deep).padding(.vertical, 8) }
    private func time(_ label: String, _ v: Binding<Clock?>, _ standard: Clock) -> some View {
        HStack {
            Text(label).font(t, .item)
            Spacer()
            if let c = v.wrappedValue { DatePicker(label, selection: Binding { c.picker } set: { v.wrappedValue = Clock(picker: $0) }, displayedComponents: .hourAndMinute).labelsHidden(); IconButton("xmark", "Turn off \(label.lowercased())") { v.wrappedValue = nil }.foregroundStyle(t.muted) }
            else { Button("Turn on") { v.wrappedValue = standard }.font(t, .section).foregroundStyle(t.light) }
        }.frame(minHeight: 52)
    }
}

struct ExportFile: FileDocument {
    static let readableContentTypes = [UTType.json]
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration c: ReadConfiguration) throws { data = c.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

/// Signing in, linking phones, and what sync is doing.
private struct AccountSection: View {
    @Environment(\.theme) private var t
    @Environment(Model.self) private var model
    @State private var way = "Link"
    @State private var server = ""
    @State private var secret = ""
    @State private var busy = false
    @State private var problem: String?
    @State private var recovery: String?
    @State private var code: String?
    @State private var devices: [CloudSync.Device] = []
    @State private var deleting = false

    var body: some View {
        let sync = model.sync
        VStack(alignment: .leading, spacing: 10) {
            if let recovery {
                Text("Write down your recovery key").font(t, .section)
                Text(recovery).font(.system(.title3, design: .monospaced)).textSelection(.enabled)
                Text("It's the only way back in if you lose every linked phone. It won't be shown again.").font(t, .body).foregroundStyle(t.muted)
                Button("I've written it down") { self.recovery = nil }.buttonStyle(BigButton())
            } else if sync.signedIn {
                Text(sync.running ? "Syncing" : sync.last.map { "In sync. Last checked at \(Phrases.time(Moment($0).clock))." } ?? "Linked.").font(t, .body).foregroundStyle(t.muted)
                HStack(spacing: 10) { Button("Sync now") { Task { await sync.sync() } }.disabled(sync.running); Button("Link another phone") { run { code = try await sync.linkCode() } } }.buttonStyle(BigButton(filled: false))
                if let code { Text(code).font(.system(.largeTitle, design: .monospaced)).foregroundStyle(t.light).textSelection(.enabled); Text("Type this on the other phone within 10 minutes. It works once.").font(t, .body).foregroundStyle(t.muted) }
                ForEach(devices) { d in
                    HStack { Text(d.name + (d.current ? " (this one)" : "")).font(t, .item); Spacer(); if !d.current { Button("Sign out") { run { try await sync.remove(d); devices = try await sync.devices() } }.font(t, .section).foregroundStyle(t.danger) } }.frame(minHeight: 40)
                }
                Button("Sign out of this iPhone") { Task { await sync.signOut() } }.font(t, .section).foregroundStyle(t.danger).frame(minHeight: 44)
                Button("Delete the shared account") { deleting = true }.font(t, .section).foregroundStyle(t.danger).frame(minHeight: 44)
                    .confirmationDialog("Delete the shared account?", isPresented: $deleting, titleVisibility: .visible) {
                        Button("Delete the account", role: .destructive) { run { try await sync.deleteAccount() } }
                    } message: { Text("The copy of your tasks on the backend is deleted for good, and every phone is signed out. Each phone keeps its own tasks.") }
            } else {
                Text("Optional. Link this iPhone to your AURA backend to share tasks with your Android phone and to ask free-form questions.").font(t, .body).foregroundStyle(t.muted)
                Flow { ForEach(["Link", "Create", "Recover"], id: \.self) { w in Pill(["Link": "I have a code", "Create": "New account", "Recover": "Recovery key"][w]!, way == w) { way = w; secret = "" } } }
                field("Server address", "aura-backend.you.workers.dev", $server).keyboardType(.URL)
                if way == "Create" { SecureField("", text: $secret, prompt: Text("Backend access token").foregroundStyle(t.muted)).textContentType(.oneTimeCode).font(t, .item).padding(14).background(t.raised, in: .rect(cornerRadius: 14)) }
                else { field(way == "Link" ? "Code from your other phone" : "Recovery key", way == "Link" ? "ABCD-EFGH" : "", $secret).textInputAutocapitalization(.characters) }
                Button(busy ? "Connecting" : "Connect") {
                    run {
                        switch way { case "Create": recovery = try await sync.createAccount(server: server, ownerToken: secret.trimmingCharacters(in: .whitespaces)); case "Recover": try await sync.recover(server: server, key: secret); default: try await sync.link(server: server, code: secret) }
                        secret = ""
                    }
                }.buttonStyle(BigButton()).disabled(busy || server.isEmpty || secret.isEmpty)
            }
            if let p = problem ?? sync.problem { Text(p).font(t, .body).foregroundStyle(t.danger) }
        }
        .onAppear { server = model.settings.server }
        .task(id: sync.signedIn) { if sync.signedIn { devices = (try? await sync.devices()) ?? [] } }
    }
    private func field(_ label: String, _ hint: String, _ v: Binding<String>) -> some View { TextField("", text: v, prompt: Text(hint.isEmpty ? label : "\(label), like \(hint)").foregroundStyle(t.muted)).font(t, .item).autocorrectionDisabled().textInputAutocapitalization(.never).padding(14).background(t.raised, in: .rect(cornerRadius: 14)).accessibilityLabel(label) }
    private func run(_ f: @escaping () async throws -> Void) {
        busy = true; problem = nil
        Task { do { try await f() } catch { problem = (error as? Failure)?.text ?? "I couldn't reach that address. Check it and your connection." }; busy = false }
    }
}
