import AppKit
import Foundation

guard CommandLine.arguments.count == 2 else {
    fputs("usage: render-icon.swift OUTPUT_ICNS\n", stderr)
    exit(2)
}

let outputURL = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: false)
try FileManager.default.createDirectory(
    at: outputURL.deletingLastPathComponent(),
    withIntermediateDirectories: true
)

// Modern ICNS stores PNG payloads under size-specific four-character codes.
let chunks: [(String, CGFloat)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("icp6", 64),
    ("ic07", 128),
    ("ic08", 256),
    ("ic09", 512),
    ("ic10", 1024),
    ("ic11", 32),
    ("ic12", 64),
    ("ic13", 256),
    ("ic14", 512)
]

func render(size: CGFloat) -> Data? {
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: Int(size),
        pixelsHigh: Int(size),
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ), let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
        return nil
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    defer { NSGraphicsContext.restoreGraphicsState() }
    context.imageInterpolation = .high
    let canvas = NSRect(x: 0, y: 0, width: size, height: size)
    NSColor.clear.setFill()
    canvas.fill()

    let scale = size / 1024
    func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
        NSPoint(x: x * scale, y: y * scale)
    }

    // A sampled superellipse preserves continuous curvature at every size.
    let screen = NSBezierPath()
    for step in 0...720 {
        let angle = CGFloat(step) * .pi * 2 / 720
        let c = cos(angle)
        let s = sin(angle)
        let x = 512 + 412 * (c < 0 ? -1 : 1) * pow(abs(c), 0.5)
        let y = 512 + 412 * (s < 0 ? -1 : 1) * pow(abs(s), 0.5)
        if step == 0 { screen.move(to: point(x, y)) }
        else { screen.line(to: point(x, y)) }
    }
    screen.close()
    let bottom = NSColor(calibratedRed: 0.065, green: 0.075, blue: 0.095, alpha: 1)
    let top = NSColor(calibratedRed: 0.105, green: 0.12, blue: 0.15, alpha: 1)
    NSGradient(starting: bottom, ending: top)?.draw(in: screen, angle: 90)
    NSColor.white.withAlphaComponent(0.10).setStroke()
    screen.lineWidth = max(0.5, scale)
    screen.stroke()

    NSGraphicsContext.saveGraphicsState()
    screen.addClip()
    let island = NSBezierPath()
    island.move(to: point(274, 924))
    island.line(to: point(750, 924))
    island.curve(to: point(702, 876), controlPoint1: point(702, 924), controlPoint2: point(702, 924))
    island.line(to: point(702, 752))
    island.curve(to: point(642, 692), controlPoint1: point(702, 719), controlPoint2: point(675, 692))
    island.line(to: point(382, 692))
    island.curve(to: point(322, 752), controlPoint1: point(349, 692), controlPoint2: point(322, 719))
    island.line(to: point(322, 876))
    island.curve(to: point(274, 924), controlPoint1: point(322, 924), controlPoint2: point(322, 924))
    island.close()
    NSColor.black.setFill()
    island.fill()

    NSColor.white.setFill()
    if size <= 32 {
        // Snap the small waveform to whole pixels so its bars survive downsampling.
        let heights: [CGFloat] = size == 16 ? [1, 3, 2] : [2, 4, 3, 2]
        let spacing: CGFloat = size == 16 ? 1 : 2
        let startX = floor((size - (CGFloat(heights.count - 1) * spacing + 1)) / 2)
        for (index, height) in heights.enumerated() {
            NSRect(x: startX + CGFloat(index) * spacing,
                   y: floor(802 * scale - height / 2), width: 1, height: height).fill()
        }
    } else {
        for (index, height) in [CGFloat(54), 100, 78, 42].enumerated() {
            let bar = NSRect(x: (446 + CGFloat(index) * 36) * scale,
                             y: (802 - height / 2) * scale,
                             width: 24 * scale, height: height * scale)
            NSBezierPath(roundedRect: bar, xRadius: 12 * scale, yRadius: 12 * scale).fill()
        }
    }

    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])
}

extension Data {
    mutating func appendFourCharacterCode(_ value: String) {
        append(contentsOf: value.utf8)
    }

    mutating func appendBigEndian(_ value: UInt32) {
        var encoded = value.bigEndian
        Swift.withUnsafeBytes(of: &encoded) { append(contentsOf: $0) }
    }
}

var encodedChunks = Data()
for (type, size) in chunks {
    guard let png = render(size: size) else {
        fputs("failed to render \(type)\n", stderr)
        exit(1)
    }
    encodedChunks.appendFourCharacterCode(type)
    encodedChunks.appendBigEndian(UInt32(png.count + 8))
    encodedChunks.append(png)
}

var icns = Data()
icns.appendFourCharacterCode("icns")
icns.appendBigEndian(UInt32(encodedChunks.count + 8))
icns.append(encodedChunks)
try icns.write(to: outputURL)

// Optional preview keeps the full-resolution rendering beside its small silhouette.
if let previewPath = ProcessInfo.processInfo.environment["ICON_PREVIEW_PATH"],
   let large = render(size: 1024), let small = render(size: 32),
   let largeImage = NSImage(data: large), let smallImage = NSImage(data: small),
   let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1120, pixelsHigh: 1024,
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                 isPlanar: false, colorSpaceName: .deviceRGB,
                                 bytesPerRow: 0, bitsPerPixel: 0),
   let context = NSGraphicsContext(bitmapImageRep: bitmap) {
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    NSColor(calibratedWhite: 0.22, alpha: 1).setFill()
    NSRect(x: 0, y: 0, width: 1120, height: 1024).fill()
    largeImage.draw(in: NSRect(x: 0, y: 0, width: 1024, height: 1024))
    smallImage.draw(in: NSRect(x: 1056, y: 496, width: 32, height: 32))
    NSGraphicsContext.restoreGraphicsState()
    let url = URL(fileURLWithPath: previewPath)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try bitmap.representation(using: .png, properties: [:])?.write(to: url)
}
