import AppKit
import CryptoKit
import Foundation
import Testing
@testable import Notchda

@Suite struct HardwareAndTabTransitionTests {
    @Test func testContinuousHardwarePolicyPreservesExternalFractions() {
        #expect(abs(HardwareLevelPolicy.clamp(0.374) - 0.374) <= 0.0001)
        #expect(abs(HardwareLevelPolicy.clamp(0.376) - 0.376) <= 0.0001)
        #expect(abs(HardwareLevelPolicy.adjustedValue(from: 0.375, direction: 1) - 0.385) <= 0.0001)
        #expect(abs(HardwareLevelPolicy.adjustedValue(from: 0.375, direction: -1) - 0.365) <= 0.0001)
    }

    @Test func testTopLevelTabsAndShellExpansionContinuityToHome() {
        #expect(IslandExpandedTab.allCases.map(\.rawValue) == ["홈", "미디어", "보관함"])

        let geometry = NotchGeometry(
            screenFrame: NSRect(x: 0, y: 0, width: 1_512, height: 982),
            hasPhysicalNotch: true,
            physicalNotchWidth: 184,
            physicalNotchHeight: 32
        )
        let collapsedSize = geometry.size(for: .collapsed, activity: .none)
        let mediaSize = geometry.size(for: .expanded, activity: .none, activeTab: .media)
        let shelfSize = geometry.size(for: .expanded, activity: .none, activeTab: .shelf)
        let homeSize = geometry.size(for: .expanded, activity: .none, activeTab: .home)

        #expect(abs(IslandRootView.shellExpansion(for: collapsedSize, geometry: geometry, collapsedActivity: .none) - 0.0) <= 0.0001)
        #expect(abs(IslandRootView.shellExpansion(for: mediaSize, geometry: geometry, collapsedActivity: .none) - 1.0) <= 0.0001)
        #expect(abs(IslandRootView.shellExpansion(for: shelfSize, geometry: geometry, collapsedActivity: .none) - 1.0) <= 0.0001)
        #expect(abs(IslandRootView.shellExpansion(for: homeSize, geometry: geometry, collapsedActivity: .none) - 1.0) <= 0.0001)
        // Intermediate height during .media -> .home spring transition must also stay at 1.0
        let midTransitionSize = NSSize(width: mediaSize.width, height: 248)
        #expect(abs(IslandRootView.shellExpansion(for: midTransitionSize, geometry: geometry, collapsedActivity: .none) - 1.0) <= 0.0001)
    }

    @Test func testSelectedDayThreeOrMoreEventsPreservedForScrolling() {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: "ko_KR")
        cal.firstWeekday = 1
        let today = cal.date(from: DateComponents(year: 2026, month: 10, day: 21, hour: 9, minute: 0))!
        let dayStart = cal.startOfDay(for: today)
        let events = [
            CalendarEventItem(
                id: "ev-1",
                title: "오전 스탠드업",
                startDate: dayStart.addingTimeInterval(10 * 3600),
                endDate: dayStart.addingTimeInterval(10.5 * 3600),
                isAllDay: false,
                calendarColor: .systemBlue,
                calendarTitle: "업무"
            ),
            CalendarEventItem(
                id: "ev-2",
                title: "디자인 시스템 리뷰",
                startDate: dayStart.addingTimeInterval(14 * 3600),
                endDate: dayStart.addingTimeInterval(15 * 3600),
                isAllDay: false,
                calendarColor: .systemGreen,
                calendarTitle: "디자인"
            ),
            CalendarEventItem(
                id: "ev-3",
                title: "릴리스 최종 점검",
                startDate: dayStart.addingTimeInterval(18 * 3600),
                endDate: dayStart.addingTimeInterval(19 * 3600),
                isAllDay: false,
                calendarColor: .systemOrange,
                calendarTitle: "릴리스"
            )
        ]
        let service = CalendarService(
            calendarProvider: { cal },
            nowProvider: { today },
            customEventFetcher: { _, _ in
                events
            }
        )
        service.start()
        #expect(service.selectedDateEvents.count == 3)
        #expect(service.selectedDateEvents.map(\.id) == ["ev-1", "ev-2", "ev-3"])
    }
}
