import AppKit
import CryptoKit
import Foundation
import Observation
import os

extension SelfCheck {
    static func checkPanelSpring(failures: inout [String]) {
        // Critically-damped panel spring velocity continuity on mid-flight reversal
        let collapsedFrame = NSRect(x: 650, y: 948, width: 212, height: 34)
        let expandedFrame = NSRect(x: 526, y: 692, width: 460, height: 290)
        var spring = PanelFrameSpringAnimator(initialFrame: collapsedFrame)
        spring.retarget(to: expandedFrame, targetExpanded: true)
        let midFrame = spring.step(dt: 0.05)
        let preReversalVelocity = spring.widthSpring.velocity
        expect(midFrame.width > collapsedFrame.width && midFrame.width < expandedFrame.width && preReversalVelocity > 0, "panel spring advances smoothly toward expanded target", failures: &failures)
        expect(abs(midFrame.maxY - collapsedFrame.maxY) < 0.01 && abs(midFrame.midX - collapsedFrame.midX) < 0.01, "panel spring locks top maxY and horizontal midX", failures: &failures)
        // Reverse mid-flight back to collapsed: position is unchanged on retarget and forward velocity smoothly decelerates
        spring.retarget(to: collapsedFrame, targetExpanded: false)
        expect(abs(spring.currentFrame.width - midFrame.width) < 0.001 && abs(spring.widthSpring.velocity - preReversalVelocity) < 0.001, "panel spring preserves exact position and velocity at reversal instant", failures: &failures)
        let afterReversalFrame = spring.step(dt: 1.0 / 120.0)
        expect(afterReversalFrame.width > midFrame.width && abs(afterReversalFrame.width - midFrame.width) < 18.0 && spring.widthSpring.velocity < preReversalVelocity, "panel spring preserves position and velocity on mid-flight reversal without jumping", failures: &failures)
    }

}
