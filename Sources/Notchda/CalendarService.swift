import AppKit
import Combine
import EventKit
import Foundation

struct CalendarEventItem: Identifiable, Equatable {
    let id: String
    let title: String
    let startDate: Date
    let endDate: Date
    let isAllDay: Bool
    let calendarColor: NSColor
    let calendarTitle: String
    let location: String?
    let isRecurring: Bool

    init(
        id: String,
        title: String,
        startDate: Date,
        endDate: Date,
        isAllDay: Bool,
        calendarColor: NSColor,
        calendarTitle: String,
        location: String? = nil,
        isRecurring: Bool = false
    ) {
        self.id = id
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
        self.isAllDay = isAllDay
        self.calendarColor = calendarColor
        self.calendarTitle = calendarTitle
        self.location = location
        self.isRecurring = isRecurring
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let shortDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.dateFormat = "M/d(E) HH:mm"
        return f
    }()

    var formattedTime: String {
        if isAllDay { return "종일" }
        let calendar = Calendar.autoupdatingCurrent
        if calendar.isDateInToday(startDate) {
            let start = Self.timeFormatter.string(from: startDate)
            let end = Self.timeFormatter.string(from: endDate)
            return "\(start) - \(end)"
        } else {
            return Self.shortDateFormatter.string(from: startDate)
        }
    }

    func formattedTime(on selectedDay: Date, calendar: Calendar = .autoupdatingCurrent) -> String {
        if isAllDay { return "종일" }
        let dayStart = calendar.startOfDay(for: selectedDay)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart).map { calendar.startOfDay(for: $0) }
            ?? dayStart.addingTimeInterval(86_400)

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "HH:mm"

        let startsToday = startDate >= dayStart && startDate < dayEnd
        let endsToday = endDate > dayStart && endDate <= dayEnd

        if startsToday && endsToday {
            return "\(formatter.string(from: startDate)) - \(formatter.string(from: endDate))"
        } else if startsToday {
            return "\(formatter.string(from: startDate)) ~ 계속"
        } else if endsToday {
            return "~ \(formatter.string(from: endDate)) 종료"
        } else {
            return "종일 계속"
        }
    }

    /// Determines whether this event occurs on the calendar day starting at `dayStart`.
    /// Properly handles all-day events, multi-day spans, midnight boundaries, and DST transitions.
    func occurs(on dayStart: Date, calendar: Calendar = .autoupdatingCurrent) -> Bool {
        let dayBegin = calendar.startOfDay(for: dayStart)
        guard let nextDay = calendar.date(byAdding: .day, value: 1, to: dayBegin).map({ calendar.startOfDay(for: $0) }) else {
            return false
        }

        if isAllDay {
            let startDay = calendar.startOfDay(for: startDate)
            let adjustedEndReference: Date
            if endDate > startDate, calendar.startOfDay(for: endDate) == endDate {
                adjustedEndReference = endDate.addingTimeInterval(-1)
            } else {
                adjustedEndReference = max(startDate, endDate)
            }
            let endDay = calendar.startOfDay(for: adjustedEndReference)
            return dayBegin >= startDay && dayBegin <= endDay
        }

        if endDate <= startDate {
            return startDate >= dayBegin && startDate < nextDay
        }
        return startDate < nextDay && endDate > dayBegin
    }
}

struct CalendarWeekDay: Identifiable, Equatable {
    let id: String
    let date: Date
    let dayNumber: Int
    let monthNumber: Int
    let yearNumber: Int
    let weekdaySymbol: String
    let isToday: Bool
    let isSelected: Bool
    let isWeekend: Bool
    let eventCount: Int
    let eventColors: [NSColor]

    var hasEvents: Bool { eventCount > 0 }
}

final class CalendarService: ObservableObject {
    typealias AsyncEventFetcher = (
        _ weekStart: Date,
        _ weekEnd: Date,
        _ completion: @escaping ([CalendarEventItem]) -> Void
    ) -> Void

    @Published private(set) var weekDays: [CalendarWeekDay] = []
    @Published private(set) var selectedDate: Date
    @Published private(set) var currentWeekStart: Date
    @Published private(set) var currentWeekEnd: Date
    /// Events occurring on `selectedDate`, sorted with all-day events first and then by start time.
    @Published private(set) var selectedDateEvents: [CalendarEventItem] = []
    /// All events in the currently visible 7-day week (`[currentWeekStart, currentWeekEnd)`).
    @Published private(set) var weekEvents: [CalendarEventItem] = []
    /// Legacy alias returning `selectedDateEvents` for compatibility with existing views/callers.
    var events: [CalendarEventItem] { selectedDateEvents }

