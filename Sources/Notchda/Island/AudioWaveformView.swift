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
    @Environment(\.islandTabActive) private var tabActive
    let source: AudioWaveformView
    func makeNSView(context: Context) -> WaveformLayerView { WaveformLayerView(frame: .zero) }
    func updateNSView(_ view: WaveformLayerView, context: Context) {
        view.configure(playing: source.isPlaying, visible: tabActive && source.isVisible, count: source.barCount,
                       color: NSColor(source.tint), glow: source.glowRadius,
                       reduceMotion: source.reduceMotion || systemReduceMotion,
                       style: source.style, seed: source.trackSeed, bundle: source.bundleID,
                       capture: source.reactsToAudio, palette: source.palette, moodHint: source.moodHint)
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
    private let waveStrands = [CAShapeLayer(), CAShapeLayer(), CAShapeLayer()]
    private var moodProfile = SyntheticMoodProfile.derive(seed: 0, hint: nil)
    private var moodHint: TrackMoodHint?
    private var smoothedMood = AudioFeatureSnapshot()
    private var lastLiveMood = AudioFeatureSnapshot()
    private var liveMix = 0.0
    private var wavePhase = 0.0
    private var presence = PlaybackPresenceEnvelope()
    private let ribbons = [CAShapeLayer(), CAShapeLayer()]
    private let edgeFade = CAGradientLayer()
    private var columns = 6
    private var phase: Double = 0
    private var glow: CGFloat = 0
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
        waveStrands.reversed().forEach {
            $0.fillColor = nil; $0.lineCap = .round; $0.lineJoin = .round
            $0.isHidden = true; layer?.addSublayer($0)
        }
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
        // A hidden waveform will revisit motion when activated.
        guard visible, window != nil else { return }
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
                   seed: UInt64 = 0, bundle: String = "", capture: Bool = false, palette: NotchOklabPalette? = nil, moodHint: TrackMoodHint? = nil) {
        if !hasConfigured || reduceMotion { presence.snap(playing: playing) }
        if !hasConfigured || self.seed != seed || self.moodHint != moodHint {
            self.moodHint = moodHint
            moodProfile = SyntheticMoodProfile.derive(seed: seed, hint: moodHint)
            smoothedMood = moodProfile.snapshot(at: 0.02)
            liveMix = 0
        }
        if !hasConfigured || self.seed != seed {
            dynamics = VisualizationDynamics()
            dynamics.advance(SyntheticBands.values(time: 0.02, seed: seed))
        }
        hasConfigured = true
        if self.seed != seed || self.bundle != bundle || wantsCapture != capture {
            stopCapture(); captureFailed = false; silence = AudioSilenceFallback()
        }
        columns = count >= 12 ? 14 : 6
        self.glow = glow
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
                return NSColor(srgbRed: OklabColor.linearToSRGB(rgb.red), green: OklabColor.linearToSRGB(rgb.green), blue: OklabColor.linearToSRGB(rgb.blue), alpha: 1)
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
        stopMotion()
        observers.forEach { $0.cancel() }; observers.removeAll()
        windowObserver?.cancel(); windowObserver = nil
    }
    private func stopMotion() {
        stopCapture()
        // A hidden mount must not silence another waveform with the same seed.
        guard let displayLink else { return }
        displayLink.invalidate()
        self.displayLink = nil
        MediaBassPulseBus.publish(seed: seed, bass: 0)
    }
    private func stopCapture() {
        if #available(macOS 14.2, *) { (capture as? ProcessAudioCapture)?.stopAsync() }
        capture = nil
    }
    private func updateMotion() {
        guard visible else { stopMotion(); return }
        let attached = window?.isVisible == true && !isHiddenOrHasHiddenAncestor && window?.occlusionState.contains(.visible) == true
        let animate = WaveformMotion.shouldAnimate(playing: playing, visible: visible, attached: attached,
            reduceMotion: reduced, sleeping: sleeping, lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled)
        let settling = style == .waveLine && !playing && visible && attached && !reduced && !sleeping
            && !ProcessInfo.processInfo.isLowPowerModeEnabled && presence.value > 0.004
        if !playing { stopCapture() }
        guard animate || settling else {
            stopMotion()
            return
        }
        if displayLink == nil {
            let link = self.displayLink(target: self, selector: #selector(tick))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 30, preferred: 30)
            link.add(to: .main, forMode: .common); displayLink = link
        }
        if playing && wantsCapture && !captureFailed && capture == nil && !DiagnosticIsolation.isActive {
            if #available(macOS 14.2, *) {
                let tap = ProcessAudioCapture()
                capture = tap
                tap.startAsync(bundleID: bundle) { [weak self, weak tap] started in
                    guard let self, let tap, self.capture as? ProcessAudioCapture === tap else { return }
                    if !started { self.capture = nil; self.captureFailed = true }
                }
            }
        }
    }
    private var lastBudgetFrame = 0.0
    @objc private func tick() {
        let previousFrame = lastBudgetFrame
        guard TransitionRenderBudget.shouldRender(last: &lastBudgetFrame) else { return }
        let dt = previousFrame > 0 ? min(0.1, lastBudgetFrame - previousFrame) : 1.0 / 30
        var bands = SyntheticBands.values(time: CACurrentMediaTime(), seed: seed)
        if #available(macOS 14.2, *), let tap = capture as? ProcessAudioCapture {
            let live = tap.bands.snapshot()
            if silence.update(bands: live, dt: dt) { stopCapture(); captureFailed = true }
            else if (live.max() ?? 0) >= 0.008 { bands = live }
        }
        if style == .waveLine {
            let synthetic = moodProfile.snapshot(at: CACurrentMediaTime())
            var live: AudioFeatureSnapshot?
            if #available(macOS 14.2, *), let tap = capture as? ProcessAudioCapture {
                live = tap.bands.featureSnapshot()
            }
            if let live { lastLiveMood = live }
            let target = live != nil && (live?.loudness ?? 0) > 0.008 ? 1.0 : 0.0
            liveMix += (target - liveMix) * (1 - exp(-dt / 0.45))
            smoothedMood = synthetic.mixed(with: lastLiveMood, amount: liveMix)
            presence.advance(playing: playing, dt: dt)
            wavePhase = (wavePhase + smoothedMood.flowSpeed * dt * (0.20 + 0.80 * presence.value)).truncatingRemainder(dividingBy: 2 * .pi * 1024)
        }
        phase += dt
        renderedFrameCount += 1
        Self.totalRenderedFrameCount += 1
        dynamics.advance(bands)
        MediaBassPulseBus.publish(seed: seed, bass: dynamics.levels[0])
        render()
        if style == .waveLine && !playing && presence.value == 0 { updateMotion() }
    }
    private func render() {
        guard albumColors.count >= 3 else { return }
        guard bounds.width > 0, bounds.height > 0 else { return }
        if style == .waveLine { renderWaveLine(); return }
        shape.fillColor = NSColor.white.cgColor; shape.strokeColor = nil
        gradient.colors = [albumColors[0].cgColor, albumColors[1].cgColor,
                           albumColors[2].blended(withFraction: 0.65, of: .white)!.cgColor]
        waveStrands.forEach { $0.isHidden = true; $0.path = nil }
        let path = CGMutablePath(), peakPath = CGMutablePath()
        let offPath = CGMutablePath()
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
            let baseline = bounds.midY
            let capGap: CGFloat = large ? 2.5 : 1
            let halfHeight = max(1, bounds.height / 2 - capGap - 1)
            for i in 0..<columns {
                let amplitude = VisualizationLevel.mapped(level(dynamics.levels, i)) * halfHeight
                let x = CGFloat(i) * width + 0.6
                let barWidth = max(1, width - (large ? 3 : 1.2))
                path.addRoundedRect(in: CGRect(x: x, y: baseline - amplitude,
                    width: barWidth, height: amplitude * 2),
                    cornerWidth: barWidth / 2, cornerHeight: barWidth / 2)
                let peak = VisualizationLevel.mapped(level(dynamics.peaks, i)) * halfHeight
                peakPath.addRect(CGRect(x: x, y: baseline + peak + capGap, width: barWidth, height: 0.8))
            }
        case .dotMatrix:
            let rows = large ? 8 : 6
            let dotColumns = large ? 14 : 5
            let cellWidth = bounds.width / CGFloat(dotColumns)
            let cellHeight = bounds.height / CGFloat(rows)
            for x in 0..<dotColumns {
                let lit = max(1, Int(ceil(VisualizationLevel.mapped(level(dynamics.levels, x)) * Double(rows))))
                let peak = min(rows - 1, max(0, Int(VisualizationLevel.mapped(level(dynamics.peaks, x)) * Double(rows))))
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
        case .jellyWave, .waveLine:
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
        for (index, layer) in ribbons.enumerated() {
            layer.frame = bounds
            layer.path = style == .jellyWave ? ribbon(index + 1) : nil
            let ribbonColor = albumColors[index + 1]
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
    private func renderWaveLine() {
        let specs = WaveLineGeometry.strandSpecs(forHeight: bounds.height)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        edgeFade.frame = bounds; gradient.frame = bounds; shape.frame = bounds
        shape.fillColor = nil; shape.strokeColor = NSColor.white.cgColor
        shape.lineCap = .round; shape.lineJoin = .round; shape.lineWidth = specs[0].lineWidth
        shape.path = WaveLineGeometry.path(size: bounds.size, strand: specs[0], mood: smoothedMood, phase: wavePhase, presence: presence.value)
        gradient.opacity = presence.value == 0 ? 0.32 : 1
        gradient.colors = [albumColors[0].cgColor, albumColors[1].cgColor,
            albumColors[2].blended(withFraction: 0.18 + 0.42 * smoothedMood.brightness, of: .white)!.cgColor]
        for (index, strand) in waveStrands.enumerated() {
            guard index + 1 < specs.count else { strand.isHidden = true; strand.path = nil; continue }
            let spec = specs[index + 1]
            strand.isHidden = false; strand.frame = bounds
            strand.path = WaveLineGeometry.path(size: bounds.size, strand: spec, mood: smoothedMood, phase: wavePhase, presence: presence.value)
            strand.lineWidth = spec.lineWidth
            strand.strokeColor = albumColors[(index + 1) % 3].cgColor
            strand.opacity = Float(spec.opacity(smoothedMood) * presence.value)
        }
        ribbons.forEach { $0.path = nil }; unlit.isHidden = true; caps.path = nil
        bassGlow.path = nil; bassGlow.shadowPath = nil; bassGlow.opacity = 0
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
    var moodHint: TrackMoodHint? = nil
    var body: some View {
        let native = NativeAudioWaveformView(source: self)
        if auditImageRendering { AuditNativeSnapshot(content: native) } else { native }
    }
}
