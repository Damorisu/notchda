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
                       capture: source.reactsToAudio, palette: source.palette)
    }
    static func dismantleNSView(_ view: WaveformLayerView, coordinator: ()) { view.stop() }
}

final class WaveformLayerView: NSView {
    private let gradient = CAGradientLayer()
    private let shape = CAShapeLayer()
    private let caps = CAShapeLayer()
    private let unlit = CAShapeLayer()
    private let bassGlow = CAShapeLayer()
    private var gridSize = CGSize.zero
    private let reflection = CAShapeLayer()
    private let ribbons = [CAShapeLayer(), CAShapeLayer()]
    private let edgeFade = CAGradientLayer()
    private var columns = 6
    private var phase: Double = 0
    private var glow: CGFloat = 0
    private var tint = NSColor.white
    private var albumColors: [NSColor] = []
    private(set) var renderedFrameCount = 0
    private(set) static var totalRenderedFrameCount = 0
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
    var motionStatus: String {
        "playing=\(playing),visible=\(visible),window=\(window?.isVisible == true),hidden=\(isHiddenOrHasHiddenAncestor),occluded=\(window?.occlusionState.contains(.visible) != true),reduceMotion=\(reduced),sleeping=\(sleeping),lowPower=\(ProcessInfo.processInfo.isLowPowerModeEnabled)"
    }
    var animatedBarCount: Int { displayLink == nil ? 0 : columns }
    var renderedBounds: CGRect { shape.path?.boundingBoxOfPath ?? .null }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        gradient.mask = shape
        gradient.startPoint = CGPoint(x: 0, y: 0)
        gradient.endPoint = CGPoint(x: 0, y: 1)
        bassGlow.shadowRadius = 5
        bassGlow.shadowOpacity = 0.2
        bassGlow.shadowOffset = .zero
        layer?.addSublayer(bassGlow)
        layer?.addSublayer(unlit)
        layer?.addSublayer(reflection)
        layer?.addSublayer(gradient)
        ribbons.forEach { layer?.addSublayer($0) }
        edgeFade.colors = [NSColor.clear.cgColor, NSColor.white.cgColor, NSColor.white.cgColor, NSColor.clear.cgColor]
        edgeFade.locations = [0, 0.08, 0.92, 1]
        edgeFade.startPoint = CGPoint(x: 0, y: 0.5)
        edgeFade.endPoint = CGPoint(x: 1, y: 0.5)
        layer?.mask = edgeFade
        caps.shadowColor = NSColor.white.cgColor
        caps.shadowRadius = 4
        caps.shadowOffset = .zero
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
        // Attachment can precede window visibility. Retry after AppKit commits it.
        DispatchQueue.main.async { [weak self] in self?.updateMotion() }
    }
    override func viewDidHide() { super.viewDidHide(); updateMotion() }
    override func viewDidUnhide() { super.viewDidUnhide(); updateMotion() }
    override func layout() { super.layout(); updateMotion(); render() }
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties(); updateMotion()
    }

    func configure(playing: Bool, visible: Bool, count: Int, color: NSColor, glow: CGFloat,
                   reduceMotion: Bool, style: AudioVisualizationStyle = .mirrorPeak,
                   seed: UInt64 = 0, bundle: String = "", capture: Bool = false, palette: NotchOklabPalette? = nil) {
        if !hasConfigured || self.seed != seed {
            dynamics = VisualizationDynamics()
            dynamics.advance(SyntheticBands.values(time: 0.02, seed: seed))
        }
        hasConfigured = true
        if self.seed != seed || self.bundle != bundle || wantsCapture != capture {
            stopCapture(); captureFailed = false; silence = AudioSilenceFallback()
        }
        columns = count >= 12 ? 14 : 6
        self.tint = color; self.glow = glow
        self.playing = playing; self.visible = visible; reduced = reduceMotion
        self.style = style; self.seed = seed; self.bundle = bundle; wantsCapture = capture
        albumColors = palette.map { palette in
            [palette.primary, palette.secondary, palette.tertiary].enumerated().map { index, value in
                let bright = value.withAdjustedPolar(
                    minLuminance: 0.76 + Double(index) * 0.045,
                    maxLuminance: 0.76 + Double(index) * 0.045,
                    minChroma: 0.12, maxChroma: 0.20, chromaScale: 1.45,
                    fallbackHueRadians: value.hueRadians)
                let rgb = bright.toLinearRGB()
                func encode(_ value: Double) -> Double {
                    value <= 0.0031308 ? value * 12.92 : 1.055 * pow(value, 1 / 2.4) - 0.055
                }
                return NSColor(srgbRed: encode(rgb.red), green: encode(rgb.green), blue: encode(rgb.blue), alpha: 1)
            }
        } ?? []
        if albumColors.isEmpty {
            let rgb = color.usingColorSpace(.sRGB) ?? .white
            let base = OklabColor.fromSRGB(red: rgb.redComponent, green: rgb.greenComponent, blue: rgb.blueComponent)
            albumColors = [0.76, 0.805, 0.85].map { lightness in
                let value = base.withAdjustedPolar(minLuminance: lightness, maxLuminance: lightness,
                    minChroma: 0.12, maxChroma: 0.20, chromaScale: 1.45,
                    fallbackHueRadians: base.hueRadians).toLinearRGB()
                return NSColor(srgbRed: OklabColor.linearToSRGB(value.red),
                               green: OklabColor.linearToSRGB(value.green),
                               blue: OklabColor.linearToSRGB(value.blue), alpha: 1)
            }
        }
        gradient.colors = [albumColors[0].cgColor, albumColors[1].cgColor,
                           albumColors[2].blended(withFraction: 0.65, of: .white)!.cgColor]
        gradient.locations = [0, 0.65, 1]
        bassGlow.fillColor = albumColors[0].withAlphaComponent(0.22).cgColor
        bassGlow.shadowColor = albumColors[0].cgColor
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
        phase += 1 / 30
        renderedFrameCount += 1
        Self.totalRenderedFrameCount += 1
        dynamics.advance(bands)
        MediaBassPulseBus.publish(seed: seed, bass: dynamics.levels[0])
        render()
    }
    private func render() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let path = CGMutablePath(), peakPath = CGMutablePath()
        let offPath = CGMutablePath(), reflected = CGMutablePath()
        let rebuildGrid = unlit.path == nil || gridSize != bounds.size
        let large = columns == 14
        let width = bounds.width / CGFloat(columns)
        let height = bounds.height * 0.92
        func level(_ values: [Double], _ index: Int) -> Double {
            let position = Double(index) * 5 / Double(columns - 1)
            let lower = Int(position), upper = min(5, lower + 1)
            return values[lower] + (values[upper] - values[lower]) * (position - Double(lower))
        }
        switch style {
        case .mirrorPeak:
            let baseline = large ? bounds.height * 0.40 : bounds.midY
            for i in 0..<columns {
                let amplitude = max(0.12, level(dynamics.levels, i)) * height * (large ? 0.43 : 0.5)
                let x = CGFloat(i) * width + 0.6
                let barWidth = max(1, width - (large ? 3 : 1.2))
                path.addRoundedRect(in: CGRect(x: x, y: large ? baseline : baseline - amplitude, width: barWidth, height: large ? amplitude : amplitude * 2), cornerWidth: barWidth / 2, cornerHeight: barWidth / 2)
                if large { reflected.addRoundedRect(in: CGRect(x: x, y: baseline - amplitude, width: barWidth, height: amplitude), cornerWidth: barWidth / 2, cornerHeight: barWidth / 2) }
                let peak = max(0.12, level(dynamics.peaks, i)) * height * (large ? 0.43 : 0.5)
                peakPath.addRect(CGRect(x: x, y: min(bounds.height - 1, baseline + peak), width: barWidth, height: 0.8))
                if !large { peakPath.addRect(CGRect(x: x, y: baseline - peak, width: barWidth, height: 0.8)) }
            }
        case .dotMatrix:
            let rows = large ? 8 : 6
            let dotColumns = large ? 14 : 5
            let cellWidth = bounds.width / CGFloat(dotColumns)
            let cellHeight = bounds.height / CGFloat(rows)
            for x in 0..<dotColumns {
                let lit = max(1, Int(ceil(level(dynamics.levels, x) * Double(rows))))
                let peak = min(rows - 1, max(0, Int(level(dynamics.peaks, x) * Double(rows))))
                for y in 0..<rows {
                    let rect = CGRect(x: CGFloat(x) * cellWidth + 0.5, y: CGFloat(y) * cellHeight + 0.4, width: cellWidth - 1, height: cellHeight - 0.8)
                    if rebuildGrid { offPath.addRoundedRect(in: rect, cornerWidth: 0.6, cornerHeight: 0.6) }
                    if y < lit {
                        if large { path.addRect(rect) }
                        else { path.addRoundedRect(in: rect, cornerWidth: 0.6, cornerHeight: 0.6) }
                    }
                    if y == peak {
                        if large { peakPath.addRect(rect) }
                        else { peakPath.addRoundedRect(in: rect, cornerWidth: 0.6, cornerHeight: 0.6) }
                    }
                }
            }
        case .jellyWave:
            break
        }
        func ribbon(_ index: Int) -> CGPath {
            let result = CGMutablePath()
            let steps = 24
            for side in [1.0, -1.0] {
                let indices = side > 0 ? Array(0...steps) : Array((0...steps).reversed())
                for i in indices {
                    let x = Double(i) / Double(steps)
                    let envelope = sin(x * .pi)
                    let wave = sin(x * .pi * 3 + phase * 2.4 + Double(index) * 1.9)
                    let center = bounds.midY + envelope * wave * height * 0.19
                    let thickness = height * (0.07 + dynamics.levels[index * 2] * 0.17) * (0.3 + 0.7 * envelope)
                    let point = CGPoint(x: x * bounds.width, y: center + side * thickness)
                    if i == 0 && side > 0 { result.move(to: point) } else { result.addLine(to: point) }
                }
            }
            result.closeSubpath()
            return result
        }
        if style == .jellyWave { path.addPath(ribbon(0)) }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        edgeFade.frame = bounds
        gradient.frame = bounds; shape.frame = bounds; shape.path = path
        gradient.opacity = style == .jellyWave ? 0.86 : 1
        unlit.frame = bounds
        if style == .dotMatrix && rebuildGrid { unlit.path = offPath; gridSize = bounds.size }
        unlit.isHidden = style != .dotMatrix
        unlit.fillColor = NSColor.white.withAlphaComponent(0.06).cgColor
        reflection.frame = bounds; reflection.path = reflected
        reflection.fillColor = albumColors[0].withAlphaComponent(0.36).cgColor
        for (index, layer) in ribbons.enumerated() {
            layer.frame = bounds
            layer.path = style == .jellyWave ? ribbon(index + 1) : nil
            let ribbonColor = albumColors.isEmpty ? tint : albumColors[index + 1]
            layer.fillColor = ribbonColor.withAlphaComponent(0.68).cgColor
            layer.strokeColor = ribbonColor.blended(withFraction: 0.6, of: .white)!.withAlphaComponent(0.9).cgColor
            layer.lineWidth = 0.7
            layer.compositingFilter = "screenBlendMode"
        }
        bassGlow.frame = bounds
        bassGlow.path = path
        bassGlow.shadowPath = path
        bassGlow.opacity = glow > 0 ? Float(0.25 + dynamics.levels[0] * 0.65) : 0
        caps.shadowPath = peakPath
        caps.shadowOpacity = Float(0.3 + dynamics.levels[0] * 0.6)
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
    var palette: NotchOklabPalette? = nil
    var body: some View {
        let native = NativeAudioWaveformView(source: self)
        if auditImageRendering { AuditNativeSnapshot(content: native) } else { native }
    }
}