    @Published private(set) var isAuthorized: Bool = false
    @Published private(set) var authorizationDenied: Bool = false

    private let eventStore = EKEventStore()
    private var calendarProvider: () -> Calendar
    private let nowProvider: () -> Date
    private var customEventFetcher: AsyncEventFetcher?
    private var storeObserver: NSObjectProtocol?
    private var activeObserver: NSObjectProtocol?
    private var localeObserver: NSObjectProtocol?
    private var hasStarted = false
    private(set) var queryGeneration: UInt64 = 0

    init(
        calendarProvider: @escaping () -> Calendar = { Calendar.autoupdatingCurrent },
        nowProvider: @escaping () -> Date = { Date() },
        customEventFetcher: AsyncEventFetcher? = nil
    ) {
        self.calendarProvider = calendarProvider
        self.nowProvider = nowProvider
        self.customEventFetcher = customEventFetcher

        let cal = calendarProvider()
        let today = cal.startOfDay(for: nowProvider())
        let bounds = Self.weekBounds(containing: today, calendar: cal)
        self.selectedDate = today
        self.currentWeekStart = bounds.start
        self.currentWeekEnd = bounds.end
        self.weekDays = Self.buildWeekDays(
            days: bounds.days,
            selectedDate: today,
            today: today,
            events: [],
            calendar: cal
        )
    }

    deinit {
        if let storeObserver {
            NotificationCenter.default.removeObserver(storeObserver)
        }
        if let activeObserver {
            NotificationCenter.default.removeObserver(activeObserver)
        }
        if let localeObserver {
            NotificationCenter.default.removeObserver(localeObserver)
        }
    }

    // MARK: - Week & Date Math

    static func weekBounds(
        containing date: Date,
        calendar: Calendar = .autoupdatingCurrent
    ) -> (start: Date, end: Date, days: [Date]) {
        let targetDay = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: targetDay)
        let firstWeekday = min(7, max(1, calendar.firstWeekday))
        let daysFromStart = (weekday - firstWeekday + 7) % 7

        let weekStart = calendar.date(byAdding: .day, value: -daysFromStart, to: targetDay)
            .map { calendar.startOfDay(for: $0) } ?? targetDay

