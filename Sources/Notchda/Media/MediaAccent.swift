import AppKit
import Observation
import CryptoKit
import Darwin
import Foundation
import os
import ImageIO
import SwiftUI

/// RGB stored as values so SwiftUI can interpolate album colours without
/// rerunning artwork analysis in the waveform animation timeline.
nonisolated struct MediaAccent: Equatable, Sendable {
    let red: Double
    let green: Double
    let blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = min(max(red, 0), 1)
        self.green = min(max(green, 0), 1)
        self.blue = min(max(blue, 0), 1)
    }

    var color: Color {
        Color(red: red, green: green, blue: blue)
    }

    static func fallback(for sourceName: String) -> MediaAccent {
        switch sourceName.lowercased() {
        case let source where source.contains("youtube"):
            MediaAccent(red: 1.00, green: 0.23, blue: 0.31)
        case let source where source.contains("spotify"):
            MediaAccent(red: 0.12, green: 0.84, blue: 0.38)
        case let source where source.contains("apple music"):
            MediaAccent(red: 0.98, green: 0.29, blue: 0.48)
        default:
            MediaAccent(red: 0.39, green: 0.82, blue: 1.00)
        }
    }

    func mixed(with other: MediaAccent, otherFraction: Double) -> MediaAccent {
        let fraction = min(max(otherFraction, 0), 1)
        return MediaAccent(
            red: red * (1 - fraction) + other.red * fraction,
            green: green * (1 - fraction) + other.green * fraction,
            blue: blue * (1 - fraction) + other.blue * fraction
        )
    }

    /// Produces a representative colour from a bounded ImageIO thumbnail.
    /// Hue bucketing keeps black/white cover backgrounds from washing out a
    /// smaller but visually defining album colour.
    static func dominant(from artworkData: Data) -> MediaAccent? {
        guard !artworkData.isEmpty, artworkData.count <= 8 * 1_024 * 1_024,
              let source = CGImageSourceCreateWithData(artworkData as CFData, [
                kCGImageSourceShouldCache: false
              ] as CFDictionary),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 24,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary)
        else { return nil }

        let width = 24
        let height = 24
        let bytesPerPixel = 4
        let bytesPerRow = width * bytesPerPixel
        var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue
            | CGImageAlphaInfo.premultipliedLast.rawValue
        let rendered = pixels.withUnsafeMutableBytes { storage -> Bool in
            guard let context = CGContext(
                data: storage.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(thumbnail, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard rendered else { return nil }

        struct Bucket {
            var score = 0.0
            var red = 0.0
            var green = 0.0
            var blue = 0.0
            var samples = 0
        }

        var hueBuckets = Array(repeating: Bucket(), count: 18)
        var neutral = Bucket()

        for pixelIndex in 0..<(width * height) {
            let index = pixelIndex * bytesPerPixel
            let alpha = Double(pixels[index + 3]) / 255
            guard alpha > 0.45 else { continue }

            // The bitmap is premultiplied RGBA; recover the original colour
            // so translucent artwork edges are not classified as black.
            let red = min(Double(pixels[index]) / 255 / alpha, 1)
            let green = min(Double(pixels[index + 1]) / 255 / alpha, 1)
            let blue = min(Double(pixels[index + 2]) / 255 / alpha, 1)
            let maximum = max(red, green, blue)
            let minimum = min(red, green, blue)
            let chroma = maximum - minimum
            let saturation = maximum > 0 ? chroma / maximum : 0
            let luminance = 0.2126 * red + 0.7152 * green + 0.0722 * blue
            guard maximum > 0.075 else { continue }

            let x = Double(pixelIndex % width) / Double(width - 1)
            let y = Double(pixelIndex / width) / Double(height - 1)
            let edgeDistance = max(abs(x - 0.5), abs(y - 0.5)) * 2
            let centerWeight = 1 - 0.25 * min(edgeDistance, 1)
            let midtoneWeight = 0.62
                + 0.38 * (1 - min(abs(luminance - 0.52) / 0.52, 1))

            if saturation >= 0.16, chroma > 0 {
                let hue: Double
                if maximum == red {
                    hue = ((green - blue) / chroma).truncatingRemainder(dividingBy: 6) / 6
                } else if maximum == green {
                    hue = ((blue - red) / chroma + 2) / 6
                } else {
                    hue = ((red - green) / chroma + 4) / 6
                }
                let normalizedHue = hue < 0 ? hue + 1 : hue
                let bucketIndex = min(
                    Int(normalizedHue * Double(hueBuckets.count)),
                    hueBuckets.count - 1
                )
                let weight = alpha * centerWeight * midtoneWeight
                    * (0.18 + 0.82 * saturation * saturation)
                hueBuckets[bucketIndex].score += weight
                hueBuckets[bucketIndex].red += red * weight
                hueBuckets[bucketIndex].green += green * weight
                hueBuckets[bucketIndex].blue += blue * weight
                hueBuckets[bucketIndex].samples += 1
            } else {
                let brightPenalty = maximum > 0.96 ? 0.12 : 0.36
                let weight = alpha * centerWeight * midtoneWeight * brightPenalty
                neutral.score += weight
                neutral.red += red * weight
                neutral.green += green * weight
                neutral.blue += blue * weight
                neutral.samples += 1
            }
        }

        let neighborhoodScore: (Int) -> Double = { index in
            (-1...1).reduce(0) { partial, offset in
                let neighbor = (index + offset + hueBuckets.count) % hueBuckets.count
                return partial + hueBuckets[neighbor].score
            }
        }
        let winningIndex = hueBuckets.indices.max { lhs, rhs in
            neighborhoodScore(lhs) < neighborhoodScore(rhs)
        }
        var chromatic = Bucket()
        if let winningIndex {
            for offset in -1...1 {
                let index = (winningIndex + offset + hueBuckets.count) % hueBuckets.count
                let bucket = hueBuckets[index]
                chromatic.score += bucket.score
                chromatic.red += bucket.red
                chromatic.green += bucket.green
                chromatic.blue += bucket.blue
                chromatic.samples += bucket.samples
            }
        }
        if chromatic.samples >= 12, chromatic.score >= 0.75 {
            return polished(
                red: chromatic.red / chromatic.score,
                green: chromatic.green / chromatic.score,
                blue: chromatic.blue / chromatic.score,
                minimumSaturation: 0.48
            )
        }
        guard neutral.samples >= 24, neutral.score >= 0.5 else { return nil }
        return polished(
            red: neutral.red / neutral.score,
            green: neutral.green / neutral.score,
            blue: neutral.blue / neutral.score,
            minimumSaturation: 0
        )
    }

    private static func polished(
        red: Double,
        green: Double,
        blue: Double,
        minimumSaturation: Double
    ) -> MediaAccent {
        let maximum = max(red, green, blue)
        let minimum = min(red, green, blue)
        let chroma = maximum - minimum
        let saturation = maximum > 0 ? chroma / maximum : 0
        let hue: Double
        if chroma == 0 {
            hue = 0
        } else if maximum == red {
            let raw = ((green - blue) / chroma).truncatingRemainder(dividingBy: 6) / 6
            hue = raw < 0 ? raw + 1 : raw
        } else if maximum == green {
            hue = ((blue - red) / chroma + 2) / 6
        } else {
            hue = ((red - green) / chroma + 4) / 6
        }

        let adjustedSaturation = min(max(saturation * 1.08, minimumSaturation), 0.88)
        let adjustedValue = min(max(maximum * 1.06, 0.72), 0.96)
        let sector = hue * 6
        let sectorIndex = Int(floor(sector)) % 6
        let fraction = sector - floor(sector)
        let p = adjustedValue * (1 - adjustedSaturation)
        let q = adjustedValue * (1 - fraction * adjustedSaturation)
        let t = adjustedValue * (1 - (1 - fraction) * adjustedSaturation)
        let rgb: (Double, Double, Double)
        switch sectorIndex {
        case 0: rgb = (adjustedValue, t, p)
        case 1: rgb = (q, adjustedValue, p)
        case 2: rgb = (p, adjustedValue, t)
        case 3: rgb = (p, q, adjustedValue)
        case 4: rgb = (t, p, adjustedValue)
        default: rgb = (adjustedValue, p, q)
        }
        return MediaAccent(red: rgb.0, green: rgb.1, blue: rgb.2)
    }
}

/// Immutable snapshot; the `NSImage` artwork is never mutated after decoding.
