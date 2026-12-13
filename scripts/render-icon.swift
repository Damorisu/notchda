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

    /// A sampled superellipse keeps continuous curvature at every size; it matches the system icon outline.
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

    func roundedRect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, radius: CGFloat) -> CGPath {
        CGPath(roundedRect: CGRect(origin: point(x, y), size: CGSize(width: width * scale, height: height * scale)),
               cornerWidth: radius * scale, cornerHeight: radius * scale, transform: nil)
    }
}

/// Fills a path, or strokes it when `lineWidth` is given, with a linear gradient.
func paint(_ context: CGContext, _ path: CGPath, _ fill: CGGradient, from start: CGPoint, to end: CGPoint,
           lineWidth: CGFloat? = nil) {
    context.saveGState()
    context.addPath(path)
    if let lineWidth {
        context.setLineWidth(lineWidth)
        context.replacePathWithStrokedPath()
    }
    context.clip()
    context.drawLinearGradient(fill, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    context.restoreGState()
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

/// Draws into a separate layer, blurs it on the CPU, and composites it: soft shadows and glows without banding.
/// vImage needs no GPU, so sandboxed builds render the same pixels.
func blurred(_ context: CGContext, pixels: Int, sigma: CGFloat, alpha: CGFloat, draw: (CGContext) -> Void) {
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
            fputs("failed to blur the icon (\(error))\n", stderr)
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
    let accent = gradient([color(0xFFB35C), color(0xFF5E8A), color(0x9B6BFF)])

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

    // Background: a diagonal blue-to-magenta field lit from the upper left.
    context.drawLinearGradient(gradient([color(0x2F6BFF), color(0x6A4BFF), color(0xC04BE8)], [0, 0.55, 1]),
                               start: canvas.point(140, 940), end: canvas.point(900, 90), options: [])
    for (x, y, radius, tint) in [(300.0, 860.0, 620.0, color(0xFFFFFF, 0.28)), (860, 160, 520, color(0xFF7AC8, 0.35))]
        as [(CGFloat, CGFloat, CGFloat, CGColor)] {
        let center = canvas.point(x, y)
        context.drawRadialGradient(gradient([tint, tint.copy(alpha: 0)!]), startCenter: center, startRadius: 0,
                                   endCenter: center, endRadius: radius * k, options: [])
    }

    // The island, as the notch shows it while music plays: artwork on the left, sound on the right.
    let island = compact
        ? canvas.roundedRect(132, 382, 760, 260, radius: 130)
        : canvas.roundedRect(152, 397, 720, 230, radius: 115)
    if size >= 64 {
        blurred(context, pixels: pixels, sigma: 32 * k, alpha: 0.45) {
            $0.translateBy(x: 0, y: -24 * k)
            $0.addPath(island)
            $0.setFillColor(color(0x000000))
            $0.fillPath()
        }
    }
    paint(context, island, gradient([color(0x22222A), color(0x050507), color(0x000000)], [0, 0.5, 1]),
          from: canvas.point(0, 627), to: canvas.point(0, 397))

    if compact {
        // Fewer, thicker marks stay legible at 16 and 32 pixels.
        paint(context, canvas.roundedRect(222, 437, 150, 150, radius: 40), accent,
              from: canvas.point(222, 587), to: canvas.point(372, 437))
        for (index, height) in [CGFloat(90), 170, 110].enumerated() {
            paint(context, canvas.roundedRect(560 + CGFloat(index) * 100, 512 - height / 2, 60, height, radius: 30), accent,
                  from: canvas.point(560, 0), to: canvas.point(820, 0))
        }
    } else {
        // Glass: a soft sheen over the upper half and a bright upper rim.
        paint(context, island, gradient([color(0xFFFFFF, 0.14), color(0xFFFFFF, 0)]),
              from: canvas.point(0, 627), to: canvas.point(0, 512))
        paint(context, island, gradient([color(0xFFFFFF, 0.42), color(0xFFFFFF, 0.06), color(0xFFFFFF, 0.16)]),
              from: canvas.point(0, 627), to: canvas.point(0, 397), lineWidth: 5 * k)

        let artwork = canvas.roundedRect(212, 447, 130, 130, radius: 36)
        let artworkStart = canvas.point(212, 577), artworkEnd = canvas.point(342, 447)
        blurred(context, pixels: pixels, sigma: 18 * k, alpha: 0.55) {
            paint($0, artwork, accent, from: artworkStart, to: artworkEnd)
        }
        paint(context, artwork, accent, from: artworkStart, to: artworkEnd)
        paint(context, artwork, gradient([color(0xFFFFFF, 0.35), color(0xFFFFFF, 0)]),
              from: canvas.point(0, 577), to: canvas.point(0, 512))
        for (index, height) in [CGFloat(64), 118, 168, 104, 56].enumerated() {
            paint(context, canvas.roundedRect(556 + CGFloat(index) * 48, 512 - height / 2, 28, height, radius: 14), accent,
                  from: canvas.point(556, 0), to: canvas.point(776, 0))
        }
    }

    // Glass sheen across the top and a hairline edge.
    context.drawLinearGradient(gradient([color(0xFFFFFF, 0.12), color(0xFFFFFF, 0)]),
                               start: canvas.point(0, 924), end: canvas.point(0, 700), options: [])
    context.restoreGState()
    context.addPath(body)
    context.setLineWidth(max(0.5, 2 * k))
    context.setStrokeColor(color(0xFFFFFF, 0.16))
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
