import AppKit
import SwiftUI
import Testing
@testable import NotchIslandKit

/// Stands in for macOS, so the tests never open the real calendar.
private actor FakeCalendar: CalendarSource {
    private var state: CalendarAccess
    private let answer: CalendarAccess
    private let all: [CalendarEvent]
    private(set) var questions = 0

    init(_ state: CalendarAccess, answer: CalendarAccess = .allowed, events: [CalendarEvent] = []) {
        self.state = state
        self.answer = answer
        self.all = events
    }

    func access() -> CalendarAccess { state }

    func requestAccess() {
        questions += 1
        state = answer
    }

    func events(in interval: DateInterval) -> [CalendarEvent] {
        all.filter { $0.occurs(in: interval) }
    }
}

/// Keeps settings in memory, so the tests leave no preference files behind.
private nonisolated final class MemoryDefaults: UserDefaults, @unchecked Sendable {
    private var values: [String: Bool] = [:]

    override func bool(forKey key: String) -> Bool { values[key] ?? false }
    override func set(_ value: Bool, forKey key: String) { values[key] = value }
}

@Suite struct CalendarTests {
    private func calendar(firstWeekday: Int = 2) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Bucharest")!
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar().date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func event(_ title: String, _ start: Date, _ end: Date, allDay: Bool = false) -> CalendarEvent {
        CalendarEvent(id: title, title: title, start: start, end: end, isAllDay: allDay)
    }

    private func service(_ source: FakeCalendar, defaults: UserDefaults, now: Date) -> CalendarService {
        CalendarService(source: source, defaults: defaults, calendar: calendar(), now: { now })
    }

    // MARK: - Month

    @Test(arguments: [(2, 30, "M"), (1, 29, "S")])
    func monthStartsOnTheFirstDayOfTheWeek(firstWeekday: Int, firstCell: Int, symbol: String) {
        var calendar = calendar(firstWeekday: firstWeekday)
        calendar.locale = Locale(identifier: "en_US")
        // 1 December 2026 is a Tuesday.
        let month = CalendarMonth(containing: date(2026, 12, 28), calendar: calendar)
        #expect(month.days.count == 42)
        #expect(calendar.component(.day, from: month.days[0]) == firstCell)
        #expect(month.contains(date(2026, 12, 1), calendar: calendar))
        #expect(!month.contains(month.days[0], calendar: calendar))
        #expect(CalendarMonth.weekdaySymbols(calendar: calendar).first == symbol)
        #expect(CalendarMonth.weekdaySymbols(calendar: calendar).count == 7)
    }

    @Test(arguments: [(2026, 3), (2026, 10), (2027, 2), (2026, 2)])
    func everyCellIsTheStartOfItsOwnDay(year: Int, month: Int) {
        // March and October hold the days on which the clocks change.
        let calendar = calendar()
        let days = CalendarMonth(containing: date(year, month, 15), calendar: calendar).days
        #expect(Set(days).count == 42)
        #expect(days.allSatisfy { $0 == calendar.startOfDay(for: $0) })
    }

    // MARK: - Events

    @Test func eventsBelongToTheDaysTheyTouch() {
        let day = calendar().dateInterval(of: .day, for: date(2026, 12, 28))!
        #expect(event("in", date(2026, 12, 28, 9), date(2026, 12, 28, 10)).occurs(in: day))
        #expect(event("over midnight", date(2026, 12, 27, 23), date(2026, 12, 28, 1)).occurs(in: day))
        #expect(event("moment", date(2026, 12, 28), date(2026, 12, 28)).occurs(in: day))
        #expect(!event("ends at midnight", date(2026, 12, 27, 22), date(2026, 12, 28)).occurs(in: day))
        #expect(!event("tomorrow", date(2026, 12, 29), date(2026, 12, 29, 1)).occurs(in: day))
    }

