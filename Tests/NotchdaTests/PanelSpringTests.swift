import AppKit
import CryptoKit
import Foundation
import Testing
@testable import Notchda

@Suite struct PanelSpringTests {
    @Test func testSpringKeepsTopEdgeAndCenterWhileExpanding() {
        // Critically-damped spring preserves velocity across mid-flight reversal
        let collapsed = NSRect(x: 650, y: 948, width: 212, height: 34)
        let expanded = NSRect(x: 526, y: 692, width: 460, height: 290)
        var animator = PanelFrameSpringAnimator(initialFrame: collapsed)
        animator.retarget(to: expanded, targetExpanded: true)
        let mid = animator.step(dt: 0.07)
        #expect(mid.width > collapsed.width)
        #expect(mid.width < expanded.width)
        #expect(abs(mid.maxY - collapsed.maxY) <= 0.01)
        #expect(abs(mid.midX - collapsed.midX) <= 0.01)
        animator.retarget(to: collapsed, targetExpanded: false)
        let reversed = animator.step(dt: 1.0 / 120.0)
        // Preserved outward velocity carries the first reversed step past `mid`
        // instead of snapping back toward the collapsed width.
        #expect(reversed.width >= mid.width)
        #expect(reversed.width < mid.width + 20)
    }

    @Test func testSpringKeepsPositionAndVelocityOnReversal() {
        // Critically-damped spring mid-flight reversal continuity
        let collapsed = NSRect(x: 650, y: 948, width: 212, height: 34)
        let expanded = NSRect(x: 526, y: 692, width: 460, height: 290)
        var spring = PanelFrameSpringAnimator(initialFrame: collapsed)
        spring.retarget(to: expanded, targetExpanded: true)
        let mid = spring.step(dt: 0.05)
        let preVel = spring.widthSpring.velocity
        spring.retarget(to: collapsed, targetExpanded: false)
        #expect(abs(spring.currentFrame.width - mid.width) <= 0.001)
        #expect(abs(spring.widthSpring.velocity - preVel) <= 0.001)
        let next = spring.step(dt: 1.0 / 120.0)
        #expect(next.width > mid.width)
        #expect(spring.widthSpring.velocity < preVel)
    }
}
