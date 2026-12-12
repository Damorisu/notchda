import Foundation
import Accelerate

nonisolated enum AudioVisualizationStyle: String, CaseIterable, Identifiable {
    case mirrorPeak, dotMatrix, jellyWave, waveLine
    var id: String { rawValue }
    var title: String {
        switch self {
        case .mirrorPeak: "미러 피크"
        case .dotMatrix: "도트 매트릭스"
        case .jellyWave: "젤리 웨이브"
        case .waveLine: "파선"
        }
    }
    var next: Self { Self.allCases[(Self.allCases.firstIndex(of: self)! + 1) % Self.allCases.count] }
}

/// Shared perceptual scale for expanded graphs and compact notch wings.
nonisolated enum VisualizationLevel {
    static func mapped(_ value: Double) -> Double {
        // Preserve a 20% resting body while opening up the rhythmic range.
        0.2 + 0.8 * pow(min(1, max(0, (value - 0.2) / 0.8)), 0.6)
    }
}

nonisolated struct VisualizationDynamics {
    private(set) var levels = [Double](repeating: 0, count: 6)
    private(set) var peaks = [Double](repeating: 0, count: 6)
    private var holds = [Double](repeating: 0, count: 6)
    private var levelVelocities = [Double](repeating: 0, count: 6)
    private var velocities = [Double](repeating: 0, count: 6)

    mutating func advance(_ input: [Double], dt: Double = 1 / 30) {
        guard !input.isEmpty else { return }
        for i in levels.indices {
            let value = min(1, max(0, input[i % input.count]))
            if value >= levels[i] {
                levels[i] += (value - levels[i]) * 0.78
                levelVelocities[i] = 0
            } else {
                levelVelocities[i] += dt * 12
                levels[i] = max(value, levels[i] - levelVelocities[i] * dt)
            }
            if levels[i] >= peaks[i] {
                peaks[i] = levels[i]; holds[i] = 0.25; velocities[i] = 0
            } else if holds[i] > 0 { holds[i] -= dt }
            else {
                velocities[i] += dt * 2.8
                peaks[i] = max(levels[i], peaks[i] - velocities[i] * dt)
            }
        }
    }
}

nonisolated enum SyntheticBands {
    static func seed(_ track: String) -> UInt64 {
        track.utf8.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1)) &* 1099511628211 }
    }
    static func values(time: Double, seed: UInt64) -> [Double] {
        let bpm = 96 + Double(seed % 33)
        let beat = time * bpm / 60
        let offset = Double(seed % 997) / 997
        return (0..<6).map { index in
            let subdivisions = index < 2 ? 1.0 : index < 4 ? 2.0 : 4.0
            let shifted = beat * subdivisions + (index == 0 ? 0 : Double(index) * 0.173 + offset * 0.3)
            let phase = shifted - floor(shifted)
            let envelope = phase < 0.035 ? phase / 0.035 : exp(-(phase - 0.035) * (index < 2 ? 9 : 14))
            let strongBeat = Int(floor(beat)) % 2 == 0
            let accent = strongBeat ? 1.0 : 0.76
            let variation = index < 2
                ? accent * (0.90 + 0.10 * sin(beat * 0.31 + Double(index)))
                : 0.48 + 0.32 * (0.5 + 0.5 * sin(beat * 0.71 + Double(index) * 2.3 + offset * 6))
            let floorLevel = 0.17 + 0.04 * sin(beat * 0.43 + Double(index) * 1.9)
            return min(1, floorLevel + envelope * variation)
        }
    }
}

