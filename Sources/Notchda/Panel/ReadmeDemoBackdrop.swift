import AppKit

/// Kept alive by the app delegate for the entire recording.
final class ReadmeDemoBackdrop: NSWindow {
    init(geometry: NotchGeometry, style: String = "art") {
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
        isOpaque = style != "none"
        backgroundColor = .clear
        let backdrop = ReadmeDemoBackdropView()
        backdrop.style = style
        backdrop.notchSize = geometry.hasPhysicalNotch ? NSSize(width: geometry.physicalNotchWidth, height: geometry.physicalNotchHeight) : .zero
        contentView = backdrop
        orderFrontRegardless()
    }
}

private final class ReadmeDemoBackdropView: NSView {
    var style = "art"
    var notchSize = NSSize.zero

    override func draw(_ dirtyRect: NSRect) {
        NSColor(calibratedRed: 0.025, green: 0.03, blue: 0.045, alpha: 1).setFill()
        if style != "none" { bounds.fill() }
        if style == "light" {
            NSColor.white.setFill(); bounds.fill()
            NSColor(white: 0.75, alpha: 1).setFill()
            for y in stride(from: 20, to: 360, by: 18) {
                NSRect(x: 30, y: y, width: 740, height: 2).fill()
            }
        }
        // Broad radial falloffs approximate heavily blurred circles without an image.
        // Peak luminance stays below 0.06, preserving 4.5:1 for secondary text.
        let clouds: [(CGFloat, CGFloat, CGFloat, NSColor)] = [
            (0.13, 0.65, 0.62, NSColor(calibratedRed: 0.02, green: 0.30, blue: 0.29, alpha: 1)),
            (0.57, 0.92, 0.56, NSColor(calibratedRed: 0.24, green: 0.10, blue: 0.34, alpha: 1)),
            (0.90, 0.28, 0.56, NSColor(calibratedRed: 0.36, green: 0.16, blue: 0.065, alpha: 1)),
            (0.37, 0.02, 0.45, NSColor(calibratedRed: 0.025, green: 0.19, blue: 0.25, alpha: 1))
        ]
        for (x, y, radius, color) in clouds where style == "art" {
            let center = NSPoint(x: bounds.width * x, y: bounds.height * y)
            NSGradient(colorsAndLocations:
                (color.withAlphaComponent(0.65), 0),
                (color.withAlphaComponent(0.42), 0.3),
                (color.withAlphaComponent(0.12), 0.65),
                (color.withAlphaComponent(0), 1))?
                .draw(fromCenter: center, radius: 0, toCenter: center,
                      radius: bounds.width * radius, options: [])
        }
        if notchSize.width > 0 {
            let rect = NSRect(x: bounds.midX - notchSize.width / 2,
                              y: bounds.maxY - notchSize.height, width: notchSize.width,
                              height: notchSize.height + 12)
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 12, yRadius: 12).fill()
        }
    }
}
