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

    let outer = canvas.insetBy(dx: size * 0.075, dy: size * 0.075)
    let outerPath = NSBezierPath(roundedRect: outer, xRadius: size * 0.22, yRadius: size * 0.22)
    NSColor.black.setFill()
    outerPath.fill()

    NSColor.white.withAlphaComponent(0.10).setStroke()
    outerPath.lineWidth = max(1, size * 0.008)
    outerPath.stroke()

    let islandRect = NSRect(
        x: size * 0.18,
        y: size * 0.39,
        width: size * 0.64,
        height: size * 0.29
    )
    let island = NSBezierPath(roundedRect: islandRect, xRadius: size * 0.145, yRadius: size * 0.145)
    NSColor(calibratedWhite: 0.11, alpha: 1).setFill()
    island.fill()

    let glowRect = NSRect(x: size * 0.245, y: size * 0.43, width: size * 0.13, height: size * 0.13)
    let glow = NSBezierPath(ovalIn: glowRect)
    NSColor(calibratedRed: 1, green: 0.08, blue: 0.08, alpha: 1).setFill()
    glow.fill()

    let line = NSBezierPath()
    line.move(to: NSPoint(x: size * 0.46, y: size * 0.535))
    line.line(to: NSPoint(x: size * 0.72, y: size * 0.535))
    line.lineCapStyle = .round
    line.lineWidth = size * 0.042
    NSColor.white.withAlphaComponent(0.88).setStroke()
    line.stroke()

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
