import AppKit
import Testing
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
