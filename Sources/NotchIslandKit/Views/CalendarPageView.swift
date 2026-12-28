import SwiftUI

/// The second page of the open island: a month to pick a day from, and the events of that day.
struct CalendarPageView: View {
    let service: CalendarService

    private static let dayWidth: CGFloat = 23
    private static let dayHeight: CGFloat = 20

    private var calendar: Calendar { service.calendar }

    var body: some View {
        if service.access == .allowed {
            HStack(alignment: .top, spacing: 20) {
                monthColumn
                    .frame(width: Self.dayWidth * 7)
                dayColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        } else {
            accessMessage
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Month

    private var monthColumn: some View {
        VStack(spacing: 2) {
            HStack(spacing: 0) {
                Text(service.month.start.formatted(.dateTime.month(.wide).year()))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.leading, 5)
                Spacer(minLength: 4)
                monthButton("chevron.left", label: "Previous month") { service.moveMonth(by: -1) }
                monthButton("circle.fill", size: 5, label: "Go to today") { service.goToToday() }
                monthButton("chevron.right", label: "Next month") { service.moveMonth(by: 1) }
            }
            .frame(height: 20)

            HStack(spacing: 0) {
                ForEach(Array(CalendarMonth.weekdaySymbols(calendar: calendar).enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.42))
                        .frame(width: Self.dayWidth, height: 14)
                }
            }
            .accessibilityHidden(true)

            VStack(spacing: 0) {
                ForEach(0..<6, id: \.self) { week in
                    HStack(spacing: 0) {
                        ForEach(service.month.days[(week * 7)..<(week * 7 + 7)], id: \.self) { day in
                            dayButton(day)
                        }
                    }
                }
            }
        }
    }

    private func monthButton(
        _ symbol: String, size: CGFloat = 9.5, label: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(.white.opacity(0.62))
                .frame(width: 18, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(TactileScaleButtonStyle())
        .help(label)
        .accessibilityLabel(label)
    }

    private func dayButton(_ day: Date) -> some View {
        let isToday = day == service.today
        let isSelected = day == service.selectedDay
        let isInMonth = service.month.contains(day, calendar: calendar)
        let isBusy = service.busyDays.contains(day)
        let highlight: Color = isSelected ? (isToday ? .pink : .white) : .clear
        let textColor: Color = isSelected ? (isToday ? .white : .black) : (isToday ? .pink : .white)

        return Button {
            service.select(day)
        } label: {
            Text(String(calendar.component(.day, from: day)))
                .font(.system(size: 10.5, weight: isToday || isSelected ? .bold : .medium).monospacedDigit())
                .foregroundStyle(textColor.opacity(isInMonth || isSelected || isToday ? 1 : 0.30))
                .frame(width: 19, height: 19)
                .background(highlight, in: Circle())
                .overlay(alignment: .bottom) {
                    if isBusy && !isSelected {
                        Circle()
                            .fill(.white.opacity(isInMonth ? 0.62 : 0.25))
                            .frame(width: 2.5, height: 2.5)
                    }
                }
                .frame(width: Self.dayWidth, height: Self.dayHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(TactileScaleButtonStyle())
        .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
        .accessibilityValue(isBusy ? "Has events" : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Day

    private var dayColumn: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 0) {
                Text(service.selectedDayTitle)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button {
                    service.openCalendarApp()
                } label: {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.62))
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(TactileScaleButtonStyle())
                .help("Open Calendar")
                .accessibilityLabel("Open Calendar")
            }
            .frame(height: 20)

            let events = service.selectedEvents
            if events.isEmpty {
                Text("No events")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.48))
                    .padding(.top, 4)
            } else {
                eventList(events)
            }
        }
    }

    private func eventList(_ events: [CalendarEvent]) -> some View {
        TimelineView(.everyMinute) { context in
            let day = service.interval(of: service.selectedDay)
            let isToday = service.selectedDay == service.today
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(events) { event in
                            row(event, day: day, isOver: isToday && !event.isAllDay && event.end <= context.date)
                        }
                    }
                    .padding(.bottom, 2)
                }
                .scrollIndicators(.automatic)
                .scrollBounceBehavior(.basedOnSize)
                // Today opens at what is still to come; the rest of the day is a scroll away.
                .onChange(of: events.map(\.id), initial: true) {
                    guard isToday, let next = events.first(where: { !$0.isAllDay && $0.end > context.date }),
                          next.id != events.first?.id
                    else { return }
                    proxy.scrollTo(next.id, anchor: .top)
                }
            }
            .id(service.selectedDay)
        }
    }

    private func row(_ event: CalendarEvent, day: DateInterval, isOver: Bool) -> some View {
        Button {
            service.openCalendarApp()
        } label: {
            HStack(alignment: .top, spacing: 7) {
                Capsule(style: .continuous)
                    .fill(Color(.sRGB, red: event.tint.red, green: event.tint.green, blue: event.tint.blue))
                    .frame(width: 3)
                VStack(alignment: .leading, spacing: 1) {
                    Text(event.title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.95))
                        .lineLimit(1)
                    Text([event.timeText(in: day), event.location].compactMap(\.self).joined(separator: " · "))
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .fixedSize(horizontal: false, vertical: true)
            .contentShape(Rectangle())
        }
        .buttonStyle(TactileScaleButtonStyle(pressedScale: 0.98))
        .opacity(isOver ? 0.45 : 1)
        .help(event.title)
    }

    // MARK: - Access

    private var accessMessage: some View {
        VStack(spacing: 10) {
            Image(systemName: "calendar")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
            VStack(spacing: 2) {
                Text("NotchIsland cannot see your events")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                Text(service.access == .denied
                    ? "Give it full access under Calendars in System Settings"
                    : "macOS asks you to allow it first")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.55))
            }
            Button {
                if service.access == .denied {
                    service.openPrivacySettings()
                } else {
                    service.requestAccess()
                }
            } label: {
                Text(service.access == .denied ? "Open System Settings" : "Allow…")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .overlay(Capsule(style: .continuous).strokeBorder(.white.opacity(0.24), lineWidth: 0.75))
                    .contentShape(Capsule(style: .continuous))
            }
            .buttonStyle(TactileScaleButtonStyle(pressedScale: 0.94))
        }
    }
}
