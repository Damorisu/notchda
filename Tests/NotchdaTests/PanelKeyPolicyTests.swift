import AppKit
import Testing
@testable import Notchda

@Test func keyInputConditions() {
    for mask in 0..<8 {
        #expect(PanelKeyPolicy.allows(textInput: mask & 1 != 0, timerEditing: mask & 2 != 0, keyboardNavigation: mask & 4 != 0) == (mask != 0))
    }
}

@Test func textInputRegionsRespectCoordinatesAndVisibility() {
    _ = NSApplication.shared
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.borderless], backing: .buffered, defer: false)
    let root = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
    let group = NSView(frame: NSRect(x: 100, y: 20, width: 200, height: 100))
    let marker = TextInputRegion.Marker(frame: NSRect(x: 10, y: 10, width: 120, height: 24))
    window.contentView = root
    root.addSubview(group)
    group.addSubview(marker)
    #expect(TextInputRegion.contains(NSPoint(x: 115, y: 35), in: root))
    #expect(!TextInputRegion.contains(NSPoint(x: 105, y: 35), in: root))
    group.isHidden = true
    #expect(!TextInputRegion.contains(NSPoint(x: 115, y: 35), in: root))
    group.isHidden = false
    group.alphaValue = 0
    #expect(!TextInputRegion.contains(NSPoint(x: 115, y: 35), in: root))
    #expect(marker.hitTest(NSPoint(x: 5, y: 5)) == nil)
    withExtendedLifetime(window) {}
}

@Test func searchSessionSurvivesTimerObserverAndEndsExplicitly() async throws {
    _ = NSApplication.shared
    let model = ReadmeDemo.makeModel(scene: .controls)
    let controller = NotchPanelController(model: model)
    defer { withExtendedLifetime(controller) {} }
    let panel = try #require(NSApp.windows.compactMap { $0 as? NotchPanel }.first { $0.model === model })
    model.timer.beginTimeTextEditing()
    try #require(await eventually { panel.inputFocus == .timer })
    panel.inputFocus = .search
    panel.keyInputAllowed = false
    model.timer.cancelTimeTextEditing()
    // Only the controller's timer observer can restore this permission.
    #expect(await eventually { panel.keyInputAllowed })
    #expect(panel.inputFocus == .search)
    panel.endInputSession()
    #expect(panel.inputFocus == .none)
    #expect(!panel.keyInputAllowed)
}

@Test func textSessionKeepsKeyEligibilityAcrossTransientPolicyUpdates() {
    _ = NSApplication.shared
    let model = ReadmeDemo.makeModel(scene: .controls)
    let panel = NotchPanel(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
    panel.model = model
    model.presentation = .expanded
    for focus: PanelInputFocus in [.search, .timer] {
        panel.inputFocus = focus
        panel.keyInputAllowed = false
        #expect(panel.canBecomeKey)
        model.keyboardNavigation = true
        panel.endInputSession()
        #expect(!panel.canBecomeKey)
        #expect(!model.keyboardNavigation)
    }
    panel.inputFocus = .search
    model.presentation = .collapsed
    #expect(!panel.canBecomeKey)
}
