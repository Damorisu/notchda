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

@Test func gradientTextureMatchesCurve() {
    #expect(NotchGradient.lutImage.height == NotchGradient.lutSampleCount)
    for (index, sample) in NotchGradient.lutSamples.enumerated() {
        let expected = NotchGradient.opacity(at: CGFloat(index) / CGFloat(NotchGradient.lutSampleCount - 1))
        #expect(abs(CGFloat(sample) / 65535 - expected) <= 0.5 / 65535 + 1e-12)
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
    let origin = CGPoint(x: 604, y: 797)
    for height: CGFloat in [296, 220] {
        let shell = CGRect(x: 624, y: 1117 - height, width: 480, height: height)
        for (windowPoint, expected) in [
            (CGPoint(x: 260, y: 304), true), // 16pt below the screen top
            (CGPoint(x: 260, y: 320 - height + 1), true),
            (CGPoint(x: 260, y: 320 - height - 1), false),
            (CGPoint(x: 1, y: 304), false)
        ] {
            let screen = PanelCoordinates.screenPoint(windowPoint: windowPoint, windowOrigin: origin)
            #expect(PanelHitRegion.contains(screen, frame: shell, physicalNotch: true, expanded: true) == expected)
        }
    }
    #expect(PanelCoordinates.screenPoint(windowPoint: CGPoint(x: 423, y: 304), windowOrigin: origin) == CGPoint(x: 1027, y: 1101))
}

@Test func flippedHostHitTestUsesParentCoordinates() {
    let parent = NSView(frame: CGRect(x: 0, y: 0, width: 520, height: 320))
    let host = FirstMouseHostingView(rootView: SwiftUI.Color.clear)
    host.frame = parent.bounds
    parent.addSubview(host)
    var received: CGPoint?
    host.containsInteractivePoint = { point in
        received = host.superview?.convert(point, to: nil)
        return false
    }
    _ = host.hitTest(CGPoint(x: 423, y: 304))
    #expect(received == CGPoint(x: 423, y: 304))
    let marker = TextInputRegion.Marker(frame: CGRect(x: 200, y: 0, width: 100, height: 32))
    host.addSubview(marker)
    #expect(TextInputRegion.contains(CGPoint(x: 250, y: 304), in: host))
    #expect(!TextInputRegion.contains(CGPoint(x: 250, y: 16), in: host))
}
