import AppKit
import Foundation
import Metal
import QuartzCore
import SwiftUI
import simd

final class NotchOklabPaletteCache {
    static let shared = NotchOklabPaletteCache()

    private var storage: [String: NotchOklabPalette] = [:]
    private var order: [String] = []
    private let capacity: Int

    init(capacity: Int = 32) {
        self.capacity = max(4, capacity)
    }

    func palette(for cacheKey: String, accent: MediaAccent, artwork: NSImage? = nil) -> NotchOklabPalette {
        let hasArtFlag = artwork != nil ? "art1" : "art0"
        let key = "\(cacheKey)|\(hasArtFlag)|\(Int((accent.red * 255).rounded()))-\(Int((accent.green * 255).rounded()))-\(Int((accent.blue * 255).rounded()))"
        if let existing = storage[key] {
            return existing
        }

        let computed = NotchOklabPalette.from(accent: accent, artwork: artwork)
        storage[key] = computed
        order.append(key)
        if order.count > capacity, let oldest = order.first {
            order.removeFirst()
            storage.removeValue(forKey: oldest)
        }
        return computed
    }
}

enum NotchShaderField {
    // Includes headroom for 8-bit presentation rounding.
    private static let maximumLuminance = 0.18

    private static func bounded(_ rgb: (red: Double, green: Double, blue: Double))
        -> (red: Double, green: Double, blue: Double) {
        let r = OklabColor.srgbToLinear(rgb.red)
        let g = OklabColor.srgbToLinear(rgb.green)
        let b = OklabColor.srgbToLinear(rgb.blue)
        let luminance = relativeLuminance(red: rgb.red, green: rgb.green, blue: rgb.blue)
        let scale = min(1, maximumLuminance / max(luminance, 0.000001))
        return (OklabColor.linearToSRGB(r * scale),
                OklabColor.linearToSRGB(g * scale),
                OklabColor.linearToSRGB(b * scale))
    }

    /// Keep the header band exactly black; fade into the media body below it.
    static func topNotchBlackoutAlpha(
        yFromTop: CGFloat,
        notchHeight: CGFloat,
        totalHeight: CGFloat
    ) -> Double {
        let safeTotal = max(totalHeight, notchHeight + 48)
        let blackoutCeiling = max(0, notchHeight)
        if yFromTop <= blackoutCeiling {
            return 0.0
        }

        // Fade smoothly below the black header over 22 points.
        let rampDistance = 22.0
        let rampProgress = min(max(Double(yFromTop - blackoutCeiling) / rampDistance, 0.0), 1.0)
        let smoothIn = rampProgress * rampProgress * (3.0 - 2.0 * rampProgress)

        let depthProgress = min(max(Double(yFromTop - blackoutCeiling) / max(1.0, Double(safeTotal - blackoutCeiling)), 0.0), 1.0)
        let bottomTaper = 1.0 - 0.08 * pow(max(0.0, (depthProgress - 0.86) / 0.14), 2.0)
        return min(max(smoothIn * bottomTaper, 0.0), 1.0)
    }

