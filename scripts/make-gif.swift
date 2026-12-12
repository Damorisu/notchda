#!/usr/bin/env swift
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

// Sample from time zero so the recording's opening hold remains intact.
func makeGIF() async throws {
    let args = Array(CommandLine.arguments.dropFirst())
    guard (2...4).contains(args.count),
          let width = Int(args.count > 2 ? args[2] : "720"), width > 0,
          let fps = Int(args.count > 3 ? args[3] : "15"), (1...50).contains(fps) else {
        fputs("usage: make-gif INPUT.mov OUTPUT.gif [WIDTH=720] [FPS=15]\n", stderr)
        exit(2)
    }
    let asset = AVURLAsset(url: URL(fileURLWithPath: args[0]))
    let duration = try await asset.load(.duration).seconds
    guard duration.isFinite, duration > 0 else {
        throw NSError(domain: "MakeGIF", code: 1, userInfo: [NSLocalizedDescriptionKey: "Recording has no duration"])
    }
    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    // README captures use a shared 800×360 canvas. Normalize every frame explicitly.
    let height = max(1, Int((Double(width) * 360 / 800).rounded()))
    generator.requestedTimeToleranceBefore = .zero
    generator.requestedTimeToleranceAfter = .zero
    let count = Int(ceil(duration * Double(fps)))
    let output = URL(fileURLWithPath: args[1])
    let temporary = output.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).gif")
    defer { try? FileManager.default.removeItem(at: temporary) }
    guard let destination = CGImageDestinationCreateWithURL(temporary as CFURL, UTType.gif.identifier as CFString, count, nil) else {
        throw NSError(domain: "MakeGIF", code: 2, userInfo: [NSLocalizedDescriptionKey: "Cannot create GIF destination"])
    }
    CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
    for index in 0..<count {
        let time = CMTime(seconds: Double(index) / Double(fps), preferredTimescale: 60000)
        let frame = try await generator.image(at: time).image
        try autoreleasepool {
            guard let context = CGContext(data: nil, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                throw NSError(domain: "MakeGIF", code: 4, userInfo: [NSLocalizedDescriptionKey: "Cannot allocate frame canvas"])
            }
            context.interpolationQuality = .high
            context.draw(frame, in: CGRect(x: 0, y: 0, width: width, height: height))
            guard let normalized = context.makeImage() else {
                throw NSError(domain: "MakeGIF", code: 5, userInfo: [NSLocalizedDescriptionKey: "Cannot resize frame"])
            }
            // GIF delays are centiseconds; alternate rounded boundaries to preserve timing.
            let start = (Double(index) * 100 / Double(fps)).rounded()
            let end = (Double(index + 1) * 100 / Double(fps)).rounded()
            let delay = (end - start) / 100
            CGImageDestinationAddImage(destination, normalized, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay, kCGImagePropertyGIFUnclampedDelayTime: delay]] as CFDictionary)
        }
    }
    guard CGImageDestinationFinalize(destination) else {
        throw NSError(domain: "MakeGIF", code: 3, userInfo: [NSLocalizedDescriptionKey: "GIF encoding failed"])
    }
    try Data(contentsOf: temporary).write(to: output, options: .atomic)
    print("\(output.lastPathComponent): \(count) frames, \(width)×\(height)px, \(fps)fps")
}

do {
    try await makeGIF()
} catch {
    fputs("GIF conversion failed: \(error)\n", stderr)
    exit(1)
}
