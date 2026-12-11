import AppKit
import CryptoKit
import Foundation
import Testing
@testable import Notchda

@Suite struct TabSwipeTests {
    @Test func testTabAdjacencyFollowsHeaderOrderWithoutWrapping() {
        #expect(IslandExpandedTab.home.adjacent(1) == .media)
        #expect(IslandExpandedTab.media.adjacent(1) == .shelf)
        #expect(IslandExpandedTab.media.adjacent(-1) == .home)
        #expect(IslandExpandedTab.shelf.adjacent(-1) == .media)
        #expect(IslandExpandedTab.home.adjacent(-1) == nil)
        #expect(IslandExpandedTab.shelf.adjacent(1) == nil)
    }

    @Test func testHorizontalSwipeSwitchesOncePastTheThreshold() {
        var swipe = TabSwipeTracker()
        #expect(swipe.consume(phase: .began, momentumPhase: [], fingerDeltaX: -15, deltaY: 0).flatMap(IslandExpandedTab.media.adjacent) == nil)
        #expect(swipe.consume(phase: .changed, momentumPhase: [], fingerDeltaX: -20, deltaY: 2).flatMap(IslandExpandedTab.media.adjacent) == nil)
        #expect(swipe.consume(phase: .changed, momentumPhase: [], fingerDeltaX: -6, deltaY: 0).flatMap(IslandExpandedTab.media.adjacent) == .shelf)
        // The same gesture keeps moving but never switches again.
        #expect(swipe.consume(phase: .changed, momentumPhase: [], fingerDeltaX: -120, deltaY: 0).flatMap(IslandExpandedTab.shelf.adjacent) == nil)
        #expect(swipe.consume(phase: .changed, momentumPhase: [], fingerDeltaX: 200, deltaY: 0).flatMap(IslandExpandedTab.shelf.adjacent) == nil)
        #expect(swipe.consume(phase: .ended, momentumPhase: [], fingerDeltaX: 0, deltaY: 0).flatMap(IslandExpandedTab.shelf.adjacent) == nil)
        // Momentum after the fingers lift is ignored.
        #expect(swipe.consume(phase: [], momentumPhase: .began, fingerDeltaX: -80, deltaY: 0).flatMap(IslandExpandedTab.shelf.adjacent) == nil)
        #expect(swipe.consume(phase: [], momentumPhase: .changed, fingerDeltaX: -80, deltaY: 0).flatMap(IslandExpandedTab.shelf.adjacent) == nil)

        // A new gesture to the right goes back one tab.
        #expect(swipe.consume(phase: .began, momentumPhase: [], fingerDeltaX: 30, deltaY: 0).flatMap(IslandExpandedTab.shelf.adjacent) == nil)
        #expect(swipe.consume(phase: .changed, momentumPhase: [], fingerDeltaX: 12, deltaY: 0).flatMap(IslandExpandedTab.shelf.adjacent) == .media)
    }

    @Test func testShortAndVerticalGesturesNeverSwitchTabs() {
        var swipe = TabSwipeTracker()
        #expect(swipe.consume(phase: .began, momentumPhase: [], fingerDeltaX: 20, deltaY: 0) == nil)
        #expect(swipe.consume(phase: .changed, momentumPhase: [], fingerDeltaX: 19, deltaY: 0) == nil)
        #expect(swipe.consume(phase: .ended, momentumPhase: [], fingerDeltaX: 0, deltaY: 0) == nil)

        // Vertical-dominant from the start: horizontal drift later does not count.
        #expect(swipe.consume(phase: .began, momentumPhase: [], fingerDeltaX: 3, deltaY: 12) == nil)
        #expect(swipe.axis == .vertical)
        #expect(swipe.consume(phase: .changed, momentumPhase: [], fingerDeltaX: 60, deltaY: 4) == nil)

        // Mouse wheels have no gesture phase and never switch tabs.
        swipe.reset()
        #expect(swipe.consume(phase: [], momentumPhase: [], fingerDeltaX: 100, deltaY: 0) == nil)
    }

    @Test func testEdgeTabsAbsorbTheSwipeWithoutSwitching() {
        var swipe = TabSwipeTracker()
        #expect(swipe.consume(phase: .began, momentumPhase: [], fingerDeltaX: 50, deltaY: 0).flatMap(IslandExpandedTab.home.adjacent) == nil)
        #expect(swipe.consume(phase: .changed, momentumPhase: [], fingerDeltaX: -100, deltaY: 0).flatMap(IslandExpandedTab.home.adjacent) == nil)
    }
}