    /// Evaluates the `FlowingGradient` shader kernel (`shader-effects-inc/shaders/packages/core/src/shaders/FlowingGradient/index.ts`)
    /// at `(normalizedX, yFromTop)` and composites over `#000000`.
    static func sampleRGB(
        normalizedX: Double,
        yFromTop: CGFloat,
        notchHeight: CGFloat,
        totalHeight: CGFloat,
        palette: NotchOklabPalette,
        phase: Double
    ) -> (red: Double, green: Double, blue: Double) {
        let maskAlpha = topNotchBlackoutAlpha(
            yFromTop: yFromTop,
            notchHeight: notchHeight,
            totalHeight: totalHeight
        )
        guard maskAlpha > 0.0001 else {
            return (0.0, 0.0, 0.0)
        }

        let safeTotal = Double(max(totalHeight, notchHeight + 48))
        let normalizedY = min(max(Double(yFromTop) / safeTotal, 0.0), 1.0)

        let aspect = 476.0 / safeTotal
        let density = 1.65
        let t = phase * 0.85

        // 1. Centered aspect-corrected UV (`FlowingGradient` step 1)
        var px = (normalizedX - 0.5) * aspect * density
        var py = (normalizedY - 0.5) * density

        // 2. Organic spin via 3D procedural noise + global flow drift (`FlowingGradient` step 2)
        let nSpin = noise3D(x: px * 0.55, y: py * 0.55, z: t * 0.28)
        let angle = nSpin * .pi * 0.58 + sin(t * 0.36) * 0.35
        let ca = cos(angle)
        let sa = sin(angle)
        let rotX = ca * px - sa * py
        let rotY = sa * px + ca * py
        px = rotX + sin(t * 0.52) * 0.42
        py = rotY + cos(t * 0.44) * 0.36

        // 3. Sequential sine-wave shearing (`FlowingGradient` step 3)
        let shearAmount = 0.42
        px += sin(py * 2.15 + t * 1.12) * shearAmount
        py += cos(px * 1.95 - t * 0.94) * shearAmount

        // 4. 2-level chained domain warp (`FlowingGradient` step 4: scale 2.0/reach 0.28, scale 1.5/reach 0.22)
        let w1x = fbm2D(x: px * 2.0 + t * 0.32, y: py * 2.0 - t * 0.27)
        let w1y = fbm2D(x: px * 2.0 - t * 0.29 + 5.2, y: py * 2.0 + t * 0.34 + 1.3)
        px += w1x * 0.56
        py += w1y * 0.56

        let w2x = fbm2D(x: px * 1.5 - t * 0.24 + 9.1, y: py * 1.5 + t * 0.31 + 4.7)
        let w2y = fbm2D(x: px * 1.5 + t * 0.28 + 2.8, y: py * 1.5 - t * 0.22 + 7.4)
        px += w2x * 0.44
        py += w2y * 0.44

        // 5. Variable edge hardness & flowing wave coordinates (`FlowingGradient` step 5)
        let edgeNoise = noise2D(x: px * 1.35 + t * 0.25, y: py * 1.35 - t * 0.21) * 0.5 + 0.5
        let blurWidth = 0.16 + edgeNoise * 0.36

        let wave1 = sin(px * 1.75 + py * 0.95 + t * 0.88) * 0.5 + 0.5
        let wave2 = cos(py * 1.85 - px * 1.05 - t * 0.76) * 0.5 + 0.5
        let t1 = smoothstep(0.5 - blurWidth, 0.5 + blurWidth, wave1)
        let t2 = smoothstep(0.5 - blurWidth, 0.5 + blurWidth, wave2)

        // 6. 4-Color Oklab bilinear `quadBlend` (`FlowingGradient` step 6)
        let blendedLab = OklabColor.quadBlend(
            palette.background,
            palette.primary,
            palette.secondary,
            palette.tertiary,
            u: t1,
            v: t2
        )

        // 7. Fold lighting & readability envelope (`FlowingGradient` step 7)
        let foldWave = sin((t1 * 1.35 + t2 * 1.15) * .pi * 2.0 + t * 0.95)
        let foldLight = 0.92 + 0.22 * foldWave

        // Left artwork halo boost + right title readability veil so white text always exceeds 4.5:1 contrast
        let artworkHalo = exp(-((normalizedX - 0.18) * (normalizedX - 0.18) / 0.08 + (normalizedY - 0.58) * (normalizedY - 0.58) / 0.16))
        let textZoneDx = max(0.0, (normalizedX - 0.34) / 0.62)
        let textZoneDy = max(0.0, 1.0 - abs(normalizedY - 0.38) / 0.26)
        let textReadabilityVeil = 1.0 - 0.26 * (textZoneDx * textZoneDy)

        let linearRGB = blendedLab.toLinearRGB()
        let edgeDistance = pow((normalizedX - 0.5) * 2, 2) + pow((normalizedY - 0.5) * 2, 2)
        let vignette = 1 - 0.48 * min(edgeDistance / 2, 1)
        let gain = vignette * (0.86 + 0.22 * artworkHalo) * foldLight * textReadabilityVeil * maskAlpha

        // Triangular interleaved gradient noise dither (+/- 0.75/255)
        let ign = fract(52.9829189 * fract(0.06711056 * normalizedX * 476.0 + 0.00583715 * Double(yFromTop)))
        let dither = (ign - 0.5) * (1.5 / 255.0) * maskAlpha

        let rSRGB = OklabColor.linearToSRGB(min(max(linearRGB.red * gain, 0.0), 1.0)) + dither
        let gSRGB = OklabColor.linearToSRGB(min(max(linearRGB.green * gain, 0.0), 1.0)) + dither
        let bSRGB = OklabColor.linearToSRGB(min(max(linearRGB.blue * gain, 0.0), 1.0)) + dither

        return bounded((
            red: min(max(rSRGB, 0.0), 1.0),
            green: min(max(gSRGB, 0.0), 1.0),
            blue: min(max(bSRGB, 0.0), 1.0)
        ))
    }

    /// Relative WCAG luminance of an sRGB triplet `(0...1)`.
    static func relativeLuminance(red: Double, green: Double, blue: Double) -> Double {
        let r = OklabColor.srgbToLinear(min(max(red, 0), 1))
        let g = OklabColor.srgbToLinear(min(max(green, 0), 1))
        let b = OklabColor.srgbToLinear(min(max(blue, 0), 1))
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    /// WCAG contrast ratio of pure white `#FFFFFF` over the given sRGB background pixel.
    static func whiteTextContrastRatio(over rgb: (red: Double, green: Double, blue: Double)) -> Double {
        let bgLum = relativeLuminance(red: rgb.red, green: rgb.green, blue: rgb.blue)
        return (1.0 + 0.05) / (bgLum + 0.05)
    }

    // MARK: - Deterministic Procedural Noise Helpers

    private static func fract(_ x: Double) -> Double {
        x - floor(x)
    }

    private static func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
        let span = max(0.0001, edge1 - edge0)
        let t = min(max((x - edge0) / span, 0.0), 1.0)
        return t * t * (3.0 - 2.0 * t)
    }

    private static func hash2D(ix: Double, iy: Double) -> Double {
        fract(sin(ix * 127.1 + iy * 311.7) * 43_758.5453123)
    }

