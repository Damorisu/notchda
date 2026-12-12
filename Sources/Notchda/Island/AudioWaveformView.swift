import AppKit
import QuartzCore
import SwiftUI

enum WaveformMotion {
    static func shouldAnimate(playing: Bool, visible: Bool, attached: Bool,
                              reduceMotion: Bool, sleeping: Bool, lowPower: Bool) -> Bool {
        playing && visible && attached && !reduceMotion && !sleeping && !lowPower
    }

}

private struct NativeAudioWaveformView: NSViewRepresentable {
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    let source: AudioWaveformView
    func makeNSView(context: Context) -> WaveformLayerView { WaveformLayerView(frame: .zero) }
    func updateNSView(_ view: WaveformLayerView, context: Context) {
        view.configure(playing: source.isPlaying, visible: source.isVisible, count: source.barCount,
                       color: NSColor(source.tint), glow: source.glowRadius,
                       reduceMotion: source.reduceMotion || systemReduceMotion,
                       style: source.style, seed: source.trackSeed, bundle: source.bundleID,
                       capture: source.reactsToAudio)
    }
    static func dismantleNSView(_ view: WaveformLayerView, coordinator: ()) { view.stop() }
}

final class WaveformLayerView: NSView {
    private let gradient = CAGradientLayer()
    private let shape = CAShapeLayer()
    private let caps = CAShapeLayer()
    private var displayLink: CADisplayLink?
    private var capture: AnyObject?
    private var captureFailed = false
    private var silence = AudioSilenceFallback()
    private var dynamics = VisualizationDynamics()
    private var hasConfigured = false
    private var playing = false
    private var visible = true
    private var reduced = false
    private var sleeping = false
    private var style = AudioVisualizationStyle.mirrorPeak
    private var seed: UInt64 = 0
    private var bundle = ""
    private var wantsCapture = false
    private var observers: [Task<Void, Never>] = []
    private var windowObserver: Task<Void, Never>?
    var animatedBarCount: Int { displayLink == nil ? 0 : 6 }
    var renderedBounds: CGRect { shape.path?.boundingBoxOfPath ?? .null }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        gradient.mask = shape
        gradient.startPoint = CGPoint(x: 0, y: 0)
        gradient.endPoint = CGPoint(x: 1, y: 1)
        layer?.addSublayer(gradient)
        caps.fillColor = NSColor.white.cgColor
        layer?.addSublayer(caps)
        let workspace = NSWorkspace.shared.notificationCenter
        observers = [
            observeNotifications(NSWorkspace.screensDidSleepNotification, on: workspace) { [weak self] in self?.sleeping = true; self?.updateMotion() },
            observeNotifications(NSWorkspace.screensDidWakeNotification, on: workspace) { [weak self] in self?.sleeping = false; self?.updateMotion() },
            observeNotifications(.NSProcessInfoPowerStateDidChange) { [weak self] in self?.updateMotion() }
        ]
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    deinit { observers.forEach { $0.cancel() }; windowObserver?.cancel() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        windowObserver?.cancel()
        windowObserver = window.map { observeNotifications(NSWindow.didChangeOcclusionStateNotification, object: $0) { [weak self] in self?.updateMotion() } }
        updateMotion()
    }
    override func viewDidHide() { super.viewDidHide(); updateMotion() }
    override func viewDidUnhide() { super.viewDidUnhide(); updateMotion() }
    override func layout() { super.layout(); render() }

