import AppKit
import Testing
import SwiftUI
@testable import Notchda

@Test func fixedHostContainsEveryShell() {
    for geometry in [NotchGeometry.fallback, NotchGeometry(screenFrame: NSRect(x: -1728, y: 0, width: 1728, height: 1117), hasPhysicalNotch: true, physicalNotchWidth: 185, physicalNotchHeight: 32)] {
        let host = geometry.fixedHostPanelFrame()
        for tab in IslandExpandedTab.allCases {
            #expect(host.contains(geometry.panelFrame(for: .expanded, activity: .none, activeTab: tab)))
        }
        let shell = geometry.panelFrame(for: .collapsed, activity: .none)
        #expect(host.contains(shell))
        #expect(!shell.contains(NSPoint(x: host.minX + 1, y: host.midY)))
    }
}

@Test func gradientTextureMatchesCurve() throws {
    let image = NotchGradient.lutImage
    #expect(image.height == NotchGradient.lutSampleCount)
    let data = try #require(image.dataProvider?.data)
    let bytes = try #require(CFDataGetBytePtr(data))
    #expect(image.bitsPerComponent == 16)
    #expect(image.bitsPerPixel == 64)
    for index in 0..<image.height {
        let alphaOffset = index * image.bytesPerRow + 6
        let alpha = UInt16(bytes[alphaOffset]) | UInt16(bytes[alphaOffset + 1]) << 8
        let expected = NotchGradient.opacity(at: CGFloat(index) / CGFloat(image.height - 1))
        #expect(abs(CGFloat(alpha) / 65535 - expected) <= 0.5 / 65535 + 1e-12)
    }
}

@Test func transparentShouldersAndMarginsPassThrough() {
    let frame = CGRect(x: 400, y: 600, width: 480, height: 294)
    #expect(PanelHitRegion.contains(CGPoint(x: 640, y: 740), frame: frame, physicalNotch: true, expanded: true))
    for point in [CGPoint(x: 400, y: 600), CGPoint(x: 879, y: 601), CGPoint(x: 399, y: 740), CGPoint(x: 640, y: 599)] {
        #expect(!PanelHitRegion.contains(point, frame: frame, physicalNotch: true, expanded: true))
    }
}

@Test func windowCoordinatesPreserveTopStripAndShortShell() {
    _ = NSApplication.shared
    let window = NSWindow(contentRect: CGRect(x: 604, y: 797, width: 520, height: 320),
                          styleMask: [.borderless], backing: .buffered, defer: false)
    defer { window.close() }
    window.isReleasedWhenClosed = false
    for height: CGFloat in [296, 220] {
        let shell = CGRect(x: 624, y: 1117 - height, width: 480, height: height)
        for (windowPoint, expected) in [
            (CGPoint(x: 260, y: 304), true), // 16pt below the screen top
            (CGPoint(x: 260, y: 320 - height + 1), true),
            (CGPoint(x: 260, y: 320 - height - 1), false),
            (CGPoint(x: 1, y: 304), false)
        ] {
            let screen = window.convertPoint(toScreen: windowPoint)
            #expect(PanelHitRegion.contains(screen, frame: shell, physicalNotch: true, expanded: true) == expected)
        }
    }
    #expect(window.convertPoint(toScreen: CGPoint(x: 423, y: 304)) == CGPoint(x: 1027, y: 1101))
}

@Test func flippedHostHitTestUsesParentCoordinates() throws {
    _ = NSApplication.shared
    let model = ReadmeDemo.makeModel(scene: .controls)
    let controller = NotchPanelController(model: model)
    defer { withExtendedLifetime(controller) {} }
    let panel = try #require(NSApp.windows.compactMap { $0 as? NotchPanel }.first { $0.model === model })
    let host = try #require(panel.contentView as? FirstMouseHostingView<IslandRootView>)
    let hitRegion = try #require(host.containsInteractivePoint)
    panel.setFrameOrigin(CGPoint(x: 604, y: 797))
    panel.contentView?.layoutSubtreeIfNeeded()
    let shell = model.geometry.panelFrame(for: model.presentation, activity: model.collapsedActivity, activeTab: model.activeTab)
    for (screenPoint, expected) in [
        (CGPoint(x: shell.midX, y: shell.maxY - 16), true),
        (CGPoint(x: shell.midX, y: shell.minY + 1), true),
        (CGPoint(x: shell.midX, y: shell.minY - 1), false),
        (CGPoint(x: shell.minX - 1, y: shell.midY), false)
    ] {
        let windowPoint = panel.convertPoint(fromScreen: screenPoint)
        let parentPoint = host.superview?.convert(windowPoint, from: nil) ?? windowPoint
        #expect(hitRegion(parentPoint) == expected)
        if !expected { #expect(host.hitTest(parentPoint) == nil) }
    }
    let marker = TextInputRegion.Marker(frame: CGRect(x: 200, y: 0, width: 100, height: 32))
    host.addSubview(marker)
    let markerWindowPoint = marker.convert(CGPoint(x: 50, y: 16), to: nil)
    #expect(TextInputRegion.contains(markerWindowPoint, in: host))
    #expect(!TextInputRegion.contains(CGPoint(x: -1, y: -1), in: host))
}