    @Test func timesAreCutToTheDay() {
        let day = calendar().dateInterval(of: .day, for: date(2026, 12, 28))!
        let format = Date.FormatStyle(
            date: .omitted, time: .shortened, locale: Locale(identifier: "en_GB"), timeZone: calendar().timeZone
        )
        func text(_ start: Date, _ end: Date, allDay: Bool = false) -> String {
            event("e", start, end, allDay: allDay).timeText(in: day, format: format)
        }
        #expect(text(date(2026, 12, 28, 9), date(2026, 12, 28, 10, 30)) == "9:00 – 10:30")
        #expect(text(date(2026, 12, 28, 9), date(2026, 12, 28, 9)) == "9:00")
        #expect(text(date(2026, 12, 27, 23), date(2026, 12, 28, 1)) == "Until 1:00")
        #expect(text(date(2026, 12, 28, 22), date(2026, 12, 29, 2)) == "From 22:00")
        #expect(text(date(2026, 12, 27, 12), date(2026, 12, 30, 12)) == "All day")
        #expect(text(date(2026, 12, 28), date(2026, 12, 28, 23, 59), allDay: true) == "All day")
    }

    // MARK: - Service

    @Test func isOffUntilTurnedOnAndRemembersIt() async {
        let source = FakeCalendar(.notAsked, events: [event("a", date(2026, 12, 28, 9), date(2026, 12, 28, 10))])
        let defaults = MemoryDefaults()
        let service = service(source, defaults: defaults, now: date(2026, 12, 28, 8))
        service.refresh()
        await service.waitForEvents()
        #expect(!service.isEnabled)
        #expect(service.selectedEvents.isEmpty)
        #expect(await source.questions == 0, "macOS must not ask before the calendar is turned on")

        service.setEnabled(true)
        await service.waitForEvents()
        #expect(await source.questions == 1)
        #expect(service.access == .allowed)
        #expect(service.selectedEvents.map(\.title) == ["a"])
        #expect(service.busyDays == [date(2026, 12, 28)])
        #expect(self.service(source, defaults: defaults, now: date(2026, 12, 28)).isEnabled)

        service.setEnabled(false)
        #expect(service.selectedEvents.isEmpty)
        #expect(service.busyDays.isEmpty)
        #expect(!self.service(source, defaults: defaults, now: date(2026, 12, 28)).isEnabled)
    }

    @Test func refusalIsNotAskedAgain() async {
        let source = FakeCalendar(.notAsked, answer: .denied, events: [event("a", date(2026, 12, 28, 9), date(2026, 12, 28, 10))])
        let service = service(source, defaults: MemoryDefaults(), now: date(2026, 12, 28))
        service.setEnabled(true)
        await service.waitForEvents()
        service.requestAccess()
        await service.waitForEvents()
        #expect(service.access == .denied)
        #expect(await source.questions == 1)
        #expect(service.selectedEvents.isEmpty)
    }

    @Test func movingThroughMonthsLoadsTheirEvents() async {
        let source = FakeCalendar(.allowed, events: [
            event("later", date(2026, 12, 28, 15), date(2026, 12, 28, 16)),
            event("first", date(2026, 12, 28, 9), date(2026, 12, 28, 10)),
            event("whole day", date(2026, 12, 28), date(2026, 12, 28, 23, 59), allDay: true),
            event("new year", date(2027, 2, 1, 9), date(2027, 2, 1, 10)),
        ])
        let service = service(source, defaults: MemoryDefaults(), now: date(2026, 12, 28, 8))
        service.setEnabled(true)
        await service.waitForEvents()
        #expect(service.selectedDayTitle == "Today")
        #expect(service.selectedEvents.map(\.title) == ["whole day", "first", "later"])

        service.select(date(2026, 12, 29))
        #expect(service.selectedDayTitle == "Tomorrow")
        #expect(service.selectedEvents.isEmpty)

        service.moveMonth(by: 2)
        await service.waitForEvents()
        #expect(service.selectedDay == date(2027, 2, 1))
        #expect(service.selectedEvents.map(\.title) == ["new year"])

        service.moveMonth(by: -2)
        await service.waitForEvents()
        #expect(service.selectedDay == service.today, "its own month opens on today")
        #expect(service.selectedEvents.count == 3)
    }

