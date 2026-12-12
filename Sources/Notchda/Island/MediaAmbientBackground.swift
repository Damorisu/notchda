import AppKit
import SwiftUI

struct MediaAmbientBackground: View {
    @Environment(\.auditImageRendering) private var auditImageRendering
    let incoming: NowPlayingTrack?
    let playing: Bool
    let enabled: Bool
    let visible: Bool
    let headerHeight: CGFloat
    @Environment(\.islandSystemReduceMotion) private var systemReduceMotion

    var body: some View {
        NotchMetalShaderRepresentable(
            accent: incoming?.accent ?? .fallback(for: ""),
            artwork: incoming?.artwork,
            cacheKey: incoming?.artworkIdentifier ?? incoming?.transitionIdentifier ?? "idle",
            notchHeight: headerHeight,
            isPlaying: playing,
            isVisible: visible,
            reduceMotion: !enabled || systemReduceMotion
        )
        .overlay {
            if let incoming, !auditImageRendering {
                MediaBassPulse(track: incoming, color: incoming.accent.color,
                               reduceMotion: !enabled || !visible || !playing, ambient: true)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
