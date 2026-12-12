import AppKit
import SwiftUI
import Testing
@testable import Notchda

struct GlassQualityTests {
    @Test func scrimMatchesReviewStopsAndRemainsMonotonic() {
        let distances = [0.0, 0.22, 0.48, 0.75, 1.0]
        for (distance, expected) in zip(distances, [1.0, 0.50, 0.22, 0.08, 0.00]) {
            #expect(abs(NotchGlassFalloff.alpha(distance: distance, increasedContrast: false) - expected) < 0.000001)
        }
        for (distance, expected) in zip(distances, [1.0, 0.78, 0.62, 0.50, 0.44]) {
            #expect(abs(NotchGlassFalloff.alpha(distance: distance, increasedContrast: true) - expected) < 0.000001)
        }
        for step in 1...100 {
            #expect(NotchGlassFalloff.alpha(distance: Double(step) / 100, increasedContrast: false)
                <= NotchGlassFalloff.alpha(distance: Double(step - 1) / 100, increasedContrast: false))
        }
    }

    @Test func timerEditingCancellationDiscardsDraftAndReleasesInteraction() {
        let timer = TimerService()
        let original = timer.effectiveDialSeconds
        timer.beginTimeTextEditing()
        #expect(timer.isEditingTimeText)
        timer.timeInputText = "45m"
        timer.cancelTimeTextEditing()
        #expect(!timer.isEditingTimeText)
        #expect(timer.effectiveDialSeconds == original)
    }

    @Test func defaultBackdropKeepsActiveDarkPopoverMaterial() throws {
        let backdrop = IslandGlassBackdrop()
        let view = try #require(backdrop.makeBackdrop() as? NSVisualEffectView)
        #expect(view.material == .popover)
        #expect(view.state == .active)
        #expect(view.blendingMode == .behindWindow)
        #expect(view.appearance?.name == .darkAqua)
    }

    @Test func rowHoverOverlayRemainsVisibleAboveOpaqueBackground() throws {
        func pixels(_ preview: InteractionPreview) throws -> [UInt8] {
            let content = Color(white: 0.25)
                .frame(width: 212, height: 28)
                .modifier(IslandRowFeedback())
                .environment(\.interactionPreview, preview)
                .environment(\.islandReduceMotion, true)
            let image = try #require(ImageRenderer(content: content).cgImage)
            let data = try #require(image.dataProvider?.data)
            return Array(UnsafeBufferPointer(start: CFDataGetBytePtr(data), count: CFDataGetLength(data)))
        }
        let base = try pixels(.none)
        let hover = try pixels(.hovered)
        #expect(base.count == hover.count)
        let difference = zip(base, hover).map { abs(Int($0) - Int($1)) }.max() ?? 0
        #expect(difference >= 20)
    }

    @Test func windowBleedPreservesShellSizeAndTopAnchor() {
        let geometry = NotchGeometry.fallback
        for tab in IslandExpandedTab.allCases {
            let shell = geometry.size(for: .expanded, activeTab: tab)
            let window = geometry.panelFrame(for: .expanded, activeTab: tab)
            #expect(window.width - shell.width == 36)
            #expect(window.height - shell.height == 26)
            #expect(window.midX == geometry.screenFrame.midX)
            #expect(window.maxY == geometry.screenFrame.maxY - 8)
        }
    }

    @Test func auditAccessibilitySwitchesBothDirectionsWithoutChangingSystemSettings() {
        var values = EnvironmentValues()
        values.islandAuditAccessibility = .init(reduceTransparency: true, reduceMotion: true, increasedContrast: true)
        #expect(values.islandReduceTransparency && values.islandSystemReduceMotion)
        #expect(values.islandContrast == .increased)
        values.islandAuditAccessibility = .init(reduceTransparency: false, reduceMotion: false, increasedContrast: false)
        #expect(!values.islandReduceTransparency && !values.islandSystemReduceMotion)
        #expect(values.islandContrast == .standard)
        let host = FirstMouseHostingView(rootView: Color.clear)
        #expect(!host.needsPanelToBecomeKey)
        #expect(host.acceptsFirstMouse(for: nil))
    }
}
