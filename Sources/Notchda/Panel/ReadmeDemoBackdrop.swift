import AppKit

/// Kept alive by the app delegate for the entire recording.
final class ReadmeDemoBackdrop: NSWindow {
    init(geometry: NotchGeometry) {
        let screen = geometry.screenFrame
        // Shared by every scene and scripts/record-readme-gifs.sh. The tallest
        // body is Home (238 pt); reserve the header and shadow below it.
        let canvas = NSSize(width: 800, height: 360)
        super.init(contentRect: NSRect(x: screen.midX - canvas.width / 2, y: screen.maxY - canvas.height, width: canvas.width, height: canvas.height),
                   styleMask: .borderless, backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        ignoresMouseEvents = true
        hasShadow = false
        isOpaque = true
        contentView = ReadmeDemoBackdropView()
        orderFrontRegardless()
    }
}

private final class ReadmeDemoBackdropView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSGradient(starting: NSColor(calibratedRed: 0.06, green: 0.07, blue: 0.10, alpha: 1),
                   ending: NSColor(calibratedRed: 0.11, green: 0.13, blue: 0.18, alpha: 1))?
            .draw(in: bounds, angle: 90)
    }
}
