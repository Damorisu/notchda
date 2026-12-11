import AppKit
import CryptoKit
import Foundation
import Observation
import os

extension SelfCheck {
    static func checkHomeTabAndWeeklyCalendar(failures: inout [String]) {
        let weather = WeatherSnapshot(
            temperature: 22,
            conditionSymbol: "sun.max.fill",
            conditionText: "맑음",
            highTemperature: 25,
            lowTemperature: 15,
            locationName: "서울",
            conditionTint: .orange
        )
        expect(weather.temperature == 22, "weather temperature", failures: &failures)
        expect(weather.conditionSymbol == "sun.max.fill", "weather symbol", failures: &failures)

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 9 * 3600)!
        cal.firstWeekday = 2 // Monday start

        // Year boundary week: 2026-12-30 (Wed) -> week should run 2026-12-28 (Mon) to 2027-01-04 (Mon)
        let refComps = DateComponents(year: 2026, month: 12, day: 30, hour: 14, minute: 0)
        let refDate = cal.date(from: refComps)!
        let bounds = CalendarService.weekBounds(containing: refDate, calendar: cal)
        expect(
            cal.component(.year, from: bounds.start) == 2026
                && cal.component(.month, from: bounds.start) == 12
                && cal.component(.day, from: bounds.start) == 28,
            "weekly calendar respects Monday firstWeekday across year boundary start",
            failures: &failures
        )
        expect(
            cal.component(.year, from: bounds.end) == 2027
                && cal.component(.month, from: bounds.end) == 1
                && cal.component(.day, from: bounds.end) == 4,
            "weekly calendar spans across year boundary to Jan 4",
            failures: &failures
        )

        // All-day and multi-day event occurrence across days
        let day1 = cal.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 0, minute: 0))!
        let day2 = cal.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 0, minute: 0))!
        let day3 = cal.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 0, minute: 0))!
        let multiDayEvent = CalendarEventItem(
            id: "multi-day",
            title: "연말 워크숍",
            startDate: cal.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 10, minute: 0))!,
            endDate: cal.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 18, minute: 0))!,
            isAllDay: false,
            calendarColor: .systemBlue,
            calendarTitle: "업무",
            location: "서울"
        )
        expect(multiDayEvent.occurs(on: day1, calendar: cal), "multi-day event occurs on day 1", failures: &failures)
        expect(multiDayEvent.occurs(on: day2, calendar: cal), "multi-day event occurs on day 2", failures: &failures)
        expect(!multiDayEvent.occurs(on: day3, calendar: cal), "multi-day event does not occur on day 3", failures: &failures)

        let allDayEvent = CalendarEventItem(
            id: "test-all-day",
            title: "종일 일정",
            startDate: day1,
            endDate: cal.date(byAdding: .day, value: 1, to: day1)!,
            isAllDay: true,
            calendarColor: .systemBlue,
            calendarTitle: "캘린더",
            location: "서울"
        )
        expect(allDayEvent.formattedTime == "종일", "all-day calendar time formatting", failures: &failures)
        expect(allDayEvent.occurs(on: day1, calendar: cal), "all-day event occurs on its day", failures: &failures)
        expect(!allDayEvent.occurs(on: day2, calendar: cal), "single all-day event does not bleed into next day", failures: &failures)

        // CalendarService week strip & navigation even without EventKit prompt
        let calendarService = CalendarService(
            calendarProvider: { cal },
            nowProvider: { refDate }
        )
        expect(calendarService.weekDays.count == 7, "weekly calendar builds 7 horizontal days", failures: &failures)
        expect(
            calendarService.weekDays.filter { $0.isToday }.count == 1
                && calendarService.weekDays.filter { $0.isSelected }.count == 1,
            "weekly calendar marks today and selected date",
            failures: &failures
        )
        calendarService.selectDate(day1)
        expect(
            cal.isDate(calendarService.selectedDate, inSameDayAs: day1),
            "selecting date in week updates selectedDate",
            failures: &failures
        )

        let tabHome = IslandExpandedTab.home
        let tabMedia = IslandExpandedTab.media
        let tabShelf = IslandExpandedTab.shelf
        expect(tabHome.rawValue == "홈", "tab home raw value", failures: &failures)
        expect(tabMedia.rawValue == "미디어", "tab media raw value", failures: &failures)
        expect(tabShelf.rawValue == "보관함", "tab shelf raw value", failures: &failures)

        let shelfService = ShelfService()
        let tempURL = URL(fileURLWithPath: "/System/Applications/Calendar.app")
        shelfService.addURLs([tempURL])
        expect(shelfService.items.contains(where: { $0.url == tempURL }), "shelf add URL", failures: &failures)
        if let item = shelfService.items.first(where: { $0.url == tempURL }) {
            expect(item.name == "Calendar.app", "shelf item name", failures: &failures)
            shelfService.removeItem(id: item.id)
            expect(!shelfService.items.contains(where: { $0.url == tempURL }), "shelf remove item", failures: &failures)
        }
    }

}
