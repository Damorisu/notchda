import Foundation
import Accelerate

nonisolated enum AudioVisualizationStyle: String, CaseIterable, Identifiable {
    case mirrorPeak, dotMatrix, jellyWave
    var id: String { rawValue }
    var title: String {
        switch self {
        case .mirrorPeak: "미러 피크"
        case .dotMatrix: "도트 매트릭스"
        case .jellyWave: "젤리 웨이브"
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
    private var pending: [Float] = []
    private var window = [Float](repeating: 0, count: 1024)
    private var smoothed = [Double](repeating: 0, count: 6)
    init() { vDSP_hann_window(&window, 1024, Int32(vDSP_HANN_NORM)) }
    deinit { vDSP_destroy_fftsetup(setup) }
    func consume(_ samples: [Float], sampleRate: Double) -> [Double]? {
        pending.append(contentsOf: samples)
        guard pending.count >= 1024 else { return nil }
        let frame = Array(pending.suffix(1024)); pending.removeAll(keepingCapacity: true)
        var real = [Float](repeating: 0, count: 1024)
        var imaginary = [Float](repeating: 0, count: 1024)
        vDSP_vmul(frame, 1, window, 1, &real, 1, 1024)
        var magnitudes = [Float](repeating: 0, count: 512)
        real.withUnsafeMutableBufferPointer { r in
            imaginary.withUnsafeMutableBufferPointer { im in
                var split = DSPSplitComplex(realp: r.baseAddress!, imagp: im.baseAddress!)
                vDSP_fft_zip(setup, &split, 1, 10, FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&split, 1, &magnitudes, 1, 512)
            }
        }
        for i in 0..<6 {
            let lower = max(1, min(511, Int(ceil(Self.edges[i] * 1024 / sampleRate))))
            let upper = max(lower + 1, min(512, Int(ceil(Self.edges[i + 1] * 1024 / sampleRate))))
            let power = magnitudes[lower..<upper].max() ?? 0
            let amplitude = min(1, Double(sqrt(power)) / 256)
            smoothed[i] += (amplitude - smoothed[i]) * (amplitude > smoothed[i] ? 0.65 : 0.18)
        }
        return smoothed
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
