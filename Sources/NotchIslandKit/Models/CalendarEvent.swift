import Foundation

/// A copy of what the island shows about an event, so nothing here can change the calendar.
nonisolated struct CalendarEvent: Identifiable, Equatable, Sendable {
    struct Tint: Equatable, Sendable {
        var red: Double
        var green: Double
        var blue: Double
    }

    let id: String
    let title: String
    let start: Date
    let end: Date
    var isAllDay = false
    var location: String?
    var tint = Tint(red: 1, green: 1, blue: 1)

    func occurs(in day: DateInterval) -> Bool {
        if start == end { return start >= day.start && start < day.end }
        return start < day.end && end > day.start
    }

    /// The hours to show under the title. An event that runs past the day only shows the end that is in it.
    func timeText(in day: DateInterval, format: Date.FormatStyle = .init(date: .omitted, time: .shortened)) -> String {
        let startsBefore = start < day.start
        let endsAfter = end > day.end
        if isAllDay || (startsBefore && endsAfter) { return "All day" }
        if startsBefore { return "Until \(end.formatted(format))" }
        if endsAfter { return "From \(start.formatted(format))" }
        if start == end { return start.formatted(format) }
        return "\(start.formatted(format)) – \(end.formatted(format))"
    }

    /// All-day events first, then by time.
    static func inDisplayOrder(_ a: CalendarEvent, _ b: CalendarEvent) -> Bool {
        if a.isAllDay != b.isAllDay { return a.isAllDay }
        if a.start != b.start { return a.start < b.start }
        return a.title.localizedStandardCompare(b.title) == .orderedAscending
    }
}

/// Six full weeks around a month, so the page keeps its height from one month to the next.
nonisolated struct CalendarMonth: Equatable, Sendable {
    let start: Date
    let days: [Date]
    let interval: DateInterval

    init(containing date: Date, calendar: Calendar) {
        let start = calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
        let leadingDays = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
        self.start = start
        // Counted in days rather than hours: a day is 23 or 25 hours long when the clocks change.
        let days = (0...42).compactMap { calendar.date(byAdding: .day, value: $0 - leadingDays, to: start) }
        self.days = Array(days.prefix(42))
        self.interval = DateInterval(start: days.first ?? start, end: days.last ?? start)
    }

    func contains(_ day: Date, calendar: Calendar) -> Bool {
        calendar.isDate(day, equalTo: start, toGranularity: .month)
    }

    /// One-letter weekday names, starting with the first day of the week in this calendar.
    static func weekdaySymbols(calendar: Calendar) -> [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }
}
