import AppKit
import EventKit

struct PlanEvent: Identifiable, Hashable {
    var id: String
    var title: String
    var start: Date
    var end: Date
    var calendarTitle: String
    var sourceTitle: String

    var duration: TimeInterval { end.timeIntervalSince(start) }
}

struct CalendarInfo: Identifiable, Hashable {
    var id: String
    var title: String
    var source: String
}

/// Reads events from the macOS Calendar database. Google, iCloud, Exchange and Notion Calendar
/// (via its Google sync) all show up there once the account is added in System Settings > Internet Accounts.
final class CalendarService: ObservableObject {
    enum Access { case notDetermined, granted, denied }

    @Published private(set) var access: Access = .notDetermined
    @Published private(set) var calendars: [CalendarInfo] = []
    @Published private(set) var todayEvents: [PlanEvent] = []

    private let store = EKEventStore()
    private var timer: Timer?
    static let selectedKey = "calendarIDs"   // empty = all calendars

    init() {
        refreshAccess()
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            self?.reload()
        }
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in self?.reload() }
        RunLoop.main.add(timer!, forMode: .common)
    }

    private func refreshAccess() {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: access = .granted
        case .notDetermined: access = .notDetermined
        default: access = .denied
        }
        if access == .granted { reload() }
    }

    func requestAccess() {
        NSApp.activate(ignoringOtherApps: true)  // accessory apps need to be active for the prompt to show
        store.requestFullAccessToEvents { [weak self] granted, _ in
            DispatchQueue.main.async {
                self?.access = granted ? .granted : .denied
                if granted { self?.reload() }
            }
        }
    }

    var selectedIDs: Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: Self.selectedKey) ?? [])
    }

    func setCalendar(_ id: String, enabled: Bool) {
        var ids = selectedIDs
        if ids.isEmpty { ids = Set(calendars.map(\.id)) }   // "all" -> explicit list before the first toggle
        if enabled { ids.insert(id) } else { ids.remove(id) }
        UserDefaults.standard.set(Array(ids), forKey: Self.selectedKey)
        reload()
    }

    func isEnabled(_ id: String) -> Bool {
        let ids = selectedIDs
        return ids.isEmpty || ids.contains(id)
    }

    func reload() {
        guard access == .granted else { return }
        calendars = store.calendars(for: .event)
            .map { CalendarInfo(id: $0.calendarIdentifier, title: $0.title, source: $0.source?.title ?? "") }
            .sorted { ($0.source, $0.title) < ($1.source, $1.title) }
        todayEvents = events(on: Date())
    }

    func events(on day: Date) -> [PlanEvent] {
        guard access == .granted else { return [] }
        let cal = Calendar.current
        let start = cal.startOfDay(for: day)
        guard let end = cal.date(byAdding: .day, value: 1, to: start) else { return [] }
        let ids = selectedIDs
        let chosen = store.calendars(for: .event).filter { ids.isEmpty || ids.contains($0.calendarIdentifier) }
        guard !chosen.isEmpty else { return [] }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: chosen)
        return store.events(matching: predicate)
            .filter { !$0.isAllDay && $0.status != .canceled }
            .filter { ev in
                // Skip events the user declined.
                !(ev.attendees ?? []).contains { $0.isCurrentUser && $0.participantStatus == .declined }
            }
            .map { PlanEvent(id: ($0.eventIdentifier ?? UUID().uuidString) + "\($0.startDate.timeIntervalSince1970)",
                             title: $0.title ?? "Untitled", start: $0.startDate, end: $0.endDate,
                             calendarTitle: $0.calendar.title, sourceTitle: $0.calendar.source?.title ?? "")
            }
            .sorted { $0.start < $1.start }
    }

    /// The event happening now, or the next one starting within `lookahead` seconds.
    func upNext(now: Date = Date(), lookahead: TimeInterval = 3600) -> PlanEvent? {
        todayEvents.first { $0.end > now && $0.start <= now.addingTimeInterval(lookahead) }
    }
}

// MARK: - Plan vs. actual

enum Plan {
    /// Which goal an event belongs to: the goal's name or one of its keywords appears in the event title.
    static func goal(for event: PlanEvent, in goals: [Goal]) -> Goal? {
        let title = event.title.lowercased()
        return goals.first { g in
            let terms = ([g.name] + g.keywords).map { $0.lowercased().trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            return terms.contains { title.contains($0) }
        }
    }

    enum Status { case upcoming, inProgress, onPlan, partial, missed, unlinked }

    struct Row: Identifiable {
        var id: String { event.id }
        var event: PlanEvent
        var goal: Goal?
        var onTask: TimeInterval       // on-task time for the linked goal inside the event window
        var tracked: TimeInterval      // any tracked focus time inside the window
        var status: Status
    }

    static func rows(events: [PlanEvent], goals: [Goal], sessions: [SessionRecord], now: Date = Date()) -> [Row] {
        events.map { e in
            let g = goal(for: e, in: goals)
            var on = 0.0, tracked = 0.0
            for s in sessions {
                for seg in s.segments {
                    let overlap = min(seg.end, e.end).timeIntervalSince(max(seg.start, e.start))
                    guard overlap > 0 else { continue }
                    tracked += overlap
                    if let g, s.goalID == g.id, seg.verdict == .onTask { on += overlap }
                }
            }
            let status: Status
            if g == nil { status = .unlinked }
            else if now < e.start { status = .upcoming }
            else if now < e.end { status = .inProgress }
            else {
                let ratio = on / max(e.duration, 1)
                status = ratio >= 0.7 ? .onPlan : (ratio >= 0.3 ? .partial : .missed)
            }
            return Row(event: e, goal: g, onTask: on, tracked: tracked, status: status)
        }
    }

    /// Focus time that wasn't inside any linked event.
    static func unplannedSeconds(rows: [Row], sessions: [SessionRecord], events: [PlanEvent]) -> TimeInterval {
        let linked = rows.filter { $0.goal != nil }.map(\.event)
        var total = 0.0
        for s in sessions {
            for seg in s.segments where seg.verdict == .onTask {
                var dur = seg.duration
                for e in linked {
                    let o = min(seg.end, e.end).timeIntervalSince(max(seg.start, e.start))
                    if o > 0 { dur -= o }
                }
                total += max(0, dur)
            }
        }
        return total
    }
}
