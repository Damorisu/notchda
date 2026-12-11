import AppKit
import CryptoKit
import Foundation
import Testing
@testable import Notchda

@Suite struct NotchGeometryTests {
    @Test func testInfersPhysicalNotchFromAuxiliaryAreas() {
        let frame = NSRect(x: 0, y: 0, width: 1_512, height: 982)
        let left = NSRect(x: 0, y: 948, width: 660, height: 34)
        let right = NSRect(x: 852, y: 948, width: 660, height: 34)

        let geometry = NotchGeometry.calculate(
            screenFrame: frame,
            safeTop: 34,
            auxiliaryLeft: left,
            auxiliaryRight: right
        )

        #expect(geometry.hasPhysicalNotch)
        #expect(geometry.physicalNotchWidth == 192)
        #expect(geometry.physicalNotchHeight == 34)
        #expect(geometry.panelFrame(for: .collapsed).maxY == frame.maxY)
    }

    @Test func testUsesFloatingPillWithoutNotch() {
        let frame = NSRect(x: 1_512, y: 0, width: 1_920, height: 1_080)
        let geometry = NotchGeometry.calculate(
            screenFrame: frame,
            safeTop: 0,
            auxiliaryLeft: nil,
            auxiliaryRight: nil
        )

        #expect(!geometry.hasPhysicalNotch)
        #expect(geometry.size(for: .collapsed) == NSSize(width: 176, height: 38))
        #expect(geometry.panelFrame(for: .collapsed).maxY == frame.maxY - 8)
    }

    @Test func testRejectsSafeAreaWithoutMeaningfulGap() {
        let geometry = NotchGeometry.calculate(
            screenFrame: NSRect(x: 0, y: 0, width: 1_000, height: 700),
            safeTop: 30,
            auxiliaryLeft: NSRect(x: 0, y: 670, width: 490, height: 30),
            auxiliaryRight: NSRect(x: 510, y: 670, width: 490, height: 30)
        )
        #expect(!geometry.hasPhysicalNotch)
    }

    @Test func testUsesSixteenInchFallbackWhenAuxiliaryAreasTemporarilyDisappear() {
        let geometry = NotchGeometry.calculate(
            screenFrame: NSRect(x: 0, y: 0, width: 1_728, height: 1_117),
            safeTop: 32,
            auxiliaryLeft: nil,
            auxiliaryRight: nil
        )

        #expect(geometry.hasPhysicalNotch)
        #expect(geometry.physicalNotchWidth == 185)
        #expect(geometry.physicalNotchHeight == 32)
        #expect(geometry.size(for: .collapsed).width == 185)
        #expect(geometry.size(for: .collapsed, mediaActive: true).width == 255)
        let idleFrame = geometry.panelFrame(for: .collapsed)
        let playingFrame = geometry.panelFrame(for: .collapsed, mediaActive: true)
        #expect(idleFrame.midX == playingFrame.midX)
        #expect(idleFrame.minX - playingFrame.minX == 35)
        #expect(playingFrame.maxX - idleFrame.maxX == 35)
        #expect(geometry.headerHeight == 32)
    }

    @Test func testUsesFourteenInchFallbackWhenAuxiliaryAreasTemporarilyDisappear() {
        let geometry = NotchGeometry.calculate(
            screenFrame: NSRect(x: 0, y: 0, width: 1_512, height: 982),
            safeTop: 34,
            auxiliaryLeft: nil,
            auxiliaryRight: nil
        )

        #expect(geometry.hasPhysicalNotch)
        #expect(geometry.physicalNotchWidth == 192)
        #expect(geometry.physicalNotchHeight == 34)
        #expect(geometry.size(for: .collapsed).width == 192)
    }

    @Test func testTailorsExpandedHeightPerActiveTab() {
        let geometry = NotchGeometry.calculate(
            screenFrame: NSRect(x: 0, y: 0, width: 1_512, height: 982),
            safeTop: 34,
            auxiliaryLeft: nil,
            auxiliaryRight: nil
        )

        let homeSize = geometry.size(for: .expanded, activeTab: .home)
        let mediaSize = geometry.size(for: .expanded, activeTab: .media)
        let shelfSize = geometry.size(for: .expanded, activeTab: .shelf)

        #expect(homeSize == NSSize(width: 480, height: 34 + 238))
        #expect(mediaSize == NSSize(width: 480, height: 34 + 156))
        #expect(shelfSize == NSSize(width: 480, height: 34 + 214))
        #expect(mediaSize.height < homeSize.height)
    }

    @Test func testHeaderBandFollowsTheNotchOrFallsBackToThirtyPoints() {
        let notched = NotchGeometry.calculate(
            screenFrame: NSRect(x: 0, y: 0, width: 1_512, height: 982),
            safeTop: 34,
            auxiliaryLeft: nil,
            auxiliaryRight: nil
        )
        let notchless = NotchGeometry.calculate(
            screenFrame: NSRect(x: 0, y: 0, width: 1_920, height: 1_080),
            safeTop: 0,
            auxiliaryLeft: nil,
            auxiliaryRight: nil
        )

        #expect(notched.headerHeight == 34)
        #expect(notchless.headerHeight == 30)
        for tab in IslandExpandedTab.allCases {
            let body = NotchGeometry.contentHeight(for: tab)
            #expect(notched.size(for: .expanded, activeTab: tab).height == 34 + body)
            #expect(notchless.size(for: .expanded, activeTab: tab).height == 30 + body)
        }
    }

    @Test func testHeaderEarsStayClearOfTheCameraCutout() {
        let inset = IslandDesignTokens.horizontalInset
        let width = NotchGeometry.expandedWidth
        for (notchWidth, notchHeight) in [(CGFloat(192), CGFloat(34)), (185, 32)] {
            let geometry = NotchGeometry(
                screenFrame: NSRect(x: 0, y: 0, width: 1_512, height: 982),
                hasPhysicalNotch: true,
                physicalNotchWidth: notchWidth,
                physicalNotchHeight: notchHeight
            )
            let ears = geometry.earRects(panelWidth: width, sideInset: inset)
            let bounds = CGRect(origin: .zero, size: geometry.size(for: .expanded))
            let cutout = try! #require(geometry.hardwareCutoutRect(in: bounds))

            #expect(!ears.left.intersects(cutout))
            #expect(!ears.right.intersects(cutout))
            #expect(ears.left.minX == inset)
            #expect(ears.right.maxX == width - inset)
            #expect(ears.left.width == ears.right.width)
            #expect(ears.left.height == notchHeight)
        }

        let notchless = NotchGeometry.fallback
        let ears = notchless.earRects(panelWidth: width, sideInset: inset)
        #expect(ears.left.height == 30)
        #expect(ears.left.maxX < width / 2 && ears.right.minX > width / 2)
    }
}
