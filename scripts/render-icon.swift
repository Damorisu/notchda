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
    let bottom = NSColor(calibratedRed: 0.12, green: 0.14, blue: 0.18, alpha: 1)
    let top = NSColor(calibratedRed: 0.19, green: 0.22, blue: 0.28, alpha: 1)
    NSGradient(starting: bottom, ending: top)?.draw(in: screen, angle: 90)
    NSColor.white.withAlphaComponent(0.10).setStroke()
    screen.lineWidth = max(0.5, scale)
    screen.stroke()

    NSGraphicsContext.saveGraphicsState()
    screen.addClip()
    let island = NSBezierPath()
    island.move(to: point(132, 924))
    island.line(to: point(892, 924))
    island.curve(to: point(842, 824), controlPoint1: point(842, 924), controlPoint2: point(842, 924))
    island.line(to: point(842, 390))
    island.curve(to: point(742, 270), controlPoint1: point(842, 320), controlPoint2: point(802, 270))
    island.line(to: point(282, 270))
    island.curve(to: point(182, 390), controlPoint1: point(222, 270), controlPoint2: point(182, 320))
    island.line(to: point(182, 824))
    island.curve(to: point(132, 924), controlPoint1: point(182, 924), controlPoint2: point(182, 924))
    island.close()
    NSColor.black.setFill()
    island.fill()

    NSColor.white.setFill()
    // The 480 × 400 waveform occupies 58% × 49% of the 824-point body.
    // Pixel-aligned, two-pixel bars retain that weight at the smallest sizes.
    if size <= 32 {
        let heights: [CGFloat] = size == 16 ? [4, 6, 5, 3] : [7, 13, 10, 6]
        let width: CGFloat = size == 16 ? 2 : 3
        let spacing: CGFloat = size == 16 ? 2 : 4
        let startX = floor((size - (3 * spacing + width)) / 2)
        for (index, height) in heights.enumerated() {
            let bar = NSRect(x: startX + CGFloat(index) * spacing,
                             y: floor(590 * scale - height / 2), width: width, height: height)
            NSBezierPath(roundedRect: bar, xRadius: width / 2, yRadius: width / 2).fill()
        }
    } else {
        for (index, height) in [CGFloat(220), 400, 310, 180].enumerated() {
            let bar = NSRect(x: (272 + CGFloat(index) * 132) * scale,
                             y: (590 - height / 2) * scale,
                             width: 84 * scale, height: height * scale)
            NSBezierPath(roundedRect: bar, xRadius: 42 * scale, yRadius: 42 * scale).fill()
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

// Compare native-size silhouettes against the system Music icon.
if let previewPath = ProcessInfo.processInfo.environment["ICON_PREVIEW_PATH"],
   let musicPath = ProcessInfo.processInfo.environment["ICON_REFERENCE_PATH"],
   let music = NSImage(contentsOfFile: musicPath),
   let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2200, pixelsHigh: 1240,
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                 isPlanar: false, colorSpaceName: .deviceRGB,
                                 bytesPerRow: 0, bitsPerPixel: 0),
   let context = NSGraphicsContext(bitmapImageRep: bitmap) {
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    NSColor(calibratedWhite: 0.22, alpha: 1).setFill()
    NSRect(x: 0, y: 0, width: 2200, height: 1240).fill()
    for (column, image) in [NSImage(data: render(size: 1024)!)!, music].enumerated() {
        let x = CGFloat(column) * 1100
        image.draw(in: NSRect(x: x, y: 200, width: 1024, height: 1024))
        for (size, offset) in [(CGFloat(128), CGFloat(350)), (CGFloat(32), CGFloat(550))] {
            let thumbnail = column == 0 ? NSImage(data: render(size: size)!)! : music
            thumbnail.draw(in: NSRect(x: x + offset, y: 32, width: size, height: size))
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    let url = URL(fileURLWithPath: previewPath)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try bitmap.representation(using: .png, properties: [:])?.write(to: url)
}
