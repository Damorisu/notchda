import AppKit
import SwiftUI

nonisolated struct OklabColor: Equatable, Sendable {
    var L: Double
    var a: Double
    var b: Double

    static let pureBlack = OklabColor(L: 0, a: 0, b: 0)

    static func fromSRGB(red: Double, green: Double, blue: Double) -> OklabColor {
        let r = srgbToLinear(min(max(red, 0), 1))
        let g = srgbToLinear(min(max(green, 0), 1))
        let bVal = srgbToLinear(min(max(blue, 0), 1))

        let l = 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * bVal
        let m = 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * bVal
        let s = 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * bVal

        let lCube = cbrt(max(0, l))
        let mCube = cbrt(max(0, m))
        let sCube = cbrt(max(0, s))

        return OklabColor(
            L: 0.2104542553 * lCube + 0.7936177850 * mCube - 0.0040720468 * sCube,
            a: 1.9779984951 * lCube - 2.4285922050 * mCube + 0.4505937099 * sCube,
            b: 0.0259040371 * lCube + 0.7827717662 * mCube - 0.8086757660 * sCube
        )
    }

    func toLinearRGB() -> (red: Double, green: Double, blue: Double) {
        let lCube = L + 0.3963377774 * a + 0.2158037573 * b
        let mCube = L - 0.1055613458 * a - 0.0638541728 * b
        let sCube = L - 0.0894841775 * a - 1.2914855480 * b

        let l = lCube * lCube * lCube
        let m = mCube * mCube * mCube
        let s = sCube * sCube * sCube

        let rLinear = +4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s
        let gLinear = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s
        let bLinear = -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s

        return (
            red: min(max(rLinear, 0), 1),
            green: min(max(gLinear, 0), 1),
            blue: min(max(bLinear, 0), 1)
        )
    }

    func toSRGB() -> (red: Double, green: Double, blue: Double) {
        let linear = toLinearRGB()
        return (
            red: Self.linearToSRGB(linear.red),
            green: Self.linearToSRGB(linear.green),
            blue: Self.linearToSRGB(linear.blue)
        )
    }

    var simdFloat3: SIMD3<Float> {
        SIMD3<Float>(Float(L), Float(a), Float(b))
    }

    var swiftUIColor: Color {
        let rgb = toSRGB()
        return Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }

    var chroma: Double {
        hypot(a, b)
    }

    var hueRadians: Double {
        atan2(b, a)
    }

    func withAdjustedPolar(
        minLuminance: Double,
        maxLuminance: Double,
        minChroma: Double = 0.0,
        maxChroma: Double,
        luminanceScale: Double = 1.0,
        chromaScale: Double = 1.0,
        hueShiftRadians: Double = 0.0,
        fallbackHueRadians: Double = 0.0
    ) -> OklabColor {
        let clampedL = min(max(L * luminanceScale, minLuminance), maxLuminance)
        let rawChroma = chroma
        let effectiveChroma = rawChroma < 0.012
            ? max(minChroma, rawChroma * chromaScale)
            : min(max(rawChroma * chromaScale, minChroma), maxChroma)
        let baseHue = rawChroma < 0.012 ? fallbackHueRadians : hueRadians
        let shiftedHue = baseHue + hueShiftRadians
        return OklabColor(
            L: clampedL,
            a: effectiveChroma * cos(shiftedHue),
            b: effectiveChroma * sin(shiftedHue)
        )
    }

    static func mix(_ lhs: OklabColor, _ rhs: OklabColor, t: Double) -> OklabColor {
        let clamped = min(max(t, 0), 1)
        if clamped == 0 { return lhs }
        if clamped == 1 { return rhs }
        return OklabColor(
            L: lhs.L + (rhs.L - lhs.L) * clamped,
            a: lhs.a + (rhs.a - lhs.a) * clamped,
            b: lhs.b + (rhs.b - lhs.b) * clamped
        )
    }

    static func quadBlend(
        _ a: OklabColor,
        _ b: OklabColor,
        _ c: OklabColor,
        _ d: OklabColor,
        u: Double,
        v: Double
    ) -> OklabColor {
        let ab = mix(a, b, t: u)
        let cd = mix(c, d, t: u)
        return mix(ab, cd, t: v)
    }

    static func srgbToLinear(_ value: Double) -> Double {
        if value <= 0.04045 {
            return value / 12.92
        }
        return pow((value + 0.055) / 1.055, 2.4)
    }

    static func linearToSRGB(_ value: Double) -> Double {
        if value <= 0.0031308 {
            return 12.92 * value
        }
        return 1.055 * pow(value, 1.0 / 2.4) - 0.055
    }
}

