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

struct MediaAmbientBackground: View, Animatable {
    let outgoing: NowPlayingTrack?
    let incoming: NowPlayingTrack?
    var progress: CGFloat
    let playing: Bool
    let enabled: Bool
    @State private var attached = false
    @State private var phase = 0.0
    @State private var startedAt = Date()

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let active = enabled && playing && attached
        let target = AmbientPaletteCache.shared.palette(for: incoming)
        let source = outgoing.map { AmbientPaletteCache.shared.palette(for: $0) } ?? target
        let palette = source.interpolated(to: target, t: Double(progress))
        TimelineView(.animation(minimumInterval: 1.0 / 15, paused: !active)) { timeline in
            let time = phase + (active ? timeline.date.timeIntervalSince(startedAt) : 0)
            Canvas { context, size in
                let colors = [palette.primary, palette.secondary, palette.tertiary].map {
                    MediaAmbientContrast.color($0, playing: playing).color
                }
                let drift = sin(time * 0.16) * 0.20
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                    Gradient(colors: colors),
                    startPoint: CGPoint(x: size.width * (0.05 + drift), y: 0),
                    endPoint: CGPoint(x: size.width * (0.95 - drift), y: size.height)))
            }
        }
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