    func configure(playing: Bool, visible: Bool, count: Int, color: NSColor, glow: CGFloat,
                   reduceMotion: Bool, style: AudioVisualizationStyle = .mirrorPeak,
                   seed: UInt64 = 0, bundle: String = "", capture: Bool = false) {
        if !hasConfigured || self.seed != seed {
            dynamics = VisualizationDynamics()
            dynamics.advance(SyntheticBands.values(time: 0.27, seed: seed))
        }
        hasConfigured = true
        if self.seed != seed || self.bundle != bundle || wantsCapture != capture {
            stopCapture(); captureFailed = false; silence = AudioSilenceFallback()
        }
        self.playing = playing; self.visible = visible; reduced = reduceMotion
        self.style = style; self.seed = seed; self.bundle = bundle; wantsCapture = capture
        gradient.colors = [color.blended(withFraction: 0.38, of: .white)!.cgColor, color.cgColor,
                           color.blended(withFraction: 0.22, of: .black)!.cgColor]
        updateMotion(); render()
    }
    func stop() {
        displayLink?.invalidate(); displayLink = nil; stopCapture()
        MediaBassPulseBus.publish(seed: seed, bass: 0)
        observers.forEach { $0.cancel() }; observers.removeAll()
        windowObserver?.cancel(); windowObserver = nil
    }
    private func stopCapture() {
        if #available(macOS 14.2, *) { (capture as? ProcessAudioCapture)?.stop() }
        capture = nil
    }
    private func updateMotion() {
        let attached = window?.isVisible == true && !isHiddenOrHasHiddenAncestor && window?.occlusionState.contains(.visible) == true
        let animate = WaveformMotion.shouldAnimate(playing: playing, visible: visible, attached: attached,
            reduceMotion: reduced, sleeping: sleeping, lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled)
        guard animate else {
            displayLink?.invalidate(); displayLink = nil; stopCapture()
            MediaBassPulseBus.publish(seed: seed, bass: 0)
            return
        }
        if displayLink == nil {
            let link = self.displayLink(target: self, selector: #selector(tick))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 30, preferred: 30)
            link.add(to: .main, forMode: .common); displayLink = link
        }
        if wantsCapture && !captureFailed && capture == nil && !DiagnosticIsolation.isActive {
            if #available(macOS 14.2, *) {
                let tap = ProcessAudioCapture()
                if tap.start(bundleID: bundle) { capture = tap }
                else { captureFailed = true }
            }
        }
    }
    @objc private func tick() {
        var bands = SyntheticBands.values(time: CACurrentMediaTime(), seed: seed)
        if #available(macOS 14.2, *), let tap = capture as? ProcessAudioCapture {
            let live = tap.bands.snapshot()
            if silence.update(bands: live, dt: 1 / 30) { stopCapture(); captureFailed = true }
            else if (live.max() ?? 0) >= 0.008 { bands = live }
        }
        dynamics.advance(bands)
        MediaBassPulseBus.publish(seed: seed, bass: dynamics.levels[0])
        render()
    }
    private func render() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let path = CGMutablePath(), peakPath = CGMutablePath()
        let width = bounds.width / 6
        let height = bounds.height * 0.92
        switch style {
        case .mirrorPeak:
            for i in 0..<6 {
                let amplitude = max(0.12, dynamics.levels[i]) * height / 2
                let x = CGFloat(i) * width + 0.6
                path.addRoundedRect(in: CGRect(x: x, y: bounds.midY - amplitude, width: max(1, width - 1.2), height: amplitude * 2), cornerWidth: 0.8, cornerHeight: 0.8)
                let peak = max(0.12, dynamics.peaks[i]) * height / 2
                for sign in [-1.0, 1.0] {
                    peakPath.addRect(CGRect(x: x, y: bounds.midY + sign * peak - 0.4, width: max(1, width - 1.2), height: 0.8))
                }
            }
        case .dotMatrix:
            let cellWidth = bounds.width / 5, cellHeight = bounds.height / 6
            for x in 0..<5 {
                let lit = max(1, Int(ceil(dynamics.levels[x] * 6)))
                for y in 0..<lit {
                    path.addRoundedRect(in: CGRect(x: CGFloat(x) * cellWidth + 0.5, y: CGFloat(y) * cellHeight + 0.4, width: cellWidth - 1, height: cellHeight - 0.8), cornerWidth: 0.4, cornerHeight: 0.4)
                }
            }
        case .jellyWave:
            let points = (0..<6).map { CGPoint(x: CGFloat($0) * bounds.width / 5, y: bounds.midY + max(0.1, dynamics.levels[$0]) * height / 2) }
            path.move(to: points[0])
            for i in 1..<6 {
                let previous = points[i - 1], current = points[i], mid = (previous.x + current.x) / 2
                path.addCurve(to: current, control1: CGPoint(x: mid, y: previous.y), control2: CGPoint(x: mid, y: current.y))
            }
            for i in stride(from: 5, through: 0, by: -1) {
                let current = CGPoint(x: points[i].x, y: bounds.height - points[i].y)
                if i == 5 { path.addLine(to: current) }
                else {
                    let previous = CGPoint(x: points[i + 1].x, y: bounds.height - points[i + 1].y), mid = (previous.x + current.x) / 2
                    path.addCurve(to: current, control1: CGPoint(x: mid, y: previous.y), control2: CGPoint(x: mid, y: current.y))
                }
            }
            path.closeSubpath()
        }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        gradient.frame = bounds; shape.frame = bounds; shape.path = path
        caps.frame = bounds; caps.path = peakPath
        CATransaction.commit()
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
    var style: AudioVisualizationStyle = .mirrorPeak
    var trackSeed: UInt64 = 0
    var bundleID = ""
    var reactsToAudio = false
    var body: some View {
        let native = NativeAudioWaveformView(source: self)
        if auditImageRendering { AuditNativeSnapshot(content: native) } else { native }
    }
}