        var days: [Date] = []
        days.reserveCapacity(7)
        for offset in 0..<7 {
            if let day = calendar.date(byAdding: .day, value: offset, to: weekStart) {
                days.append(calendar.startOfDay(for: day))
            }
        }
        let weekEnd = calendar.date(byAdding: .day, value: 7, to: weekStart)
            .map { calendar.startOfDay(for: $0) } ?? weekStart.addingTimeInterval(7 * 86_400)
        return (weekStart, weekEnd, days)
    }

    private static let koreanWeekdaySymbols = ["일", "월", "화", "수", "목", "금", "토"]

    private static func buildWeekDays(
        days: [Date],
        selectedDate: Date,
        today: Date,
        events: [CalendarEventItem],
        calendar: Calendar
    ) -> [CalendarWeekDay] {
        let selectedStart = calendar.startOfDay(for: selectedDate)
        let todayStart = calendar.startOfDay(for: today)

        return days.map { day in
            let dayStart = calendar.startOfDay(for: day)
            let year = calendar.component(.year, from: dayStart)
            let month = calendar.component(.month, from: dayStart)
            let dayNum = calendar.component(.day, from: dayStart)
            let weekdayIndex = max(1, min(7, calendar.component(.weekday, from: dayStart))) - 1
            let symbol = koreanWeekdaySymbols[weekdayIndex]
            let matchingEvents = events.filter { $0.occurs(on: dayStart, calendar: calendar) }
            var distinctColors: [NSColor] = []
            for ev in matchingEvents {
                if distinctColors.count >= 3 { break }
                distinctColors.append(ev.calendarColor)
            }
            return CalendarWeekDay(
                id: String(format: "%04d-%02d-%02d", year, month, dayNum),
                date: dayStart,
                dayNumber: dayNum,
                monthNumber: month,
                yearNumber: year,
                weekdaySymbol: symbol,
                isToday: calendar.isDate(dayStart, inSameDayAs: todayStart),
                isSelected: calendar.isDate(dayStart, inSameDayAs: selectedStart),
                isWeekend: weekdayIndex == 0 || weekdayIndex == 6,
                eventCount: matchingEvents.count,
                eventColors: distinctColors
            )
        }
    }

    private static func sortEventsForDay(_ events: [CalendarEventItem]) -> [CalendarEventItem] {
        events.sorted { lhs, rhs in
            if lhs.isAllDay != rhs.isAllDay {
                return lhs.isAllDay && !rhs.isAllDay
            }
            if lhs.startDate != rhs.startDate {
                return lhs.startDate < rhs.startDate
            }
            return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }
    }

    /// Formatted header title for the current week (handles month and year boundary crossings cleanly).
    var weekHeaderTitle: String {
        guard let firstDay = weekDays.first, let lastDay = weekDays.last else {
            return ""
        }
        if firstDay.yearNumber != lastDay.yearNumber {
            return "\(firstDay.yearNumber)년 \(firstDay.monthNumber)월 – \(lastDay.yearNumber)년 \(lastDay.monthNumber)월"
        } else if firstDay.monthNumber != lastDay.monthNumber {
            return "\(firstDay.yearNumber)년 \(firstDay.monthNumber)월 – \(lastDay.monthNumber)월"
        } else {
            return "\(firstDay.yearNumber)년 \(firstDay.monthNumber)월"
        }
    }

    var selectedDayEvents: [CalendarEventItem] { selectedDateEvents }

    func navigateWeek(by weekOffset: Int) {
        moveWeek(by: weekOffset)
    }

    func selectToday() {
        jumpToToday()
    }

    func formattedTimeRange(for event: CalendarEventItem, on date: Date) -> String {
        event.formattedTime(on: date, calendar: calendarProvider())
    }

    var selectedDateTitle: String {
        let cal = calendarProvider()
        let today = cal.startOfDay(for: nowProvider())
        let month = cal.component(.month, from: selectedDate)
        let day = cal.component(.day, from: selectedDate)
        let weekdayIdx = max(1, min(7, cal.component(.weekday, from: selectedDate))) - 1
        let weekday = Self.koreanWeekdaySymbols[weekdayIdx]
        if cal.isDate(selectedDate, inSameDayAs: today) {
            return "오늘 · \(month)월 \(day)일 (\(weekday))"
        }
        return "\(month)월 \(day)일 (\(weekday))"
    }

    var isCurrentWeekDisplayed: Bool {
        let cal = calendarProvider()
        let today = cal.startOfDay(for: nowProvider())
        return today >= currentWeekStart && today < currentWeekEnd
    }

    // MARK: - Navigation Actions

    func selectDate(_ date: Date) {
        let cal = calendarProvider()
        let normalized = cal.startOfDay(for: date)
        let previousWeekStart = currentWeekStart
        let bounds = Self.weekBounds(containing: normalized, calendar: cal)
        selectedDate = normalized
        currentWeekStart = bounds.start
        currentWeekEnd = bounds.end

        if bounds.start != previousWeekStart {
            rebuildWeekStrip(with: [])
            refreshEvents()
        } else {
            rebuildWeekStrip(with: weekEvents)
        }
    }

    func moveWeek(by weekOffset: Int) {
        guard weekOffset != 0 else { return }
        let cal = calendarProvider()
        guard let shiftedDate = cal.date(byAdding: .day, value: weekOffset * 7, to: selectedDate) else { return }
        let normalized = cal.startOfDay(for: shiftedDate)
        let bounds = Self.weekBounds(containing: normalized, calendar: cal)
        selectedDate = normalized
        currentWeekStart = bounds.start
        currentWeekEnd = bounds.end
        rebuildWeekStrip(with: [])
        refreshEvents()
    }

    func jumpToToday() {
        let cal = calendarProvider()
        let today = cal.startOfDay(for: nowProvider())
        let bounds = Self.weekBounds(containing: today, calendar: cal)
        selectedDate = today
        currentWeekStart = bounds.start
        currentWeekEnd = bounds.end
        rebuildWeekStrip(with: weekEvents)
        refreshEvents()
    }

    private func rebuildWeekStrip(with events: [CalendarEventItem]) {
        let cal = calendarProvider()
        let today = cal.startOfDay(for: nowProvider())
        let bounds = Self.weekBounds(containing: selectedDate, calendar: cal)
        currentWeekStart = bounds.start
        currentWeekEnd = bounds.end
        weekEvents = events
        weekDays = Self.buildWeekDays(
            days: bounds.days,
            selectedDate: selectedDate,
            today: today,
            events: events,
            calendar: cal
        )
        let dayMatches = events.filter { $0.occurs(on: selectedDate, calendar: cal) }
        selectedDateEvents = Self.sortEventsForDay(dayMatches)
    }

    // MARK: - Lifecycle & Authorization

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        rebuildWeekStrip(with: weekEvents)
        checkAuthorization()
        storeObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshEvents()
        }
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.checkAuthorization()
        }
        localeObserver = NotificationCenter.default.addObserver(
            forName: NSLocale.currentLocaleDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.rebuildWeekStrip(with: self.weekEvents)
            self.refreshEvents()
        }
    }

    func checkAuthorization() {
        // Keep the 7-day date grid visible regardless of Calendar setting or permission state
        guard AppSettings.shared.calendarEnabled else {
            rebuildWeekStrip(with: [])
            return
        }
        if customEventFetcher != nil {
            isAuthorized = true
            authorizationDenied = false
            refreshEvents()
            return
        }

        let status = EKEventStore.authorizationStatus(for: .event)
        switch status {
        case .authorized, .fullAccess:
            isAuthorized = true
            authorizationDenied = false
            refreshEvents()
        case .denied, .restricted, .writeOnly:
            isAuthorized = false
            authorizationDenied = true
            rebuildWeekStrip(with: [])
        case .notDetermined:
            isAuthorized = false
            authorizationDenied = false
            rebuildWeekStrip(with: [])
            requestAccess()
        @unknown default:
            isAuthorized = false
            authorizationDenied = false
            rebuildWeekStrip(with: [])
        }
    }

    func setAuthorizationDeniedForTesting(_ denied: Bool) {
        isAuthorized = !denied
        authorizationDenied = denied
        if denied {
            queryGeneration &+= 1
            rebuildWeekStrip(with: [])
        }
    }

    func requestAccess() {
        if #available(macOS 14.0, *) {
            eventStore.requestFullAccessToEvents { [weak self] granted, _ in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isAuthorized = granted
                    self.authorizationDenied = !granted
                    if granted {
                        self.refreshEvents()
                    } else {
                        self.rebuildWeekStrip(with: [])
                    }
                }
            }
        } else {
            eventStore.requestAccess(to: .event) { [weak self] granted, _ in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isAuthorized = granted
                    self.authorizationDenied = !granted
                    if granted {
                        self.refreshEvents()
                    } else {
                        self.rebuildWeekStrip(with: [])
                    }
                }
            }
        }
    }

    func refreshEvents() {
        let cal = calendarProvider()
        let bounds = Self.weekBounds(containing: selectedDate, calendar: cal)
        currentWeekStart = bounds.start
        currentWeekEnd = bounds.end

        guard AppSettings.shared.calendarEnabled, isAuthorized else {
            rebuildWeekStrip(with: [])
            return
        }

        queryGeneration &+= 1
        let expectedGeneration = queryGeneration
        let queryStart = bounds.start
        let queryEnd = bounds.end

        if let customEventFetcher {
            customEventFetcher(queryStart, queryEnd) { [weak self] fetched in
                let applyBlock = {
                    guard let self, expectedGeneration == self.queryGeneration else { return }
                    self.rebuildWeekStrip(with: fetched)
                }
                if Thread.isMainThread {
                    applyBlock()
                } else {
                    DispatchQueue.main.async(execute: applyBlock)
                }
            }
            return
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let predicate = self.eventStore.predicateForEvents(
                withStart: queryStart,
                end: queryEnd,
                calendars: nil
            )

            let fetched = self.eventStore.events(matching: predicate)
                .sorted { $0.startDate < $1.startDate }
                .enumerated()
                .map { index, ekEvent in
                    let baseID = ekEvent.calendarItemIdentifier
                    let occurrenceStamp = Int(ekEvent.startDate.timeIntervalSince1970)
                    let trimmedTitle = ekEvent.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    return CalendarEventItem(
                        id: "\(baseID)-\(occurrenceStamp)-\(index)",
                        title: trimmedTitle.isEmpty ? "제목 없는 일정" : trimmedTitle,
                        startDate: ekEvent.startDate,
                        endDate: ekEvent.endDate,
                        isAllDay: ekEvent.isAllDay,
                        calendarColor: ekEvent.calendar.color,
                        calendarTitle: ekEvent.calendar.title,
                        location: ekEvent.location,
                        isRecurring: ekEvent.hasRecurrenceRules
                    )
                }

            DispatchQueue.main.async { [weak self] in
                guard let self, expectedGeneration == self.queryGeneration else { return }
                self.rebuildWeekStrip(with: fetched)
            }
        }
    }

    func openCalendarApp(for date: Date? = nil) {
        if let calURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: calURL, configuration: config, completionHandler: nil)
            return
        }
        let fallbackURL = URL(fileURLWithPath: "/System/Applications/Calendar.app")
        if FileManager.default.fileExists(atPath: fallbackURL.path) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: fallbackURL, configuration: config, completionHandler: nil)
        }
    }
}
