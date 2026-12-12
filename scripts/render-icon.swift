import Accelerate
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

let space = CGColorSpace(name: CGColorSpace.displayP3)!

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [
        CGFloat((hex >> 16) & 255) / 255,
        CGFloat((hex >> 8) & 255) / 255,
        CGFloat(hex & 255) / 255,
        alpha
    ])!
}

func gradient(_ colors: [CGColor], _ locations: [CGFloat]? = nil) -> CGGradient {
    CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locations)!
}

func makeContext(_ pixels: Int) -> CGContext {
    CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
              space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

/// Everything below is laid out on Apple's 1024-point grid: an 824-point body with 100-point margins.
struct Canvas {
    let scale: CGFloat

    func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: x * scale, y: y * scale)
    }

    /// A sampled superellipse keeps continuous curvature at every size.
    var body: CGPath {
        let path = CGMutablePath()
        for step in 0...720 {
            let angle = CGFloat(step) * .pi * 2 / 720
            let c = cos(angle), s = sin(angle)
            let x = 512 + 412 * (c < 0 ? -1 : 1) * pow(abs(c), 0.4)
            let y = 512 + 412 * (s < 0 ? -1 : 1) * pow(abs(s), 0.4)
            step == 0 ? path.move(to: point(x, y)) : path.addLine(to: point(x, y))
        }
        path.closeSubpath()
        return path
    }

    /// The hardware notch hangs from the top edge; concave ears blend it into the bezel.
    func notch(from left: CGFloat, to right: CGFloat, bottom: CGFloat, ear: CGFloat, corner: CGFloat) -> CGPath {
        let top: CGFloat = 924
        let path = CGMutablePath()
        path.move(to: point(left - ear, top + 40))
        path.addLine(to: point(left - ear, top))
        path.addQuadCurve(to: point(left, top - ear), control: point(left, top))
        path.addLine(to: point(left, bottom + corner))
        path.addQuadCurve(to: point(left + corner, bottom), control: point(left, bottom))
        path.addLine(to: point(right - corner, bottom))
        path.addQuadCurve(to: point(right, bottom + corner), control: point(right, bottom))
        path.addLine(to: point(right, top - ear))
        path.addQuadCurve(to: point(right + ear, top), control: point(right, top))
        path.addLine(to: point(right + ear, top + 40))
        path.closeSubpath()
        return path
    }

    /// A sound line that swells in the middle and settles at both ends.
    func wave(from left: CGFloat, to right: CGFloat, center: CGFloat, amplitude: CGFloat, phase: CGFloat) -> CGPath {
        let path = CGMutablePath()
        for step in 0...240 {
            let t = CGFloat(step) / 240
            let envelope = pow(sin(.pi * t), 1.6) * (0.75 + 0.25 * sin(.pi * 2.6 * t + 0.7))
            let y = center + amplitude * envelope * sin(.pi * 4.4 * t + phase)
            step == 0 ? path.move(to: point(left + (right - left) * t, y))
                      : path.addLine(to: point(left + (right - left) * t, y))
        }
        return path
    }
}

let lineColors = [color(0x5CE1FF), color(0x8B7CFF), color(0xFF6FB5), color(0xFFB36B)]

