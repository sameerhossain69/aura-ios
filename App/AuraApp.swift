import AuraCore
import BackgroundTasks
import SwiftData
import SwiftUI

@main
struct AuraApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup { RootView().environment(Model.shared) }
            .onChange(of: phase) { _, now in
                switch now {
                case .active: Model.shared.cameForward()
                case .background: Model.shared.voice.stopAll(); AppDelegate.askForRefresh()
                default: break
                }
            }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    static let refreshId = "com.sameerhossain.aura.refresh"

    func application(_ app: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Must be ready before iOS hands over a tapped notification.
        UNUserNotificationCenter.current().delegate = Model.shared.reminders
        Model.shared.reminders.registerButtons()
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.refreshId, using: .main) { task in
            Self.askForRefresh()
            let work = Task { @MainActor in
                await Model.shared.sync.sync()
                await Model.shared.reminders.refresh()
                task.setTaskCompleted(success: true)
            }
            task.expirationHandler = { work.cancel(); task.setTaskCompleted(success: false) }
        }
        return true
    }

    /// iOS decides when this really runs. It tops up the reminder queue and fetches changes from the other phone.
    static func askForRefresh() {
        let r = BGAppRefreshTaskRequest(identifier: refreshId)
        r.earliestBeginDate = Date(timeIntervalSinceNow: 4 * 3600)
        try? BGTaskScheduler.shared.submit(r)
    }
}

/// The app's parts, wired by hand.
@MainActor @Observable
final class Model {
    static let shared = Model()
    let settings = Settings()
    let store: Store
    let reminders: Reminders
    let voice = Voice()
    let sync: CloudSync
    let calendar: PhoneCalendar
    let chat: Chat

    private init() {
        // UI tests start from an empty app that leaves nothing behind.
        let testing = ProcessInfo.processInfo.arguments.contains("-uitest")
        if testing { settings.reset() }
        store = Store(inMemory: testing)
        calendar = PhoneCalendar(settings: settings)
        reminders = Reminders(store: store, settings: settings)
        sync = CloudSync(store: store, settings: settings)
        chat = Chat(store: store, settings: settings, voice: voice)
        store.onChange = { [weak self] mine in
            guard let self else { return }
            Task { await self.reminders.refresh() }
            if mine { self.sync.soon() }
        }
        if testing { Demo.fill(store, settings) }
    }

    /// AURA's tasks plus what is in the iPhone's calendars.
    var all: [AuraTask] { store.tasks + calendar.events(hiding: store.tasks) }

    func cameForward() {
        calendar.reload()
        Task { await reminders.refresh(); await sync.sync() }
    }

    func deleteEverything() {
        voice.stopAll(); sync.forget(); store.wipe(); chat.reset(); settings.reset()
        settings.asked = true
        Task { await reminders.refresh(); reminders.clearShown() }
    }
}
