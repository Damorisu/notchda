import AppKit
import SwiftUI

/// The brightest possible ambient pixel is capped before compositing.
nonisolated enum MediaAmbientContrast {
    static let maximumComponent = 0.28

    static func color(_ lab: OklabColor, playing: Bool) -> MediaAccent {
        let rgb = OklabColor(L: lab.L, a: lab.a * (playing ? 1 : 0.25),
                             b: lab.b * (playing ? 1 : 0.25)).toSRGB()
        return MediaAccent(red: min(rgb.red, maximumComponent),
                           green: min(rgb.green, maximumComponent),
                           blue: min(rgb.blue, maximumComponent))
    }

    static var minimumWhiteContrast: Double {
        1.05 / (OklabColor.srgbToLinear(maximumComponent) + 0.05)
    }
}

private final class AmbientPaletteCache {
    static let shared = AmbientPaletteCache()
    private var values: [String: NotchOklabPalette] = [:]

    func palette(for track: NowPlayingTrack?) -> NotchOklabPalette {
        guard let track else { return .fallback }
        let key = track.artworkIdentifier ?? track.transitionIdentifier
        if let value = values[key] { return value }
        let value = NotchOklabPalette.from(accent: track.accent, artwork: track.artwork)
        if values.count >= 12 { values.removeAll(keepingCapacity: true) }
        values[key] = value
        return value
    }
}

/// SwiftUI retargets this vector from its presentation value, including when
/// another cover arrives before the previous blend has finished.
nonisolated struct AmbientPaletteVector: VectorArithmetic {
    var primary: SIMD3<Double>
    var secondary: SIMD3<Double>
    var tertiary: SIMD3<Double>

    init(_ palette: NotchOklabPalette) {
        primary = SIMD3(palette.primary.L, palette.primary.a, palette.primary.b)
        secondary = SIMD3(palette.secondary.L, palette.secondary.a, palette.secondary.b)
        tertiary = SIMD3(palette.tertiary.L, palette.tertiary.a, palette.tertiary.b)
    }

    private init(primary: SIMD3<Double>, secondary: SIMD3<Double>, tertiary: SIMD3<Double>) {
        self.primary = primary
        self.secondary = secondary
        self.tertiary = tertiary
    }

    static let zero = Self(primary: .zero, secondary: .zero, tertiary: .zero)

    static func + (lhs: Self, rhs: Self) -> Self {
        Self(primary: lhs.primary + rhs.primary, secondary: lhs.secondary + rhs.secondary,
             tertiary: lhs.tertiary + rhs.tertiary)
    }

    static func - (lhs: Self, rhs: Self) -> Self {
        Self(primary: lhs.primary - rhs.primary, secondary: lhs.secondary - rhs.secondary,
             tertiary: lhs.tertiary - rhs.tertiary)
    }

    mutating func scale(by rhs: Double) {
        primary *= rhs
        secondary *= rhs
        tertiary *= rhs
    }

    var magnitudeSquared: Double {
        let squares = primary * primary + secondary * secondary + tertiary * tertiary
        return squares.x + squares.y + squares.z
    }

    var colors: [OklabColor] {
        [primary, secondary, tertiary].map { OklabColor(L: $0.x, a: $0.y, b: $0.z) }
    }
}

struct MediaAmbientBackground: View {
    let incoming: NowPlayingTrack?
    let playing: Bool
    let enabled: Bool
    @State private var attached = false
    @State private var phase = 0.0
    @State private var startedAt = Date()

    var body: some View {
        let active = enabled && playing && attached
        let palette = AmbientPaletteCache.shared.palette(for: incoming)
        AmbientField(vector: AmbientPaletteVector(palette), playing: playing, active: active,
                     phase: phase, startedAt: startedAt)
        .animation(enabled && attached
                   ? .timingCurve(0.20, 0.72, 0.20, 1, duration: 0.8) : nil,
                   value: incoming?.artworkIdentifier ?? incoming?.transitionIdentifier)
        .mask {
            // Keep a black margin on all four sides, including below the header.
            Rectangle().fill(.white)
                .padding(12)
                .blur(radius: 12)
                .padding(12)
        }
        .background(AmbientVisibilityProbe(attached: $attached).frame(width: 0, height: 0))
        .onChange(of: active) { wasActive, _ in
            let now = Date()
            if wasActive { phase += now.timeIntervalSince(startedAt) }
            startedAt = now
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct AmbientField: View, Animatable {
    var vector: AmbientPaletteVector
    let playing: Bool
    let active: Bool
    let phase: Double
    let startedAt: Date

    var animatableData: AmbientPaletteVector {
        get { vector }
        set { vector = newValue }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 15, paused: !active)) { timeline in
            let time = phase + (active ? timeline.date.timeIntervalSince(startedAt) : 0)
            Canvas { context, size in
                let colors = vector.colors.map {
                    MediaAmbientContrast.color($0, playing: playing).color
                }
                let drift = sin(time * 0.16) * 0.20
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                    Gradient(colors: colors),
                    startPoint: CGPoint(x: size.width * (0.05 + drift), y: 0),
                    endPoint: CGPoint(x: size.width * (0.95 - drift), y: size.height)))
            }
        }
    }
}

private struct AmbientVisibilityProbe: NSViewRepresentable {
    @Binding var attached: Bool

    func makeNSView(context: Context) -> VisibilityView {
        let view = VisibilityView()
        view.changed = { value in
            DispatchQueue.main.async { attached = value }
        }
        return view
    }

    func updateNSView(_ nsView: VisibilityView, context: Context) {}

    final class VisibilityView: NSView {
        var changed: ((Bool) -> Void)?
        private var observer: Task<Void, Never>?

        deinit { observer?.cancel() }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observer?.cancel()
            observer = window.map { window in
                observeNotifications(NSWindow.didChangeOcclusionStateNotification, object: window) { [weak self] in
                    self?.refresh()
                }
            }
            refresh()
        }

        override func viewDidHide() { super.viewDidHide(); refresh() }
        override func viewDidUnhide() { super.viewDidUnhide(); refresh() }

        private func refresh() {
            changed?(window?.isVisible == true && !isHiddenOrHasHiddenAncestor
                     && window?.occlusionState.contains(.visible) == true)
        }
    }
}
