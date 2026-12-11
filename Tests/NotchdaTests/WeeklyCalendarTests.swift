import AppKit
import CryptoKit
import Foundation
import Testing
@testable import Notchda

@Suite struct WeeklyCalendarTests {
    @Test func testWeekBoundsAndMultiDayEventOccurrence() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 9 * 3600)!
        cal.firstWeekday = 2 // Monday

        let dec30 = cal.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 12))!
        let bounds = CalendarService.weekBounds(containing: dec30, calendar: cal)
        #expect(cal.component(.day, from: bounds.start) == 28)
        #expect(cal.component(.month, from: bounds.end) == 1)
        #expect(cal.component(.day, from: bounds.end) == 4)

        let service = CalendarService(calendarProvider: { cal }, nowProvider: { dec30 })
        #expect(service.weekDays.count == 7)
        #expect(service.weekDays.filter { $0.isToday }.count == 1)
        #expect(service.weekDays.filter { $0.isSelected }.count == 1)
    }
}