func strokeHorizontally(_ context: CGContext, _ path: CGPath, width: CGFloat, colors: [CGColor],
                        from left: CGFloat, to right: CGFloat, alpha: CGFloat = 1) {
    context.saveGState()
    context.addPath(path)
    context.setLineWidth(width)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.replacePathWithStrokedPath()
    context.clip()
    context.setAlpha(alpha)
    let stops = colors.count == 1 ? [colors[0], colors[0]] : colors
    context.drawLinearGradient(gradient(stops), start: CGPoint(x: left, y: 0), end: CGPoint(x: right, y: 0),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    context.restoreGState()
}

func radialGlow(_ context: CGContext, _ canvas: Canvas, x: CGFloat, y: CGFloat, radius: CGFloat, tint: CGColor) {
    let center = canvas.point(x, y)
    context.drawRadialGradient(
        gradient([tint, tint.copy(alpha: tint.alpha * 0.45)!, tint.copy(alpha: 0)!], [0, 0.45, 1]),
        startCenter: center, startRadius: 0, endCenter: center, endRadius: radius * canvas.scale, options: []
    )
}

/// Box widths whose three passes approximate a Gaussian of the given sigma.
func boxWidths(sigma: CGFloat) -> [Int] {
    let ideal = (12 * sigma * sigma / 3 + 1).squareRoot()
    var lower = Int(ideal)
    if lower % 2 == 0 { lower -= 1 }
    lower = max(1, lower)
    let wl = CGFloat(lower)
    let lowerCount = Int(((12 * sigma * sigma - 3 * wl * wl - 12 * wl - 9) / (-4 * wl - 4)).rounded())
    return (0..<3).map { $0 < lowerCount ? lower : lower + 2 }
}

/// Draws into a separate layer, blurs it on the CPU, and composites it: a smooth bloom without banding.
/// vImage needs no GPU, so sandboxed builds render the same glow.
func bloom(_ context: CGContext, pixels: Int, sigma: CGFloat, alpha: CGFloat, draw: (CGContext) -> Void) {
    let layers = [makeContext(pixels), makeContext(pixels)]
    draw(layers[0])
    var buffers = layers.map {
        vImage_Buffer(data: $0.data, height: vImagePixelCount(pixels), width: vImagePixelCount(pixels), rowBytes: $0.bytesPerRow)
    }
    var current = 0
    for width in boxWidths(sigma: sigma) {
        let error = vImageBoxConvolve_ARGB8888(&buffers[current], &buffers[1 - current], nil, 0, 0,
                                               UInt32(width), UInt32(width), nil, vImage_Flags(kvImageEdgeExtend))
        guard error == kvImageNoError else {
            fputs("failed to blur the icon glow (\(error))\n", stderr)
            exit(1)
        }
        current = 1 - current
    }
    context.saveGState()
    context.setAlpha(alpha)
    context.draw(layers[current].makeImage()!, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
    context.restoreGState()
}

func render(size: CGFloat) -> Data? {
    let pixels = Int(size)
    let context = makeContext(pixels)
    let canvas = Canvas(scale: size / 1024)
    let k = canvas.scale
    let compact = size <= 32
    let body = canvas.body

    if size >= 64 {
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 24 * k, color: color(0x000000, 0.38))
        context.addPath(body)
        context.setFillColor(color(0x000000))
        context.fillPath()
        context.restoreGState()
    }

    context.saveGState()
    context.addPath(body)
    context.clip()

    // Dusk: night at the notch, warm light at the far edge, like the panel's own gradient.
    context.drawLinearGradient(
        gradient([color(0x07060F), color(0x1C1646), color(0x5B2A86), color(0xD9467F), color(0xFF8A5B), color(0xFFD08A)],
                 [0, 0.30, 0.55, 0.76, 0.90, 1]),
        start: canvas.point(0, 924), end: canvas.point(0, 100), options: []
    )
    radialGlow(context, canvas, x: 250, y: 300, radius: 380, tint: color(0x48C8FF, 0.30))
    radialGlow(context, canvas, x: 820, y: 360, radius: 340, tint: color(0xFF4FA3, 0.28))
    radialGlow(context, canvas, x: 512, y: 110, radius: 420, tint: color(0xFFE0A0, 0.45))
    context.drawLinearGradient(
        gradient([color(0x000000, 0.90), color(0x000000, 0.45), color(0x000000, 0)], [0, 0.5, 1]),
        start: canvas.point(0, 924), end: canvas.point(0, 380), options: []
    )
    if size >= 128 {
        let stars: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (214, 846, 4.5, 0.85), (300, 742, 3, 0.55), (760, 860, 3.5, 0.7), (842, 728, 5, 0.8),
            (688, 700, 2.5, 0.45), (176, 700, 2.5, 0.5), (420, 680, 2.2, 0.4)
        ]
        for (x, y, radius, alpha) in stars {
            context.setFillColor(color(0xFFFFFF, alpha))
            context.fillEllipse(in: CGRect(origin: canvas.point(x - radius, y - radius),
                                           size: CGSize(width: 2 * radius * k, height: 2 * radius * k)))
        }
    }

    // The notch, with a faint rim where the light below reaches its edge.
    let notch = compact
        ? canvas.notch(from: 352, to: 672, bottom: 790, ear: 34, corner: 60)
        : canvas.notch(from: 372, to: 652, bottom: 808, ear: 30, corner: 56)
    context.addPath(notch)
    context.setFillColor(color(0x000000))
    context.fillPath()
    if !compact {
        context.saveGState()
        context.addPath(notch)
        context.setLineWidth(6 * k)
        context.replacePathWithStrokedPath()
        context.clip()
        context.drawLinearGradient(gradient([color(0xFFFFFF, 0), color(0xFFFFFF, 0.28)]),
                                   start: canvas.point(0, 900), end: canvas.point(0, 805), options: [])
        context.restoreGState()
    }

    // The sound line: a soft echo, a blurred bloom, the colored line and a bright core.
    let left = 190 * k, right = 834 * k
    let line = canvas.wave(from: 190, to: 834, center: 500, amplitude: compact ? 120 : 130, phase: -0.6)
    if compact {
        strokeHorizontally(context, line, width: 2.2, colors: lineColors, from: left, to: right)
        strokeHorizontally(context, line, width: 1, colors: [color(0xFFFFFF)], from: left, to: right, alpha: 0.9)
    } else {
        let echo = canvas.wave(from: 230, to: 794, center: 500, amplitude: 80, phase: 0.5)
        strokeHorizontally(context, echo, width: 14 * k, colors: lineColors, from: left, to: right, alpha: 0.35)
        bloom(context, pixels: pixels, sigma: 46 * k, alpha: 0.9) {
            strokeHorizontally($0, line, width: 60 * k, colors: lineColors, from: left, to: right)
        }
        bloom(context, pixels: pixels, sigma: 16 * k, alpha: 0.8) {
            strokeHorizontally($0, line, width: 40 * k, colors: lineColors, from: left, to: right)
        }
        strokeHorizontally(context, line, width: 34 * k, colors: lineColors, from: left, to: right)
        strokeHorizontally(context, line, width: 11 * k, colors: [color(0xFFFFFF)], from: left, to: right, alpha: 0.85)
    }

    // Glass sheen across the top and a hairline edge.
    context.drawLinearGradient(gradient([color(0xFFFFFF, 0.10), color(0xFFFFFF, 0)]),
                               start: canvas.point(0, 924), end: canvas.point(0, 640), options: [])
    context.restoreGState()
    context.addPath(body)
    context.setLineWidth(max(0.5, 2 * k))
    context.setStrokeColor(color(0xFFFFFF, 0.14))
    context.strokePath()
    return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])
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