nonisolated struct NotchOklabPalette: Equatable, Sendable {
    let background: OklabColor
    let primary: OklabColor
    let secondary: OklabColor
    let tertiary: OklabColor

    init(
        background: OklabColor = OklabColor(L: 0.15, a: -0.01, b: -0.03),
        primary: OklabColor,
        secondary: OklabColor,
        tertiary: OklabColor
    ) {
        self.background = background
        self.primary = primary
        self.secondary = secondary
        self.tertiary = tertiary
    }

    @MainActor static let fallback = NotchOklabPalette.from(accent: MediaAccent(red: 0.28, green: 0.52, blue: 0.94))

    @MainActor static func from(accent: MediaAccent, artwork: NSImage? = nil) -> NotchOklabPalette {
        let base = OklabColor.fromSRGB(red: accent.red, green: accent.green, blue: accent.blue)
        let sampled = sampleArtworkOklabClusters(from: artwork)
        let seedPrimary = sampled?.primary ?? base
        let seedSecondary = sampled?.secondary ?? base
        let seedTertiary = sampled?.tertiary ?? base

        let fallbackHue = atan2(accent.blue - accent.green, accent.red - accent.green)

        // Deep atmospheric base anchor (`colorA`)
        let background = seedPrimary.withAdjustedPolar(
            minLuminance: 0.14,
            maxLuminance: 0.19,
            minChroma: 0.028,
            maxChroma: 0.058,
            luminanceScale: 0.34,
            chromaScale: 0.55,
            hueShiftRadians: -0.18,
            fallbackHueRadians: fallbackHue
        )

        // Rich, clearly visible primary silk ribbon (`colorB`)
        let primary = seedPrimary.withAdjustedPolar(
            minLuminance: 0.25,
            maxLuminance: 0.32,
            minChroma: 0.075,
            maxChroma: 0.145,
            luminanceScale: 0.76,
            chromaScale: 1.08,
            hueShiftRadians: 0.0,
            fallbackHueRadians: fallbackHue
        )

        // Secondary flowing ribbon (`colorC`) with analogous hue rotation
        let secondary = seedSecondary.withAdjustedPolar(
            minLuminance: 0.24,
            maxLuminance: 0.31,
            minChroma: 0.068,
            maxChroma: 0.135,
            luminanceScale: 0.68,
            chromaScale: 0.98,
            hueShiftRadians: sampled == nil ? 0.68 : 0.28,
            fallbackHueRadians: fallbackHue + 0.68
        )

        // Tertiary highlight fold (`colorD`) with contrasting hue shift
        let tertiary = seedTertiary.withAdjustedPolar(
            minLuminance: 0.26,
            maxLuminance: 0.33,
            minChroma: 0.072,
            maxChroma: 0.140,
            luminanceScale: 0.80,
            chromaScale: 1.04,
            hueShiftRadians: sampled == nil ? -0.74 : -0.32,
            fallbackHueRadians: fallbackHue - 0.74
        )

        return NotchOklabPalette(
            background: background,
            primary: primary,
            secondary: secondary,
            tertiary: tertiary
        )
    }

    func interpolated(to target: NotchOklabPalette, t: Double) -> NotchOklabPalette {
        NotchOklabPalette(
            background: OklabColor.mix(background, target.background, t: t),
            primary: OklabColor.mix(primary, target.primary, t: t),
            secondary: OklabColor.mix(secondary, target.secondary, t: t),
            tertiary: OklabColor.mix(tertiary, target.tertiary, t: t)
        )
    }

    func maxComponentDelta(to other: NotchOklabPalette) -> Double {
        let d0 = abs(background.L - other.background.L) + abs(background.a - other.background.a) + abs(background.b - other.background.b)
        let d1 = abs(primary.L - other.primary.L) + abs(primary.a - other.primary.a) + abs(primary.b - other.primary.b)
        let d2 = abs(secondary.L - other.secondary.L) + abs(secondary.a - other.secondary.a) + abs(secondary.b - other.secondary.b)
        let d3 = abs(tertiary.L - other.tertiary.L) + abs(tertiary.a - other.tertiary.a) + abs(tertiary.b - other.tertiary.b)
        return max(max(d0, d1), max(d2, d3))
    }

    @MainActor private static func sampleArtworkOklabClusters(
        from image: NSImage?
    ) -> (primary: OklabColor, secondary: OklabColor, tertiary: OklabColor)? {
        guard let image,
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }

        let side = 12
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: &pixels,
                  width: side,
                  height: side,
                  bitsPerComponent: 8,
                  bytesPerRow: side * 4,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }

        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))

        var topLeft = (r: 0.0, g: 0.0, b: 0.0, w: 0.0)
        var bottomRight = (r: 0.0, g: 0.0, b: 0.0, w: 0.0)
        var vibrant = (r: 0.0, g: 0.0, b: 0.0, score: -1.0)

        for y in 0..<side {
            for x in 0..<side {
                let idx = (y * side + x) * 4
                let a = Double(pixels[idx + 3]) / 255.0
                guard a > 0.2 else { continue }
                let r = Double(pixels[idx]) / 255.0
                let g = Double(pixels[idx + 1]) / 255.0
                let b = Double(pixels[idx + 2]) / 255.0
                let maxC = max(r, max(g, b))
                let minC = min(r, min(g, b))
                let sat = maxC - minC
                let weight = 0.25 + sat * 1.8

                if x + y < side {
                    topLeft.r += r * weight
                    topLeft.g += g * weight
                    topLeft.b += b * weight
                    topLeft.w += weight
                } else {
                    bottomRight.r += r * weight
                    bottomRight.g += g * weight
                    bottomRight.b += b * weight
                    bottomRight.w += weight
                }

                let vivScore = sat * (0.4 + 0.6 * (1.0 - abs(maxC - 0.65)))
                if vivScore > vibrant.score {
                    vibrant = (r, g, b, vivScore)
                }
            }
        }

        guard topLeft.w > 0.01, bottomRight.w > 0.01 else { return nil }
        let c1 = OklabColor.fromSRGB(
            red: vibrant.score > 0.05 ? vibrant.r : topLeft.r / topLeft.w,
            green: vibrant.score > 0.05 ? vibrant.g : topLeft.g / topLeft.w,
            blue: vibrant.score > 0.05 ? vibrant.b : topLeft.b / topLeft.w
        )
        let c2 = OklabColor.fromSRGB(
            red: topLeft.r / topLeft.w,
            green: topLeft.g / topLeft.w,
            blue: topLeft.b / topLeft.w
        )
        let c3 = OklabColor.fromSRGB(
            red: bottomRight.r / bottomRight.w,
            green: bottomRight.g / bottomRight.w,
            blue: bottomRight.b / bottomRight.w
        )
        return (c1, c2, c3)
    }
}

