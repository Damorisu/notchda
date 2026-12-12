import AppKit
import SwiftUI

/// Layer-only pulse subscribers share the visible graph's low band, without view invalidations.
enum MediaBassPulseBus {
    private static var subscribers: [WeakPulseView] = []
    static func attach(_ view: BassPulseLayerView) {
        subscribers.removeAll { $0.view == nil || $0.view === view }
        subscribers.append(WeakPulseView(view: view))
    }
    static func publish(seed: UInt64, bass: Double) {
        subscribers.removeAll { $0.view == nil }
        for subscriber in subscribers { subscriber.view?.receive(seed: seed, bass: bass) }
    }
    private struct WeakPulseView { weak var view: BassPulseLayerView? }
}

struct MediaBassPulse: NSViewRepresentable {
    @Environment(\.islandTabActive) private var tabActive
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    let track: NowPlayingTrack
    let color: Color
    let reduceMotion: Bool
    var ambient = false
    func makeNSView(context: Context) -> BassPulseLayerView {
        let view = BassPulseLayerView()
        MediaBassPulseBus.attach(view)
        return view
    }
    func updateNSView(_ view: BassPulseLayerView, context: Context) {
        view.configure(seed: SyntheticBands.seed(track.transitionIdentifier), color: NSColor(color),
                       enabled: tabActive && track.isPlaying && !reduceMotion && !systemReduceMotion, ambient: ambient)
    }
}

final class BassPulseLayerView: NSView {
    private let halo = CAGradientLayer()
    private var seed: UInt64 = 0
    private var enabled = false
    private var ambient = false
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        halo.type = .radial
        halo.startPoint = CGPoint(x: 0.5, y: 0.5)
        halo.endPoint = CGPoint(x: 1, y: 1)
        layer?.addSublayer(halo)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func layout() { super.layout(); halo.frame = bounds.insetBy(dx: -8, dy: -8) }
    func configure(seed: UInt64, color: NSColor, enabled: Bool, ambient: Bool) {
        self.seed = seed; self.enabled = enabled; self.ambient = ambient
        halo.colors = [color.cgColor, color.withAlphaComponent(0).cgColor]
        if !enabled { receive(seed: seed, bass: 0) }
    }
    func receive(seed: UInt64, bass: Double) {
        guard self.seed == seed, enabled || halo.opacity != 0 else { return }
        let value = enabled ? min(1, max(0, bass)) : 0
        CATransaction.begin(); CATransaction.setDisableActions(true)
        halo.opacity = Float(value * (ambient ? 0.025 : 0.13))
        halo.transform = CATransform3DMakeScale(1 + value * 0.03, 1 + value * 0.03, 1)
        CATransaction.commit()
    }
}
