import AppKit
import EventKit
import Observation
import os

nonisolated enum CalendarAccess: Equatable, Sendable {
    case notAsked, allowed, denied
}

/// Where the events come from: macOS in the app, a fixed list in the tests.
nonisolated protocol CalendarSource: Sendable {
    func access() async -> CalendarAccess
    func requestAccess() async
    func events(in interval: DateInterval) async -> [CalendarEvent]
}

/// Reads the calendars in the Calendar app, which include any Google or Exchange account added to macOS.
/// macOS has no read-only permission for events, so this asks for full access and only ever reads.
actor SystemCalendar: CalendarSource {
    private lazy var store = EKEventStore()

    func access() -> CalendarAccess {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .allowed
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    func requestAccess() async {
        await withCheckedContinuation { continuation in
            store.requestFullAccessToEvents { _, _ in continuation.resume() }
        }
        // A store made before access was given does not see the calendars.
        store.reset()
    }

    func events(in interval: DateInterval) -> [CalendarEvent] {
        let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: nil)
        return store.events(matching: predicate).compactMap(Self.copy)
    }

    private static func copy(_ event: EKEvent) -> CalendarEvent? {
        guard event.status != .canceled, let start = event.startDate, let end = event.endDate else { return nil }
        let myReply = event.attendees?.first(where: \.isCurrentUser)?.participantStatus
        guard myReply != .declined else { return nil }

        let title = event.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let location = event.location?.split(whereSeparator: \.isNewline).first.map(String.init)
        return CalendarEvent(
            // Every occurrence of a repeating event has the same identifier.
            id: "\(event.eventIdentifier ?? title) \(start.timeIntervalSinceReferenceDate)",
            title: title.isEmpty ? "No title" : title,
            start: start,
            end: max(start, end),
            isAllDay: event.isAllDay,
            location: location,
            tint: tint(of: event.calendar)
        )
    }

    private static func tint(of calendar: EKCalendar?) -> CalendarEvent.Tint {
        guard let color = calendar?.color.usingColorSpace(.sRGB) else {
            return CalendarEvent.Tint(red: 1, green: 1, blue: 1)
        }
        return CalendarEvent.Tint(red: color.redComponent, green: color.greenComponent, blue: color.blueComponent)
    }
}

/// The month and day shown on the calendar page, and the events in them.
@Observable
final class CalendarService {
    static let enabledKey = "showsCalendar"

    private(set) var isEnabled: Bool
    private(set) var access: CalendarAccess = .notAsked
    private(set) var today: Date
    private(set) var selectedDay: Date
    private(set) var month: CalendarMonth
    private(set) var busyDays: Set<Date> = []
    private var events: [CalendarEvent] = []

    @ObservationIgnored let calendar: Calendar
    @ObservationIgnored private let source: any CalendarSource
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var reloadTask: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private let logger = Logger(subsystem: "com.sorin.NotchIsland", category: "Calendar")

    init(
        source: any CalendarSource = SystemCalendar(),
        defaults: UserDefaults = .standard,
        calendar: Calendar = .autoupdatingCurrent,
        now: @escaping () -> Date = { Date() }
    ) {
        self.source = source
        self.defaults = defaults
        self.calendar = calendar
        self.now = now
        let today = calendar.startOfDay(for: now())
        self.today = today
        self.selectedDay = today
        self.month = CalendarMonth(containing: today, calendar: calendar)
        self.isEnabled = defaults.bool(forKey: Self.enabledKey)
    }

    /// Loads the events ahead of time, and again whenever a calendar or the date changes.
    func start() {
        for name in [Notification.Name.EKEventStoreChanged, .NSCalendarDayChanged] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            })
        }
        refresh()
    }

    func stop() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        reloadTask?.cancel()
    }

    /// macOS asks for permission the first time this is turned on.
    func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }
        isEnabled = enabled
        defaults.set(enabled, forKey: Self.enabledKey)
        if enabled {
            requestAccess()
        } else {
            reloadTask?.cancel()
            show(events: [])
        }
    }

    func requestAccess() {
        reloadTask?.cancel()
        reloadTask = Task {
            if await source.access() == .notAsked {
                await source.requestAccess()
            }
            guard !Task.isCancelled else { return }
            await reload()
        }
    }

    func openPrivacySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") else { return }
        NSWorkspace.shared.open(url)
    }

    func openCalendarApp() {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") else { return }
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: - Moving around

    func goToToday() {
        today = calendar.startOfDay(for: now())
        select(today)
    }

    func select(_ day: Date) {
        selectedDay = calendar.startOfDay(for: day)
        showMonth(containing: selectedDay)
    }

    func moveMonth(by value: Int) {
        guard let target = calendar.date(byAdding: .month, value: value, to: month.start) else { return }
        select(calendar.isDate(target, equalTo: today, toGranularity: .month) ? today : target)
    }

    private func showMonth(containing day: Date) {
        guard !month.contains(day, calendar: calendar) else { return }
        month = CalendarMonth(containing: day, calendar: calendar)
        refresh()
    }

    // MARK: - Events

    func interval(of day: Date) -> DateInterval {
        calendar.dateInterval(of: .day, for: day) ?? DateInterval(start: day, duration: 86_400)
    }

    var selectedEvents: [CalendarEvent] {
        let day = interval(of: selectedDay)
        return events.filter { $0.occurs(in: day) }.sorted(by: CalendarEvent.inDisplayOrder)
    }

    var selectedDayTitle: String {
        switch calendar.dateComponents([.day], from: today, to: selectedDay).day {
        case 0: "Today"
        case 1: "Tomorrow"
        case -1: "Yesterday"
        default: selectedDay.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        }
    }

    func refresh() {
        let newToday = calendar.startOfDay(for: now())
        if newToday != today {
            let wasOnToday = selectedDay == today
            today = newToday
            if wasOnToday {
                selectedDay = newToday
                month = CalendarMonth(containing: newToday, calendar: calendar)
            }
        }
        guard isEnabled else { return }
        reloadTask?.cancel()
        reloadTask = Task { await reload() }
    }

    /// For the tests: returns once the events asked for last are shown.
    func waitForEvents() async {
        await reloadTask?.value
    }

    private func reload() async {
        let access = await source.access()
        guard !Task.isCancelled else { return }
        if access != self.access { self.access = access }
        guard access == .allowed else {
            show(events: [])
            return
        }
        let loaded = await source.events(in: month.interval)
        guard !Task.isCancelled else { return }
        logger.debug("Loaded \(loaded.count) events")
        show(events: loaded)
    }

    private func show(events newEvents: [CalendarEvent]) {
        if newEvents != events { events = newEvents }
        busyDays = Set(month.days.filter { day in
            let interval = interval(of: day)
            return newEvents.contains { $0.occurs(in: interval) }
        })
    }
}
