import AppKit
import CryptoKit
import Foundation
import Observation
import os

extension SelfCheck {
    static func checkTabTransitionAndCalendarScroll(failures: inout [String]) {
        // 1. Top-level tabs are strictly 홈 / 미디어 / 보관함 (정리 removed)
        expect(
            IslandExpandedTab.allCases.map(\.rawValue) == ["홈", "미디어", "보관함"],
            "3 top-level tabs configured as 홈 / 미디어 / 보관함 without 정리",
            failures: &failures
        )

        // Tab order drives the header capsule and two-finger swipes.
        expect(
            IslandExpandedTab.home.adjacent(1) == .media
                && IslandExpandedTab.media.adjacent(1) == .shelf
                && IslandExpandedTab.shelf.adjacent(-1) == .media
                && IslandExpandedTab.home.adjacent(-1) == nil
                && IslandExpandedTab.shelf.adjacent(1) == nil,
            "tab adjacency follows 홈 / 미디어 / 보관함 without wrapping",
            failures: &failures
        )
        var swipe = TabSwipeTracker()
        let firstStep = swipe.consume(phase: .began, momentumPhase: [], fingerDeltaX: -20, deltaY: 0).flatMap(IslandExpandedTab.home.adjacent)
        let secondStep = swipe.consume(phase: .changed, momentumPhase: [], fingerDeltaX: -24, deltaY: 1).flatMap(IslandExpandedTab.home.adjacent)
        let extraStep = swipe.consume(phase: .changed, momentumPhase: [], fingerDeltaX: -80, deltaY: 0).flatMap(IslandExpandedTab.media.adjacent)
        expect(
            firstStep == nil && secondStep == .media && extraStep == nil,
            "a leftward swipe past 40 pt selects the next tab once per gesture",
            failures: &failures
        )
        _ = swipe.consume(phase: .ended, momentumPhase: [], fingerDeltaX: 0, deltaY: 0).flatMap(IslandExpandedTab.media.adjacent)
        expect(
            swipe.consume(phase: [], momentumPhase: .changed, fingerDeltaX: 90, deltaY: 0).flatMap(IslandExpandedTab.media.adjacent) == nil,
            "swipe momentum never switches tabs",
            failures: &failures
        )
        _ = swipe.consume(phase: .began, momentumPhase: [], fingerDeltaX: 6, deltaY: 30).flatMap(IslandExpandedTab.media.adjacent)
        expect(
            swipe.consume(phase: .changed, momentumPhase: [], fingerDeltaX: 50, deltaY: 10).flatMap(IslandExpandedTab.media.adjacent) == nil,
            "vertical-dominant scrolls never switch tabs",
            failures: &failures
        )

        // 2. Shell expansion stays 1.0 across all expanded tab heights (.media 188pt, .shelf 246pt, .home 270pt)
        // so switching from .media or .shelf to .home never drops expansion below 1.0 or snaps shoulders/opacity
        let geometry = NotchGeometry(
            screenFrame: NSRect(x: 0, y: 0, width: 1_512, height: 982),
            hasPhysicalNotch: true,
            physicalNotchWidth: 184,
            physicalNotchHeight: 32
        )
        let collapsedSize = geometry.size(for: .collapsed, activity: .none)
        let mediaExpandedSize = geometry.size(for: .expanded, activity: .none, activeTab: .media)
        let shelfExpandedSize = geometry.size(for: .expanded, activity: .none, activeTab: .shelf)
        let homeExpandedSize = geometry.size(for: .expanded, activity: .none, activeTab: .home)

        expect(
            IslandRootView.shellExpansion(for: collapsedSize, geometry: geometry, collapsedActivity: .none) == 0,
            "collapsed size yields 0.0 shellExpansion",
            failures: &failures
        )
        expect(
            IslandRootView.shellExpansion(for: mediaExpandedSize, geometry: geometry, collapsedActivity: .none) == 1.0,
            "media expanded size yields 1.0 shellExpansion",
            failures: &failures
        )
        expect(
            IslandRootView.shellExpansion(for: shelfExpandedSize, geometry: geometry, collapsedActivity: .none) == 1.0,
            "shelf expanded size yields 1.0 shellExpansion",
            failures: &failures
        )
        expect(
            IslandRootView.shellExpansion(for: homeExpandedSize, geometry: geometry, collapsedActivity: .none) == 1.0,
            "home expanded size yields 1.0 shellExpansion",
            failures: &failures
        )

        // Mid-transition height between .media (188pt) and .home (270pt) also keeps shellExpansion == 1.0
        let midTabSwitchSize = NSSize(width: mediaExpandedSize.width, height: 250)
        expect(
            IslandRootView.shellExpansion(for: midTabSwitchSize, geometry: geometry, collapsedActivity: .none) == 1.0,
            "mid-transition height between .media and .home keeps shellExpansion at 1.0 without snapping",
            failures: &failures
        )

        // 3. CalendarService preserves all 3+ events on the selected day for vertical scrolling without truncating to 2
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: "ko_KR")
        cal.firstWeekday = 1
        let today = cal.date(from: DateComponents(year: 2026, month: 10, day: 21, hour: 9, minute: 0)) ?? Date()
        let dayStart = cal.startOfDay(for: today)
        let threeEvents: [CalendarEventItem] = [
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
                title: "릴리스 점검 미팅",
                startDate: dayStart.addingTimeInterval(17 * 3600),
                endDate: dayStart.addingTimeInterval(18 * 3600),
                isAllDay: false,
                calendarColor: .systemOrange,
                calendarTitle: "개발"
            )
        ]
        let calService = CalendarService(
            calendarProvider: { cal },
            nowProvider: { today },
            customEventFetcher: { _, _ in
                threeEvents
            }
        )
        calService.start()
        expect(
            calService.selectedDateEvents.count == 3
                && calService.selectedDateEvents.map(\.id) == ["ev-1", "ev-2", "ev-3"],
            "CalendarService exposes all 3 selected-day events in chronological order for scrolling",
            failures: &failures
        )
    }

}
