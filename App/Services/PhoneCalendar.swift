import AuraCore
import EventKit

/// Shows events from the calendars already on this iPhone, Google ones included if that account is in iPhone Settings.
/// It only reads. Nothing in those calendars is changed from here.
@MainActor @Observable
final class PhoneCalendar {
    private(set) var found: [AuraTask] = []
    private(set) var problem: String?
    @ObservationIgnored private let kit = EKEventStore()
    @ObservationIgnored private let settings: Settings

    init(settings: Settings) {
        self.settings = settings
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: kit, queue: .main) { [weak self] _ in Task { @MainActor in self?.reload() } }
        reload()
    }

    func turnOn() async {
        let ok = (try? await kit.requestFullAccessToEvents()) ?? false
        settings.showCalendar = ok
        problem = ok ? nil : "AURA isn't allowed to see your calendars. You can change that in iPhone Settings > Apps > AURA."
        reload()
    }
    func turnOff() { settings.showCalendar = false; found = [] }

    func reload() {
        guard settings.showCalendar, EKEventStore.authorizationStatus(for: .event) == .fullAccess else { found = []; return }
        let from = Calendar.current.startOfDay(for: .now).addingTimeInterval(-7 * 86400)
        found = kit.events(matching: kit.predicateForEvents(withStart: from, end: from.addingTimeInterval(100 * 86400), calendars: nil)).compactMap { e in
            guard e.status != .canceled, let s = e.startDate, let end = e.endDate else { return nil }
            if e.attendees?.contains(where: { $0.isCurrentUser && $0.participantStatus == .declined }) == true { return nil }
            let m = Moment(s), mins = Int(end.timeIntervalSince(s) / 60)
            return AuraTask(id: "cal:\(e.calendarItemExternalIdentifier ?? e.calendarItemIdentifier)@\(m)", title: e.title?.isEmpty == false ? e.title : "Untitled event", details: e.location ?? "", date: m.day, startTime: e.isAllDay ? nil : m.clock,
                            durationMinutes: mins > 0 && !(e.isAllDay && mins <= 1440) ? mins : nil, category: e.calendar?.title ?? "Calendar", isEvent: true)
        }
    }

    /// AURA on Android puts its own items in Google Calendar under a known id. Those are already in the list as tasks.
    func events(hiding tasks: [AuraTask]) -> [AuraTask] {
        guard !found.isEmpty else { return [] }
        let own = tasks.map { "aura" + $0.id.replacingOccurrences(of: "-", with: "") }
        return found.filter { e in !e.id.contains("cal:aura") || !own.contains { e.id.contains($0) } }
    }
}

extension AuraTask { var isFromCalendar: Bool { id.hasPrefix("cal:") } }
