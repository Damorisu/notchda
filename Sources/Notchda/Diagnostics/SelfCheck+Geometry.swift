import AppKit
import CryptoKit
import Foundation
import Observation
import os

extension SelfCheck {
    static func checkGeometry(failures: inout [String]) {
        let frame = NSRect(x: 0, y: 0, width: 1_512, height: 982)
        let geometry = NotchGeometry.calculate(
            screenFrame: frame,
            safeTop: 34,
            auxiliaryLeft: NSRect(x: 0, y: 948, width: 660, height: 34),
            auxiliaryRight: NSRect(x: 852, y: 948, width: 660, height: 34)
        )
        expect(geometry.hasPhysicalNotch, "physical notch inference", failures: &failures)
        expect(geometry.physicalNotchWidth == 192, "physical notch width", failures: &failures)
        expect(
            geometry.panelFrame(for: .expanded).maxY == frame.maxY,
            "top-anchored panel frame",
            failures: &failures
        )

        let floating = NotchGeometry.calculate(
            screenFrame: frame,
            safeTop: 0,
            auxiliaryLeft: nil,
            auxiliaryRight: nil
        )
        expect(!floating.hasPhysicalNotch, "notchless screen fallback", failures: &failures)
        expect(
            floating.panelFrame(for: .collapsed).maxY == frame.maxY - 8,
            "floating pill top inset",
            failures: &failures
        )

        let sixteenInch = NotchGeometry.calculate(
            screenFrame: NSRect(x: 0, y: 0, width: 1_728, height: 1_117),
            safeTop: 32,
            auxiliaryLeft: nil,
            auxiliaryRight: nil
        )
        expect(sixteenInch.physicalNotchWidth == 185, "16-inch M5 notch fallback width", failures: &failures)
        expect(sixteenInch.size(for: .collapsed).width == 185, "idle notch has no overhang", failures: &failures)
        expect(
            sixteenInch.size(for: .collapsed, mediaActive: true).width == 255,
            "playing media creates left and right overhang",
            failures: &failures
        )
        let idleFrame = sixteenInch.panelFrame(for: .collapsed)
        let playingFrame = sixteenInch.panelFrame(for: .collapsed, mediaActive: true)
        expect(idleFrame.midX == playingFrame.midX, "media wings stay centered", failures: &failures)
        expect(
            idleFrame.minX - playingFrame.minX == playingFrame.maxX - idleFrame.maxX,
            "media wings expand symmetrically",
            failures: &failures
        )
        let fourteenInch = NotchGeometry.calculate(
            screenFrame: NSRect(x: 0, y: 0, width: 1_512, height: 982),
            safeTop: 34,
            auxiliaryLeft: nil,
            auxiliaryRight: nil
        )
        expect(fourteenInch.physicalNotchWidth == 192, "14-inch notch fallback width", failures: &failures)
        expect(fourteenInch.physicalNotchHeight == 34, "14-inch notch fallback height", failures: &failures)

        expect(sixteenInch.headerHeight == 32, "header band matches the notch height", failures: &failures)
        expect(floating.headerHeight == 30, "header band is 30 pt without a notch", failures: &failures)
        for display in [sixteenInch, fourteenInch, floating] {
            let panelWidth = NotchGeometry.expandedWidth
            let ears = display.earRects(panelWidth: panelWidth, sideInset: IslandDesignTokens.horizontalInset)
            let bounds = CGRect(x: 0, y: 0, width: panelWidth, height: display.size(for: .expanded).height)
            let cutout = display.hardwareCutoutRect(in: bounds) ?? .null
            expect(
                !ears.left.intersects(cutout) && !ears.right.intersects(cutout),
                "header ears never reach the camera cutout",
                failures: &failures
            )
            expect(
                ears.left.width >= EarMetrics.capsuleWidth && ears.right.width >= EarMetrics.capsuleWidth,
                "header ears fit the tab capsule",
                failures: &failures
            )
        }
        let expandedBounds = CGRect(origin: .zero, size: sixteenInch.size(for: .expanded))
        let hardwareMask = HardwareNotchExclusionMask(geometry: sixteenInch).path(in: expandedBounds)
        expect(
            !hardwareMask.contains(CGPoint(x: expandedBounds.midX, y: 12), eoFill: true),
            "physical camera region is excluded from window snapshots",
            failures: &failures
        )
        expect(
            hardwareMask.contains(CGPoint(x: expandedBounds.midX, y: 50), eoFill: true),
            "expanded content below the camera stays visible",
            failures: &failures
        )
        expect(floating.hardwareCutoutRect(in: expandedBounds) == nil, "external display has no camera hole", failures: &failures)
        expect(
            sixteenInch.size(for: .expanded, activeTab: .home).height == 32 + 238,
            "expanded home tab height",
            failures: &failures
        )
        expect(
            sixteenInch.size(for: .expanded, activeTab: .media).height == 32 + 156,
            "expanded media tab height",
            failures: &failures
        )
        expect(
            sixteenInch.size(for: .expanded, activeTab: .shelf).height == 32 + 214,
            "expanded shelf tab height",
            failures: &failures
        )
        expect(
            floating.size(for: .expanded, activeTab: .media).height == 30 + 156,
            "notchless expanded height is the header band plus the body",
            failures: &failures
        )
    }

}