    @Test func midnightMovesToday() async {
        var now = date(2026, 12, 31, 23, 59)
        let service = CalendarService(
            source: FakeCalendar(.allowed), defaults: MemoryDefaults(), calendar: calendar(), now: { now }
        )
        now = date(2027, 1, 1)
        service.refresh()
        #expect(service.today == date(2027, 1, 1))
        #expect(service.selectedDay == service.today)
        #expect(service.month.start == date(2027, 1, 1))
    }

    // MARK: - Pages

    @Test func oneSwipeTurnsOnePage() {
        var swipe = PageSwipe()
        #expect(swipe.move(x: -100, y: 0) == nil, "nothing before a swipe begins")
        swipe.begin()
        #expect(swipe.move(x: -30, y: 2) == nil)
        #expect(swipe.move(x: -30, y: 2) == .calendar)
        #expect(swipe.move(x: -300, y: 0) == nil)
        swipe.begin()
        #expect(swipe.move(x: 60, y: 0) == .nowPlaying)
        swipe.begin()
        #expect(swipe.move(x: -45, y: 60) == nil, "scrolling the events is not a swipe")
    }

    private func viewModel(calendarOn: Bool) -> NotchViewModel {
        let defaults = MemoryDefaults()
        defaults.set(calendarOn, forKey: CalendarService.enabledKey)
        let media = NowPlayingService()
        media.setDemo(true)
        let geometry = NotchGeometry(
            frameWidth: 1512, safeTop: 32, leftAuxWidth: 663, rightAuxWidth: 663, menuBarHeight: 33,
            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982)
        )
        let calendar = service(FakeCalendar(.allowed), defaults: defaults, now: date(2026, 12, 28))
        return NotchViewModel(mediaService: media, calendar: calendar, geometry: geometry)
    }

    @Test func calendarPageNeedsTheSetting() {
        let off = viewModel(calendarOn: false)
        off.setHovering(true)
        off.showPage(.calendar)
        #expect(off.page == .nowPlaying)
        off.mediaService.tearDown()
    }

    @Test func islandOpensOnThePlayer() {
        let model = viewModel(calendarOn: true)
        model.setHovering(true)
        let playerHeight = model.currentSize.height
        model.showPage(.calendar)
        #expect(model.page == .calendar)
        #expect(model.currentSize.height > playerHeight)
        #expect(model.currentSize.height <= model.geometry.panelSize.height)

        model.setHovering(false)
        model.setHovering(true)
        #expect(model.page == .nowPlaying)
        model.mediaService.tearDown()
    }

    @Test func swipingBackDoesNotCloseTheIslandUnderThePointer() {
        let model = viewModel(calendarOn: true)
        model.setHovering(true)
        let belowPlayer = CGPoint(x: 756, y: 982 - model.currentSize.height - 30)
        let farBelow = CGPoint(x: 756, y: 400)
        #expect(!model.staysOpen(at: belowPlayer, isOverIsland: false), "only after a move back from the calendar")

        model.showPage(.calendar)
        model.showPage(.nowPlaying)
        #expect(model.staysOpen(at: belowPlayer, isOverIsland: false))
        #expect(!model.staysOpen(at: farBelow, isOverIsland: false))
        #expect(!model.staysOpen(at: belowPlayer, isOverIsland: false), "leaving ends it")

        model.showPage(.calendar)
        model.showPage(.nowPlaying)
        #expect(!model.staysOpen(at: CGPoint(x: 756, y: 970), isOverIsland: true))
        #expect(!model.staysOpen(at: belowPlayer, isOverIsland: false), "reaching the player ends it")
        model.mediaService.tearDown()
    }

    @Test func turningTheCalendarOffLeavesItsPage() {
        let model = viewModel(calendarOn: true)
        model.setPinned(true)
        model.showPage(.calendar)
        model.setShowsCalendar(false)
        #expect(model.page == .nowPlaying)
        #expect(model.presentation.isPinned)
        model.mediaService.tearDown()
    }
}
