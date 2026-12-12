import AppKit
import QuartzCore
import SwiftUI

enum WaveformMotion {
    static func shouldAnimate(playing: Bool, visible: Bool, attached: Bool,
                              reduceMotion: Bool, sleeping: Bool, lowPower: Bool) -> Bool {
        playing && visible && attached && !reduceMotion && !sleeping && !lowPower
    }

    private static let cachedFractions: [[[CGFloat]]] = (1...8).map { count in
        (0..<count).map { makeFractions(bar: $0, count: count) }
    }

    static func fractions(bar: Int, count: Int) -> [CGFloat] {
        guard (1...8).contains(count), (0..<count).contains(bar) else {
            return makeFractions(bar: bar, count: count)
        }
        return cachedFractions[count - 1][bar]
    }

    private static func makeFractions(bar: Int, count: Int) -> [CGFloat] {
        let middle = Double(max(count - 1, 1)) / 2
        let envelope = 1 - abs(Double(bar) - middle) / max(middle, 1) * 0.10
        return (0...48).map { sample in
            let phase = Double(sample) / 48 * 2 * .pi
            let offset = Double(bar)
            let raw = 0.68 * sin(phase + offset * 1.03)
                + 0.32 * sin(2 * phase - offset * 0.71 + 0.8)
            let unit = min(max((raw + 1) * 0.5, 0), 1)
            return CGFloat((0.26 + 0.70 * unit * unit * (3 - 2 * unit)) * envelope)
        }
    }
}

/// The compositor interpolates these small cached layers. SwiftUI no longer
/// rebuilds a Canvas, its shadow, and the surrounding display list every frame.
private struct NativeAudioWaveformView: NSViewRepresentable {
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    let isPlaying: Bool
    var isVisible = true
    var barCount = 7
    var tint: Color = .white
    var glowRadius: CGFloat = 1.8
    var reduceMotion = false

    func makeNSView(context: Context) -> WaveformLayerView {
        let view = WaveformLayerView(frame: .zero)
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: WaveformLayerView, context: Context) {
        view.configure(playing: isPlaying, visible: isVisible, count: barCount,
                       color: NSColor(tint), glow: glowRadius,
                       reduceMotion: reduceMotion || systemReduceMotion)
    }

    static func dismantleNSView(_ view: WaveformLayerView, coordinator: ()) {
        view.stop()
    }
}

final class WaveformLayerView: NSView {
    private struct Configuration: Equatable {
        var playing: Bool
        var visible: Bool
        var count: Int
        var color: NSColor
        var glow: CGFloat
        var reduceMotion: Bool
    }