    private static func noise2D(x: Double, y: Double) -> Double {
        let ix = floor(x)
        let iy = floor(y)
        let fx = x - ix
        let fy = y - iy
        let ux = fx * fx * (3.0 - 2.0 * fx)
        let uy = fy * fy * (3.0 - 2.0 * fy)

        let a = hash2D(ix: ix, iy: iy)
        let b = hash2D(ix: ix + 1.0, iy: iy)
        let c = hash2D(ix: ix, iy: iy + 1.0)
        let d = hash2D(ix: ix + 1.0, iy: iy + 1.0)

        let ab = a + (b - a) * ux
        let cd = c + (d - c) * ux
        return (ab + (cd - ab) * uy) * 2.0 - 1.0
    }

    private static func fbm2D(x: Double, y: Double) -> Double {
        let n1 = noise2D(x: x, y: y) * 0.62
        let n2 = noise2D(x: x * 2.03 + 17.3, y: y * 2.03 - 11.7) * 0.38
        return n1 + n2
    }

    private static func noise3D(x: Double, y: Double, z: Double) -> Double {
        let iz = floor(z)
        let fz = z - iz
        let uz = fz * fz * (3.0 - 2.0 * fz)
        let slice0 = noise2D(x: x + iz * 13.7, y: y + iz * 29.3)
        let slice1 = noise2D(x: x + (iz + 1.0) * 13.7, y: y + (iz + 1.0) * 29.3)
        return slice0 + (slice1 - slice0) * uz
    }
}

/// Stateful phase & Oklab palette interpolator that preserves phase across pause/resume
/// (never snapping back to `0.0`) and smoothly interpolates palette transitions per frame.
final class NotchShaderPhaseInterpolator {
    private(set) var phase: Double = 0.0
    private(set) var currentPalette: NotchOklabPalette
    private(set) var targetPalette: NotchOklabPalette
    private var lastTickTimestamp: TimeInterval?
    private var sourcePalette: NotchOklabPalette?
    private var transitionElapsed = 0.0
    static let transitionDuration = 0.8

    init(initialPalette: NotchOklabPalette = .fallback) {
        self.currentPalette = initialPalette
        self.targetPalette = initialPalette
    }

    func setTargetPalette(_ next: NotchOklabPalette, immediate: Bool) {
        guard next != targetPalette else { return }
        sourcePalette = currentPalette
        transitionElapsed = 0
        targetPalette = next
        if immediate {
            currentPalette = next
        }
    }

    var isTransitioningPalette: Bool {
        currentPalette != targetPalette
    }

    @discardableResult
    func step(
        now: TimeInterval,
        isAnimatingPhase: Bool,
        speed: Double = 1.0,
        reduceMotion: Bool = false
    ) -> (phase: Double, palette: NotchOklabPalette) {
        let dt: Double
        if let last = lastTickTimestamp {
            dt = min(max(now - last, 0.0), 0.10)
        } else {
            dt = 0
        }
        lastTickTimestamp = now

        if isAnimatingPhase && !reduceMotion {
            phase += dt * speed
        }

        if reduceMotion {
            currentPalette = targetPalette
        } else if isTransitioningPalette {
            transitionElapsed += dt
            let fraction = transitionElapsed >= Self.transitionDuration - 0.000001
                ? 1 : transitionElapsed / Self.transitionDuration
            currentPalette = (sourcePalette ?? currentPalette).interpolated(to: targetPalette, t: fraction)
        } else {
            currentPalette = targetPalette
        }

        return (phase, currentPalette)
    }

    func pauseTrackingClock() {
        lastTickTimestamp = nil
    }
}

// MARK: - Native Metal GPU `FlowingGradient` Renderer

private struct MetalFlowingGradientUniforms {
    var resolution: SIMD2<Float>
    var time: Float
    var notchHeight: Float
    var colorA: SIMD4<Float>
    var colorB: SIMD4<Float>
    var colorC: SIMD4<Float>
    var colorD: SIMD4<Float>
}

final class NotchMetalFlowingGradientRenderer {
    static let shared = NotchMetalFlowingGradientRenderer()

    let isMetalAvailable: Bool
    private let device: MTLDevice?
    private let commandQueue: MTLCommandQueue?
    private let pipelineState: MTLRenderPipelineState?
    private let presentationPipelineState: MTLRenderPipelineState?
    private let framesInFlight = DispatchSemaphore(value: 2)
    private var cachedTexture: MTLTexture?
    private var cachedWidth: Int = 0
    private var cachedHeight: Int = 0
    private var pixelBuffer: [UInt8] = []

    private static let metalShaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct FlowingUniforms {
        float2 resolution;
        float time;
        float notchHeight;
        float4 colorA;
        float4 colorB;
        float4 colorC;
        float4 colorD;
    };

    struct VertexOut {
        float4 position [[position]];
        float2 uv;
    };

