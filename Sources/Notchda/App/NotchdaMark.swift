import AppKit

/// The app icon's island as a monochrome template: a capsule with the artwork and sound marks cut out.
enum NotchdaMark {
    /// Drawn at 22 × 11 points.
    static func image() -> NSImage {
        let image = NSImage(size: NSSize(width: 22, height: 11), flipped: false) { rect in
            let unit = rect.height / 11
            func rounded(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ radius: CGFloat) -> NSBezierPath {
                NSBezierPath(roundedRect: NSRect(x: x * unit, y: y * unit, width: width * unit, height: height * unit),
                             xRadius: radius * unit, yRadius: radius * unit)
            }
            let mark = rounded(0, 0, 22, 11, 5.5)
            mark.append(rounded(3, 3, 5, 5, 1.5))
            // Whole-point edges keep the marks sharp on 1x displays.
            for (index, barHeight) in [CGFloat(3), 7, 5].enumerated() {
                mark.append(rounded(12 + CGFloat(index) * 3, 5.5 - barHeight / 2, 2, barHeight, 1))
            }
            mark.windingRule = .evenOdd
            NSColor.black.setFill()
            mark.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Notchda"
        return image
    }
}