    private var configuration: Configuration?
    private var bars: [CALayer] = []
    private var laidOutSize = CGSize.zero
    private var sleeping = false
    private var observers: [Task<Void, Never>] = []
    private var windowObserver: Task<Void, Never>?
    private var isStopped = false
    private static let animationKey = "notchda.waveform.height"
    var animatedBarCount: Int { bars.filter { $0.animation(forKey: Self.animationKey) != nil }.count }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        setAccessibilityElement(false)
        let workspace = NSWorkspace.shared.notificationCenter
        observers = [
            observeNotifications(NSWorkspace.screensDidSleepNotification, on: workspace) { [weak self] in
                self?.sleeping = true
                self?.updateMotion()
            },
            observeNotifications(NSWorkspace.screensDidWakeNotification, on: workspace) { [weak self] in
                self?.sleeping = false
                self?.updateMotion()
            },
            observeNotifications(.NSProcessInfoPowerStateDidChange) { [weak self] in
                self?.updateMotion()
            }
        ]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        observers.forEach { $0.cancel() }
        windowObserver?.cancel()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        windowObserver?.cancel()
        windowObserver = window.map { window in
            observeNotifications(NSWindow.didChangeOcclusionStateNotification, object: window) { [weak self] in
                self?.updateMotion()
            }
        }
        updateMotion()
    }

    override func viewDidHide() { super.viewDidHide(); updateMotion() }
    override func viewDidUnhide() { super.viewDidUnhide(); updateMotion() }

    override func layout() {
        super.layout()
        guard bounds.size != laidOutSize else { return }
        laidOutSize = bounds.size
        updateGeometry()
    }

    func configure(playing: Bool, visible: Bool, count: Int, color: NSColor,
                   glow: CGFloat, reduceMotion: Bool) {
        let next = Configuration(playing: playing, visible: visible, count: min(max(count, 1), 8),
                                 color: color, glow: glow, reduceMotion: reduceMotion)
        guard configuration != next else { return }
        let previous = configuration
        configuration = next
        if let previous, previous.count == next.count, previous.color == next.color,
           previous.glow == next.glow, previous.playing == next.playing {
            updateMotion()
            return
        }
        if bars.count != next.count {
            bars.forEach { $0.removeFromSuperlayer() }
            bars = (0..<next.count).map { _ in
                let bar = CALayer()
                bar.shadowOffset = .zero
                layer?.addSublayer(bar)
                return bar
            }
        }
        updateGeometry()
    }

    func stop() {
        isStopped = true
        bars.forEach { $0.removeAllAnimations() }
        observers.forEach { $0.cancel() }
        observers.removeAll()
        windowObserver?.cancel()
        windowObserver = nil
    }

    private func updateGeometry() {
        guard let configuration else { return }
        let spacing: CGFloat = bounds.width <= 20 ? 1.5 : 2
        let width = max(1.4, (max(1, bounds.width - 4) - spacing * CGFloat(bars.count - 1)) / CGFloat(bars.count))
        let height = max(1, bounds.height - 3)
        let resting: [CGFloat] = [0.28, 0.43, 0.34, 0.48, 0.30]
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, bar) in bars.enumerated() {
            bar.removeAnimation(forKey: Self.animationKey)
            bar.bounds = CGRect(x: 0, y: 0, width: width, height: max(2.5, height * resting[index % resting.count]))
            bar.position = CGPoint(x: 2 + CGFloat(index) * (width + spacing) + width / 2, y: bounds.midY)
            bar.cornerRadius = width / 2
            bar.backgroundColor = configuration.color.withAlphaComponent(configuration.playing ? 0.96 : 0.58).cgColor
            bar.shadowColor = configuration.color.cgColor
            bar.shadowOpacity = configuration.playing ? 0.34 : 0.12
            bar.shadowRadius = configuration.glow
        }
        CATransaction.commit()
        updateMotion()
    }

    private func updateMotion() {
        guard let configuration else { return }
        let attached = window?.isVisible == true && !isHiddenOrHasHiddenAncestor
            && window?.occlusionState.contains(.visible) == true
        let animate = !isStopped && WaveformMotion.shouldAnimate(
            playing: configuration.playing, visible: configuration.visible, attached: attached,
            reduceMotion: configuration.reduceMotion, sleeping: sleeping,
            lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled
        )
        for (index, bar) in bars.enumerated() {
            guard animate, bounds.width > 0, bounds.height > 0 else {
                bar.removeAnimation(forKey: Self.animationKey)
                continue
            }
            guard bar.animation(forKey: Self.animationKey) == nil else { continue }
            let animation = CAKeyframeAnimation(keyPath: "bounds.size.height")
            animation.values = WaveformMotion.fractions(bar: index, count: bars.count).map {
                NSNumber(value: Double(max(2.5, (bounds.height - 3) * $0)))
            }
            animation.duration = 1.65 + Double(index) * 0.17
            animation.calculationMode = .cubic
            animation.repeatCount = .infinity
            bar.add(animation, forKey: Self.animationKey)
        }
    }
}

struct AudioWaveformView: View {
    @Environment(\.auditImageRendering) private var auditImageRendering
    let isPlaying: Bool
    var isVisible = true
    var barCount = 7
    var tint: Color = .white
    var glowRadius: CGFloat = 1.8
    var reduceMotion = false
    var body: some View {
        let native = NativeAudioWaveformView(isPlaying: isPlaying, isVisible: isVisible, barCount: barCount, tint: tint, glowRadius: glowRadius, reduceMotion: reduceMotion)
        if auditImageRendering {
            AuditNativeSnapshot(content: native)
        } else {
            native
        }
    }
}
