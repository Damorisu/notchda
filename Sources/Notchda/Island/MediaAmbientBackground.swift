import AppKit
import SwiftUI

/// Preserve hue while enforcing WCAG white-text contrast on the final pixel.
nonisolated enum MediaAmbientContrast {
    // Includes headroom for 8-bit presentation rounding.
    static let maximumLuminance = 0.18

    static func bounded(_ rgb: (red: Double, green: Double, blue: Double))
        -> (red: Double, green: Double, blue: Double) {
        let r = OklabColor.srgbToLinear(rgb.red)
        let g = OklabColor.srgbToLinear(rgb.green)
        let b = OklabColor.srgbToLinear(rgb.blue)
        let luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b
        let scale = min(1, maximumLuminance / max(luminance, 0.000001))
        return (OklabColor.linearToSRGB(r * scale),
                OklabColor.linearToSRGB(g * scale),
                OklabColor.linearToSRGB(b * scale))
    }
}

struct MediaAmbientBackground: View {
    let incoming: NowPlayingTrack?
    let playing: Bool
    let enabled: Bool
    let visible: Bool
    let headerHeight: CGFloat
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    var body: some View {
        NotchShaderBackgroundView(
            accent: incoming?.accent ?? .fallback(for: ""),
            artwork: incoming?.artwork,
            cacheKey: incoming?.artworkIdentifier ?? incoming?.transitionIdentifier ?? "idle",
            notchHeight: max(0, headerHeight - 10),
            isPlaying: playing,
            isVisible: visible,
            reduceMotion: !enabled || systemReduceMotion
        )
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