/// A 1024-sample Hann-windowed FFT. Raw samples never leave this processor.
nonisolated final class AudioBandAnalyzer {
    static let edges: [Double] = [40, 160, 400, 1000, 2500, 6000, 20000]
    private let setup = vDSP_create_fftsetup(10, FFTRadix(kFFTRadix2))!
    private var frame = [Float](repeating: 0, count: 1024)
    private var filled = 0
    private var window = [Float](repeating: 0, count: 1024)
    private var windowed = [Float](repeating: 0, count: 1024)
    private var real = [Float](repeating: 0, count: 512)
    private var imaginary = [Float](repeating: 0, count: 512)
    private var magnitudes = [Float](repeating: 0, count: 512)
    private var previousLog = [Float](repeating: 0, count: 512)
    private var smoothed = [Double](repeating: 0, count: 6)
    private var tracker = RealTimeTempoTracker()
    private var features = AudioFeatureSnapshot()
    private var shortPower = 0.0, longPower = 0.0, crest = 0.0, ratio = 0.0
    private var heldPeak = 0.0
    private var initialized = false
    init() { vDSP_hann_window(&window, 1024, Int32(vDSP_HANN_NORM)) }
    deinit { vDSP_destroy_fftsetup(setup) }
    func consume(_ samples: [Float], sampleRate: Double) -> [Double]? {
        consumeFeatures(samples, sampleRate: sampleRate)?.bands
    }
    func consumeFeatures(_ samples: [Float], sampleRate: Double) -> AudioFeatureSnapshot? {
        guard sampleRate.isFinite, sampleRate > 0 else { return nil }
        var produced = false
        for sample in samples {
            frame[filled] = sample.isFinite ? sample : 0; filled += 1
            if filled == 1024 {
                analyze(sampleRate: sampleRate); produced = true
                for i in 0..<512 { frame[i] = frame[i + 512] }
                filled = 512
            }
        }
        return produced ? features : nil
    }
    private func analyze(sampleRate: Double) {
        let dt = 512 / sampleRate
        var rms: Float = 0, peak: Float = 0
        vDSP_rmsqv(frame, 1, &rms, 1024); vDSP_maxmgv(frame, 1, &peak, 1024)
        vDSP_vmul(frame, 1, window, 1, &windowed, 1, 1024)
        real.withUnsafeMutableBufferPointer { r in
            imaginary.withUnsafeMutableBufferPointer { im in
                var split = DSPSplitComplex(realp: r.baseAddress!, imagp: im.baseAddress!)
                windowed.withUnsafeBufferPointer { input in
                    input.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: 512) {
                        vDSP_ctoz($0, 2, &split, 1, 512)
                    }
                }
                vDSP_fft_zrip(setup, &split, 1, 10, FFTDirection(FFT_FORWARD))
                // zrip packs Nyquist in imag[0]; exclude DC and Nyquist from features.
                split.realp[0] = 0; split.imagp[0] = 0
                vDSP_zvmags(&split, 1, &magnitudes, 1, 512)
            }
        }
        var count: Int32 = 512
        magnitudes.withUnsafeMutableBufferPointer { vvsqrtf($0.baseAddress!, $0.baseAddress!, &count) }
        var scale: Float = 0.5
        vDSP_vsmul(magnitudes, 1, &scale, &magnitudes, 1, 512)
        for i in 0..<6 {
            let lower = max(1, min(511, Int(ceil(Self.edges[i] * 1024 / sampleRate))))
            let upper = max(lower + 1, min(512, Int(ceil(Self.edges[i + 1] * 1024 / sampleRate))))
            let amplitude = min(1, Double(magnitudes[lower..<upper].max() ?? 0) / 256)
            smoothed[i] += (amplitude - smoothed[i]) * (amplitude > smoothed[i] ? 0.65 : 0.18)
        }
        let db = 20 * log10(max(Double(rms), 1e-6))
        let cf = max(0, 20 * log10(max(Double(peak), 1e-6) / max(Double(rms), 1e-6)))
        let power = Double(rms * rms)
        if !initialized { shortPower = power; longPower = power; initialized = true }
        func alpha(_ tau: Double) -> Double { 1 - exp(-dt / tau) }
        shortPower += (power - shortPower) * alpha(0.4)
        longPower += (power - longPower) * alpha(3)
        let delta = 10 * log10(max(shortPower, 1e-12) / max(longPower, 1e-12))
        heldPeak = max(Double(peak), heldPeak * exp(-dt / 0.4))
        let temporalCrest = 20 * log10(max(heldPeak, 1e-6) / max(sqrt(shortPower), 1e-6))
        crest += (min(1, max(0, (max(cf, temporalCrest) - 3) / 18)) - crest) * alpha(0.6)
        ratio += (min(1, abs(delta) / 12) - ratio) * alpha(0.8)
        features.surge += (min(0.5, max(-0.35, delta / 9)) - features.surge) * alpha(0.25)
        let loud = min(1, max(0, (db + 54) / 48))
        features.loudness += (loud - features.loudness) * alpha(loud > features.loudness ? 0.035 : 0.18)
        features.dynamicWidth = min(1, 0.55 * crest + 0.45 * ratio)
        features.rmsDBFS = db; features.crestFactorDB = max(cf, temporalCrest)
        var weighted = 0.0, sum = 0.0, flux: Float = 0
        let fluxFloor = (magnitudes.max() ?? 0) * 0.01
        for k in 1..<512 {
            let frequency = Double(k) * sampleRate / 1024
            let magnitude = Double(magnitudes[k])
            weighted += frequency * magnitude; sum += magnitude
            let logged = Float(log1p(20 * magnitude))
            if frequency >= 40 && frequency <= 8000 && magnitudes[k] >= fluxFloor {
                let weight: Float = frequency < 200 ? 1.4 : frequency < 2500 ? 1 : 0.8
                flux += max(0, logged - previousLog[k]) * weight
            }
            previousLog[k] = logged
        }
        let centroid = sum > 1e-4 ? weighted / sum : 1200
        features.spectralCentroidHz = centroid
        let brightness = min(1, max(0, log2(max(centroid, 250) / 250) / log2(5500 / 250)))
        features.brightness += (brightness - features.brightness) * alpha(0.45)
        let tempo = tracker.push(rawFlux: flux > 0.5 ? flux : 0, sampleRate: sampleRate, hopSize: 512)
        features.bpm = tempo.bpm; features.beatPhase = tempo.phase; features.beatConfidence = tempo.confidence
        features.low = smoothed[0]; features.lowMid = smoothed[1]; features.mid = smoothed[2]
        features.highMid = smoothed[3]; features.high = smoothed[4]; features.air = smoothed[5]; features.isLive = true
    }
}

nonisolated struct AudioSilenceFallback {
    private(set) var silentDuration: Double = 0
    mutating func update(bands: [Double], dt: Double) -> Bool {
        silentDuration = (bands.max() ?? 0) < 0.008 ? silentDuration + dt : 0
        return silentDuration >= 2
    }
}

nonisolated enum AudioProcessTarget {
    static func matches(_ bundle: String, source: String) -> Bool {
        guard !source.isEmpty else { return false }
        if bundle == source || bundle.hasPrefix(source + ".") { return true }
        if source == "com.apple.Safari" || source == "com.apple.SafariTechnologyPreview" {
            return bundle.hasPrefix("com.apple.WebKit.")
        }
        for browser in ["com.google.Chrome", "com.google.Chrome.canary", "com.microsoft.edgemac", "com.brave.Browser"] {
            if source.hasPrefix(browser + ".app.") && (bundle == browser || bundle.hasPrefix(browser + ".")) { return true }
        }
        if source == "org.mozilla.firefox" { return bundle == "org.mozilla.plugincontainer" }
        return false
    }
}