    vertex VertexOut flowingGradientVertex(uint vid [[vertex_id]]) {
        float2 positions[3] = {
            float2(-1.0, -1.0),
            float2( 3.0, -1.0),
            float2(-1.0,  3.0)
        };
        VertexOut out;
        out.position = float4(positions[vid], 0.0, 1.0);
        // Top-down UV where uv.y = 0 at top edge (physical notch) and uv.y = 1 at bottom
        out.uv = float2((positions[vid].x + 1.0) * 0.5, 1.0 - (positions[vid].y + 1.0) * 0.5);
        return out;
    }

    static inline float hash2D(float2 p) {
        return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453123);
    }

    static inline float noise2D(float2 p) {
        float2 i = floor(p);
        float2 f = fract(p);
        float2 u = f * f * (3.0 - 2.0 * f);
        float a = hash2D(i);
        float b = hash2D(i + float2(1.0, 0.0));
        float c = hash2D(i + float2(0.0, 1.0));
        float d = hash2D(i + float2(1.0, 1.0));
        return mix(mix(a, b, u.x), mix(c, d, u.x), u.y) * 2.0 - 1.0;
    }

    static inline float fbm2D(float2 p) {
        float n1 = noise2D(p) * 0.62;
        float n2 = noise2D(p * 2.03 + float2(17.3, -11.7)) * 0.38;
        return n1 + n2;
    }

    static inline float noise3D(float3 p) {
        float iz = floor(p.z);
        float fz = fract(p.z);
        float uz = fz * fz * (3.0 - 2.0 * fz);
        float s0 = noise2D(p.xy + iz * float2(13.7, 29.3));
        float s1 = noise2D(p.xy + (iz + 1.0) * float2(13.7, 29.3));
        return mix(s0, s1, uz);
    }

    static inline float3 oklabToLinearSRGB(float3 lab) {
        float l_ = lab.x + 0.3963377774 * lab.y + 0.2158037573 * lab.z;
        float m_ = lab.x - 0.1055613458 * lab.y - 0.0638541728 * lab.z;
        float s_ = lab.x - 0.0894841775 * lab.y - 1.2914855480 * lab.z;

        float l = l_ * l_ * l_;
        float m = m_ * m_ * m_;
        float s = s_ * s_ * s_;

        return clamp(float3(
            +4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
            -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
            -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
        ), 0.0, 1.0);
    }

    static inline float3 linearToSRGB3(float3 lin) {
        float3 lo = lin * 12.92;
        float3 hi = 1.055 * pow(max(lin, float3(0.0)), float3(1.0 / 2.4)) - 0.055;
        return select(hi, lo, lin <= 0.0031308);
    }

    fragment float4 flowingGradientFragment(
        VertexOut in [[stage_in]],
        constant FlowingUniforms& u [[buffer(0)]]
    ) {
        float2 uv = clamp(in.uv, 0.0, 1.0);
        float totalHeight = max(u.resolution.y, u.notchHeight + 48.0);
        float yFromTop = uv.y * totalHeight;
        float blackoutCeiling = max(0.0, u.notchHeight);
        if (yFromTop <= blackoutCeiling) {
            return float4(0.0, 0.0, 0.0, 1.0);
        }

        float rampDistance = 22.0;
        float rampProgress = clamp((yFromTop - blackoutCeiling) / rampDistance, 0.0, 1.0);
        float smoothIn = rampProgress * rampProgress * (3.0 - 2.0 * rampProgress);
        float depthProgress = clamp((yFromTop - blackoutCeiling) / max(1.0, totalHeight - blackoutCeiling), 0.0, 1.0);
        float bottomEdge = max(0.0, (depthProgress - 0.86) / 0.14);
        float bottomTaper = 1.0 - 0.08 * bottomEdge * bottomEdge;
        float maskAlpha = clamp(smoothIn * bottomTaper, 0.0, 1.0);

        float aspect = u.resolution.x / totalHeight;
        float density = 1.65;
        float t = u.time * 0.85;

        // 1. Centered aspect-corrected UV
        float2 p = (uv - 0.5) * float2(aspect, 1.0) * density;

        // 2. Organic spin via 3D noise + global flow drift
        float nSpin = noise3D(float3(p * 0.55, t * 0.28));
        float angle = nSpin * 3.14159265 * 0.58 + sin(t * 0.36) * 0.35;
        float ca = cos(angle);
        float sa = sin(angle);
        p = float2(ca * p.x - sa * p.y, sa * p.x + ca * p.y) + float2(sin(t * 0.52) * 0.42, cos(t * 0.44) * 0.36);

        // 3. Sequential sine-wave shearing
        float shearAmount = 0.42;
        p.x += sin(p.y * 2.15 + t * 1.12) * shearAmount;
        p.y += cos(p.x * 1.95 - t * 0.94) * shearAmount;

        // 4. 2-level chained domain warp
        float2 w1 = float2(
            fbm2D(p * 2.0 + float2(t * 0.32, -t * 0.27)),
            fbm2D(p * 2.0 + float2(-t * 0.29 + 5.2, t * 0.34 + 1.3))
        );
        p += w1 * 0.56;

        float2 w2 = float2(
            fbm2D(p * 1.5 + float2(-t * 0.24 + 9.1, t * 0.31 + 4.7)),
            fbm2D(p * 1.5 + float2(t * 0.28 + 2.8, -t * 0.22 + 7.4))
        );
        p += w2 * 0.44;

        // 5. Variable edge hardness & flowing wave coordinates
        float edgeNoise = noise2D(p * 1.35 + float2(t * 0.25, -t * 0.21)) * 0.5 + 0.5;
        float blurWidth = 0.16 + edgeNoise * 0.36;
        float wave1 = sin(p.x * 1.75 + p.y * 0.95 + t * 0.88) * 0.5 + 0.5;
        float wave2 = cos(p.y * 1.85 - p.x * 1.05 - t * 0.76) * 0.5 + 0.5;
        float t1 = smoothstep(0.5 - blurWidth, 0.5 + blurWidth, wave1);
        float t2 = smoothstep(0.5 - blurWidth, 0.5 + blurWidth, wave2);

        // 6. Bilinear 4-color Oklab quadBlend
        float3 ab = mix(u.colorA.xyz, u.colorB.xyz, t1);
        float3 cd = mix(u.colorC.xyz, u.colorD.xyz, t1);
        float3 lab = mix(ab, cd, t2);

        // 7. Fold lighting + left artwork halo + right title readability veil
        float foldWave = sin((t1 * 1.35 + t2 * 1.15) * 6.2831853 + t * 0.95);
        float foldLight = 0.92 + 0.22 * foldWave;

        float dxArt = uv.x - 0.18;
        float dyArt = uv.y - 0.58;
        float artworkHalo = exp(-(dxArt * dxArt / 0.08 + dyArt * dyArt / 0.16));

        float textZoneDx = max(0.0, (uv.x - 0.34) / 0.62);
        float textZoneDy = max(0.0, 1.0 - abs(uv.y - 0.38) / 0.26);
        float textReadabilityVeil = 1.0 - 0.26 * (textZoneDx * textZoneDy);

        float3 linearRGB = oklabToLinearSRGB(lab);
        float2 edgePosition = (uv - 0.5) * 2.0;
        float vignette = 1.0 - 0.48 * min(dot(edgePosition, edgePosition) / 2.0, 1.0);
        float gain = vignette * (0.86 + 0.22 * artworkHalo) * foldLight * textReadabilityVeil * maskAlpha;

        float2 fragCoord = uv * u.resolution;
        float ign = fract(52.9829189 * fract(dot(fragCoord, float2(0.06711056, 0.00583715))));
        float dither = (ign - 0.5) * (1.5 / 255.0) * maskAlpha;

        float3 srgb = clamp(linearToSRGB3(clamp(linearRGB * gain, 0.0, 1.0)) + dither, 0.0, 1.0);
        float3 linear = select(pow((srgb + 0.055) / 1.055, float3(2.4)),
                               srgb / 12.92, srgb <= 0.04045);
        float luminance = dot(linear, float3(0.2126, 0.7152, 0.0722));
        // A small quantization margin keeps 8-bit presentation above 4.5:1.
        float scale = min(1.0, 0.18 / max(luminance, 0.000001));
        return float4(linearToSRGB3(linear * scale), 1.0);
    }
    """

    private init() {
        guard let dev = MTLCreateSystemDefaultDevice(),
              let queue = dev.makeCommandQueue(),
              let library = try? dev.makeLibrary(source: Self.metalShaderSource, options: nil),
              let vertexFn = library.makeFunction(name: "flowingGradientVertex"),
              let fragmentFn = library.makeFunction(name: "flowingGradientFragment") else {
            self.device = nil
            self.commandQueue = nil
            self.pipelineState = nil
            self.presentationPipelineState = nil
            self.isMetalAvailable = false
            return
        }

        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = vertexFn
        desc.fragmentFunction = fragmentFn
        desc.colorAttachments[0].pixelFormat = .rgba8Unorm

        if let pso = try? dev.makeRenderPipelineState(descriptor: desc) {
            self.device = dev
            self.commandQueue = queue
            self.pipelineState = pso
            desc.colorAttachments[0].pixelFormat = .bgra8Unorm
            self.presentationPipelineState = try? dev.makeRenderPipelineState(descriptor: desc)
            self.isMetalAvailable = true
        } else {
            self.device = nil
            self.commandQueue = nil
            self.pipelineState = nil
            self.presentationPipelineState = nil
            self.isMetalAvailable = false
        }
    }

    func makePresentationLayer() -> CAMetalLayer? {
        guard let device, presentationPipelineState != nil else { return nil }
        let layer = CAMetalLayer()
        layer.device = device
        layer.pixelFormat = .bgra8Unorm
        layer.framebufferOnly = true
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        layer.maximumDrawableCount = 3
        layer.presentsWithTransaction = false
        layer.isOpaque = true
        layer.backgroundColor = NSColor.black.cgColor
        return layer
    }

    /// Present on the GPU directly. Keep readback/CGImage allocation confined
    /// to snapshots and the non-Metal fallback, rather than every live frame.
    @discardableResult
    func present(on layer: CAMetalLayer, logicalSize: CGSize, notchHeight: CGFloat,
                 palette: NotchOklabPalette, phase: Double) -> Bool {
        guard let commandQueue, let presentationPipelineState,
              framesInFlight.wait(timeout: .now()) == .success else { return false }
        // The smooth field needs no backing-scale detail; Core Animation upsamples linearly.
        let target = CGSize(width: max(96, min(280, (logicalSize.width / 3).rounded())),
                            height: max(56, min(160, (logicalSize.height / 3).rounded())))
        if layer.drawableSize != target { layer.drawableSize = target }
        guard let drawable = layer.nextDrawable(), let command = commandQueue.makeCommandBuffer() else {
            framesInFlight.signal()
            return false
        }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else {
            framesInFlight.signal()
            return false
        }
        var uniforms = MetalFlowingGradientUniforms(
            resolution: SIMD2(Float(max(logicalSize.width, 1)), Float(max(logicalSize.height, 1))),
            time: Float(phase), notchHeight: Float(max(0, notchHeight)),
            colorA: SIMD4(palette.background.simdFloat3, 1),
            colorB: SIMD4(palette.primary.simdFloat3, 1),
            colorC: SIMD4(palette.secondary.simdFloat3, 1),
            colorD: SIMD4(palette.tertiary.simdFloat3, 1)
        )
        encoder.setRenderPipelineState(presentationPipelineState)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<MetalFlowingGradientUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        command.present(drawable)
        let semaphore = framesInFlight
        command.addCompletedHandler { _ in semaphore.signal() }
        command.commit()
        return true
    }

    func renderCGImage(
        logicalSize: CGSize,
        notchHeight: CGFloat,
        palette: NotchOklabPalette,
        phase: Double
    ) -> CGImage? {

        let targetW = max(96, min(280, Int((logicalSize.width / 3).rounded())))
        let targetH = max(56, min(160, Int((logicalSize.height / 3).rounded())))

        if isMetalAvailable,
           let device,
           let commandQueue,
           let pipelineState {
            if cachedTexture == nil || cachedWidth != targetW || cachedHeight != targetH {
                let texDesc = MTLTextureDescriptor.texture2DDescriptor(
                    pixelFormat: .rgba8Unorm,
                    width: targetW,
                    height: targetH,
                    mipmapped: false
                )
                texDesc.usage = [.renderTarget]
                texDesc.storageMode = .shared
                cachedTexture = device.makeTexture(descriptor: texDesc)
                cachedWidth = targetW
                cachedHeight = targetH
                pixelBuffer = [UInt8](repeating: 0, count: targetW * targetH * 4)
            }

            if let texture = cachedTexture,
               let cmdBuffer = commandQueue.makeCommandBuffer() {
                let passDesc = MTLRenderPassDescriptor()
                passDesc.colorAttachments[0].texture = texture
                passDesc.colorAttachments[0].loadAction = .clear
                passDesc.colorAttachments[0].storeAction = .store
                passDesc.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)

                var uniforms = MetalFlowingGradientUniforms(
                    resolution: SIMD2<Float>(Float(max(logicalSize.width, 1)), Float(max(logicalSize.height, 1))),
                    time: Float(phase),
                    notchHeight: Float(max(0, notchHeight)),
                    colorA: SIMD4<Float>(palette.background.simdFloat3, 1.0),
                    colorB: SIMD4<Float>(palette.primary.simdFloat3, 1.0),
                    colorC: SIMD4<Float>(palette.secondary.simdFloat3, 1.0),
                    colorD: SIMD4<Float>(palette.tertiary.simdFloat3, 1.0)
                )

                if let encoder = cmdBuffer.makeRenderCommandEncoder(descriptor: passDesc) {
                    encoder.setRenderPipelineState(pipelineState)
                    encoder.setFragmentBytes(&uniforms, length: MemoryLayout<MetalFlowingGradientUniforms>.stride, index: 0)
                    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                    encoder.endEncoding()
                }

                cmdBuffer.commit()
                cmdBuffer.waitUntilCompleted()

                texture.getBytes(
                    &pixelBuffer,
                    bytesPerRow: targetW * 4,
                    from: MTLRegionMake2D(0, 0, targetW, targetH),
                    mipmapLevel: 0
                )
                return makeCGImage(width: targetW, height: targetH)
            }
        }

        // Deterministic CPU fallback using identical `NotchShaderField.sampleRGB`
        if pixelBuffer.count != targetW * targetH * 4 {
            pixelBuffer = [UInt8](repeating: 0, count: targetW * targetH * 4)
        }
        let logicalHeight = max(logicalSize.height, notchHeight + 48)
        for y in 0..<targetH {
            let yFromTop = (CGFloat(y) + 0.5) / CGFloat(targetH) * logicalHeight
            for x in 0..<targetW {
                let normX = (Double(x) + 0.5) / Double(targetW)
                let rgb = NotchShaderField.sampleRGB(
                    normalizedX: normX,
                    yFromTop: yFromTop,
                    notchHeight: notchHeight,
                    totalHeight: logicalHeight,
                    palette: palette,
                    phase: phase
                )
                let idx = (y * targetW + x) * 4
                pixelBuffer[idx] = UInt8(min(255, max(0, Int((rgb.red * 255.0).rounded()))))
                pixelBuffer[idx + 1] = UInt8(min(255, max(0, Int((rgb.green * 255.0).rounded()))))
                pixelBuffer[idx + 2] = UInt8(min(255, max(0, Int((rgb.blue * 255.0).rounded()))))
                pixelBuffer[idx + 3] = 255
            }
        }
        return makeCGImage(width: targetW, height: targetH)
    }

    private func makeCGImage(width: Int, height: Int) -> CGImage? {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(pixelBuffer) as CFData) else {
            return nil
        }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }
}

// MARK: - AppKit Hit-Test-Transparent Metal Shader Host View

final class NotchShaderHostNSView: NSView {
    private let interpolator = NotchShaderPhaseInterpolator()
    private var frameTimer: Timer?
    private var sleepObserver: Task<Void, Never>?
    private var wakeObserver: Task<Void, Never>?
    private var powerObserver: Task<Void, Never>?
    private var windowObserver: NSObjectProtocol?
    // Offscreen bitmap audits need image contents; a CAMetalLayer cannot be
    // captured by NSView.cacheDisplay. The live app always uses GPU presentation.
    private let rendersSnapshot = CommandLine.arguments.contains("--visual-audit")

    private var renderedLogicalSize: CGSize = .zero
    private var currentNotchHeight: CGFloat = 32
    private var isPlaying: Bool = false
    private var isVisible: Bool = false
    private var reduceMotion: Bool = false
    private var isSystemSleeping: Bool = false
    private var lastCacheKey: String = ""
    private var lastAccent: MediaAccent?
    private var lastHadArtwork = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.contentsGravity = .resize
        layer?.magnificationFilter = .linear
        layer?.minificationFilter = .linear
        registerSystemLifecycleObservers()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    isolated deinit {
        stopRenderLoop()
        if let windowObserver { NotificationCenter.default.removeObserver(windowObserver) }
        sleepObserver?.cancel()
        wakeObserver?.cancel()
        powerObserver?.cancel()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override var acceptsFirstResponder: Bool { false }

    override func makeBackingLayer() -> CALayer {
        if !rendersSnapshot, let metalLayer = NotchMetalFlowingGradientRenderer.shared.makePresentationLayer() {
            return metalLayer
        }
        return CALayer()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let windowObserver { NotificationCenter.default.removeObserver(windowObserver) }
        windowObserver = nil
        if let window {
            windowObserver = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification,
                                                                    object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.updateLoopStateAndRender()
                }
            }
        }
        updateLoopStateAndRender()
    }

    override func viewDidHide() { super.viewDidHide(); updateLoopStateAndRender() }
    override func viewDidUnhide() { super.viewDidUnhide(); updateLoopStateAndRender() }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = frame.size != newSize
        super.setFrameSize(newSize)
        if changed && isVisible && newSize.width > 10 && newSize.height > 10 {
            // A prepared, paused background may have rendered at collapsed bounds.
            // Refresh at the final bounds even when phase/palette ticks are idle.
            // Reuse the throttled loop so shell layout never renders synchronously.
            startRenderLoopIfNeeded()
        }
    }

    override func layout() {
        super.layout()
        if rendersSnapshot, bounds.size != renderedLogicalSize {
            renderSingleFrame(isAnimatingPhase: false)
        }
    }

    func applyConfiguration(
        accent: MediaAccent,
        artwork: NSImage?,
        cacheKey: String,
        notchHeight: CGFloat,
        isPlaying: Bool,
        isVisible: Bool,
        reduceMotion: Bool
    ) {
        let hasArtwork = artwork != nil
        let paletteChanged = cacheKey != lastCacheKey || accent != lastAccent || hasArtwork != lastHadArtwork
        guard paletteChanged
                || notchHeight != currentNotchHeight || isPlaying != self.isPlaying
                || isVisible != self.isVisible || reduceMotion != self.reduceMotion else { return }
        if paletteChanged || (reduceMotion && !self.reduceMotion) {
            let nextPalette = NotchOklabPaletteCache.shared.palette(
                for: cacheKey,
                accent: accent,
                artwork: artwork
            )
            let isFirstConfiguration = lastCacheKey.isEmpty
            if cacheKey != lastCacheKey || isFirstConfiguration {
                lastCacheKey = cacheKey
                interpolator.setTargetPalette(nextPalette, immediate: isFirstConfiguration || reduceMotion)
            } else {
                interpolator.setTargetPalette(nextPalette, immediate: reduceMotion)
            }
        }
        lastAccent = accent
        lastHadArtwork = hasArtwork
        self.currentNotchHeight = notchHeight
        self.isPlaying = isPlaying
        self.isVisible = isVisible
        self.reduceMotion = reduceMotion

        updateLoopStateAndRender()
    }

    private var shouldAnimatePhase: Bool {
        isVisible && isPlaying && !reduceMotion && !isSystemSleeping
            && !ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    private var needsActiveTickLoop: Bool {
        if rendersSnapshot { return isVisible && interpolator.isTransitioningPalette }
        guard isVisible, !isSystemSleeping, !isHiddenOrHasHiddenAncestor,
              window?.isVisible == true, window?.occlusionState.contains(.visible) == true,
              layer is CAMetalLayer else { return false }
        return bounds.size != renderedLogicalSize || shouldAnimatePhase || interpolator.isTransitioningPalette
    }

    private func updateLoopStateAndRender() {
        guard isVisible, !isSystemSleeping,
              rendersSnapshot || (window?.isVisible == true && !isHiddenOrHasHiddenAncestor) else {
            stopRenderLoop()
            return
        }

        renderSingleFrame(isAnimatingPhase: shouldAnimatePhase && window?.occlusionState.contains(.visible) == true)

        if needsActiveTickLoop {
            startRenderLoopIfNeeded()
        } else {
            stopRenderLoop()
        }
    }

    private func startRenderLoopIfNeeded() {
        guard frameTimer == nil else { return }
        // Phase and palette use elapsed time, preserving speed between 30 Hz samples.
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let animatePhase = self.shouldAnimatePhase && !self.rendersSnapshot
                    && self.window?.occlusionState.contains(.visible) == true
                if TransitionRenderBudget.shouldRender(last: &self.lastBudgetFrame) {
                    self.renderSingleFrame(isAnimatingPhase: animatePhase)
                }
                if !self.needsActiveTickLoop {
                    self.stopRenderLoop()
                }
            }
        }
        timer.tolerance = 0.002
        RunLoop.main.add(timer, forMode: .common)
        frameTimer = timer
    }

    private func stopRenderLoop() {
        frameTimer?.invalidate()
        frameTimer = nil
        interpolator.pauseTrackingClock()
    }

    private var lastBudgetFrame = 0.0
    private func renderSingleFrame(isAnimatingPhase: Bool) {
        guard isVisible, !isSystemSleeping,
              rendersSnapshot || (window?.isVisible == true && !isHiddenOrHasHiddenAncestor) else { return }
        let targetSize = bounds.size.width > 10 && bounds.size.height > 10
            ? bounds.size
            : CGSize(width: 476, height: 220)
        let state = interpolator.step(
            now: CACurrentMediaTime(),
            isAnimatingPhase: isAnimatingPhase && (rendersSnapshot || window?.occlusionState.contains(.visible) == true),
            speed: 1.0,
            reduceMotion: reduceMotion
        )
        if let metalLayer = layer as? CAMetalLayer {
            if NotchMetalFlowingGradientRenderer.shared.present(
                on: metalLayer, logicalSize: targetSize, notchHeight: currentNotchHeight,
                palette: state.palette, phase: state.phase
            ) {
                renderedLogicalSize = targetSize
            }
            return
        }
        if let cgImage = NotchMetalFlowingGradientRenderer.shared.renderCGImage(
            logicalSize: targetSize,
            notchHeight: currentNotchHeight,
            palette: state.palette,
            phase: state.phase
        ) {
            renderedLogicalSize = targetSize
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer?.contents = cgImage
            CATransaction.commit()
        }
    }

    private func registerSystemLifecycleObservers() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        sleepObserver = observeNotifications(NSWorkspace.willSleepNotification, on: wsCenter) { [weak self] in
            guard let self else { return }
            self.isSystemSleeping = true
            self.updateLoopStateAndRender()
        }
        wakeObserver = observeNotifications(NSWorkspace.didWakeNotification, on: wsCenter) { [weak self] in
            guard let self else { return }
            self.isSystemSleeping = false
            self.updateLoopStateAndRender()
        }
        powerObserver = observeNotifications(.NSProcessInfoPowerStateDidChange) { [weak self] in
            self?.updateLoopStateAndRender()
        }
    }
}

private struct NativeNotchMetalShaderRepresentable: NSViewRepresentable {
    let accent: MediaAccent
    let artwork: NSImage?
    let cacheKey: String
    let notchHeight: CGFloat
    let isPlaying: Bool
    let isVisible: Bool
    let reduceMotion: Bool

    func makeNSView(context: Context) -> NotchShaderHostNSView {
        let view = NotchShaderHostNSView(frame: .zero)
        view.applyConfiguration(
            accent: accent,
            artwork: artwork,
            cacheKey: cacheKey,
            notchHeight: notchHeight,
            isPlaying: isPlaying,
            isVisible: isVisible,
            reduceMotion: reduceMotion
        )
        return view
    }

    func updateNSView(_ nsView: NotchShaderHostNSView, context: Context) {
        nsView.applyConfiguration(
            accent: accent,
            artwork: artwork,
            cacheKey: cacheKey,
            notchHeight: notchHeight,
            isPlaying: isPlaying,
            isVisible: isVisible,
            reduceMotion: reduceMotion
        )
    }
}

struct NotchMetalShaderRepresentable: View {
    @Environment(\.auditImageRendering) private var auditImageRendering
    let accent: MediaAccent
    let artwork: NSImage?
    let cacheKey: String
    let notchHeight: CGFloat
    let isPlaying: Bool
    let isVisible: Bool
    let reduceMotion: Bool
    var body: some View {
        let native = NativeNotchMetalShaderRepresentable(accent: accent, artwork: artwork, cacheKey: cacheKey, notchHeight: notchHeight, isPlaying: isPlaying, isVisible: isVisible, reduceMotion: reduceMotion)
        if auditImageRendering {
            AuditNativeSnapshot(content: native)
        } else {
            native
        }
    }
}
