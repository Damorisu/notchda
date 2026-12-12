import Foundation
import Accelerate

nonisolated private func unit(_ value: Double) -> Double { min(1, max(0, value)) }

/// Fixed-size features shared between the audio queue and the display clock.
nonisolated struct AudioFeatureSnapshot: Sendable, Equatable {
    var low = 0.0, lowMid = 0.0, mid = 0.0, highMid = 0.0, high = 0.0, air = 0.0
    var loudness = 0.0, rmsDBFS = -120.0, crestFactorDB = 0.0
    var dynamicWidth = 0.0, surge = 0.0, spectralCentroidHz = 1200.0, brightness = 0.5
    var bpm = 116.0, beatPhase = 0.0, beatConfidence = 0.0, isLive = false
    var bands: [Double] { [low, lowMid, mid, highMid, high, air] }
    var energy: Double { unit(0.65 * loudness + 0.35 * dynamicWidth) }
    var normalizedTempo: Double { unit((bpm - 60) / 120) }
    var arousal: Double { unit(0.55 * energy + 0.30 * normalizedTempo + 0.15 * brightness) }
    var flowSpeed: Double { 2 * .pi * bpm / 60 * (0.45 + 0.35 * energy) }
    var beatPulse: Double {
        beatConfidence * (beatPhase < 0.08 ? beatPhase / 0.08 : exp(-(beatPhase - 0.08) * 5.5))
    }
    var amplitude: Double { unit(0.14 + 0.62 * pow(loudness, 0.75) + 0.24 * dynamicWidth * sqrt(loudness) + 0.16 * surge) }
    func mixed(with live: Self, amount: Double) -> Self {
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * amount }
        var r = self
        r.low = mix(low, live.low); r.lowMid = mix(lowMid, live.lowMid)
        r.mid = mix(mid, live.mid); r.highMid = mix(highMid, live.highMid)
        r.high = mix(high, live.high); r.air = mix(air, live.air)
        r.loudness = mix(loudness, live.loudness); r.dynamicWidth = mix(dynamicWidth, live.dynamicWidth)
        r.brightness = mix(brightness, live.brightness); r.bpm = mix(bpm, live.bpm)
        r.surge = mix(surge, live.surge); r.beatConfidence = mix(beatConfidence, live.beatConfidence)
        let error = live.beatPhase - beatPhase
        r.beatPhase = (beatPhase + (error - error.rounded()) * amount + 1).truncatingRemainder(dividingBy: 1)
        return r
    }
}

/// Causal spectral-onset autocorrelation; storage is allocated once.
nonisolated struct RealTimeTempoTracker {
    private var ring = [Float](repeating: 0, count: 600)
    private var linear = [Float](repeating: 0, count: 600)
    private var correlation = [Float](repeating: 0, count: 301)
    private var means = [Float](repeating: 0, count: 16)
    private var median = [Double](repeating: 116, count: 5)
    private var medianScratch = [Double](repeating: 116, count: 5)
    private var head = 0, count = 0, total = 0, meanHead = 0, medianHead = 0, medianCount = 0
    private var sum: Float = 0
    private var onsetPower: Double = 0
    private var unlockCandidateCount = 0
    private(set) var estimatedBPM = 116.0
    private(set) var beatPhase = 0.0
    private(set) var beatConfidence = 0.0
    mutating func reset(initialBPM: Double = 116) {
        for i in ring.indices { ring[i] = 0 }
        for i in means.indices { means[i] = 0 }
        head = 0; count = 0; total = 0; meanHead = 0; medianHead = 0; medianCount = 0; sum = 0
        estimatedBPM = initialBPM; beatPhase = 0; beatConfidence = 0; unlockCandidateCount = 0; onsetPower = 0
    }
    mutating func push(rawFlux: Float, sampleRate: Double, hopSize: Int) -> (bpm: Double, phase: Double, confidence: Double) {
        let rate = sampleRate / Double(hopSize)
        guard rate.isFinite, rate > 0 else { return (estimatedBPM, beatPhase, beatConfidence) }
        let capacity = min(600, max(1, Int((6 * rate).rounded())))
        sum += rawFlux - means[meanHead]; means[meanHead] = rawFlux; meanHead = (meanHead + 1) % 16
        let onset = max(0, rawFlux - sum / 16)
        onsetPower = max(0, onsetPower + Double(onset * onset - ring[head] * ring[head]))
        ring[head] = onset; head = (head + 1) % capacity; count = min(capacity, count + 1); total += 1
        beatPhase = (beatPhase + estimatedBPM / (60 * rate)).truncatingRemainder(dividingBy: 1)
        let phaseError = -beatPhase - (-beatPhase).rounded()
        if Double(onset) > 2.2 * sqrt(onsetPower / Double(max(1, count))), abs(phaseError) < 0.15 {
            beatPhase = (beatPhase + 0.06 * beatConfidence * phaseError + 1).truncatingRemainder(dividingBy: 1)
        }
        guard count >= Int(2 * rate), total % max(1, Int((0.25 * rate).rounded())) == 0 else {
            return (estimatedBPM, beatPhase, beatConfidence)
        }
        for i in 0..<count { linear[i] = ring[(head - count + i + capacity) % capacity] * Float(0.4 + 0.6 * Double(i) / Double(count)) }
        let lo = max(8, Int(floor(rate / 3))), hi = min(150, Int(ceil(rate)))
        let limit = min(300, count - 2, hi * 3)
        guard lo + 1 < hi, hi < limit else { return (estimatedBPM, beatPhase, beatConfidence) }
        linear.withUnsafeBufferPointer { input in
            for lag in 0...limit {
                var dot: Float = 0
                vDSP_dotpr(input.baseAddress!, 1, input.baseAddress! + lag, 1, &dot, vDSP_Length(count - lag))
                correlation[lag] = dot / Float(count - lag)
            }
        }
        func peakArea(_ lag: Int) -> Double {
            Double(correlation[lag]) + 0.5 * Double(correlation[max(0, lag - 1)] + correlation[min(limit, lag + 1)])
        }
        func score(_ lag: Int, continuity: Bool) -> Double {
            var value = peakArea(lag), weight = 1.0
            if lag * 2 <= limit { value += 0.5 * peakArea(lag * 2); weight += 0.5 }
            if lag * 3 <= limit { value += 0.25 * peakArea(lag * 3); weight += 0.25 }
            let bpm = 60 * rate / Double(lag)
            value = value / weight * exp(-0.5 * pow(log2(bpm / 120) / 0.85, 2))
            if continuity && beatConfidence >= 0.35 { value *= 0.70 + 0.30 * exp(-pow(bpm - estimatedBPM, 2) / 288) }
            return value
        }
        var best = lo, free = lo
        for lag in (lo + 1)...hi {
            if score(lag, continuity: true) > score(best, continuity: true) { best = lag }
            if score(lag, continuity: false) > score(free, continuity: false) { free = lag }
        }
        if score(free, continuity: false) > 1.45 * score(best, continuity: false) { unlockCandidateCount += 1 } else { unlockCandidateCount = 0 }
        if unlockCandidateCount >= 3 { best = free; beatConfidence = 0; medianCount = 0 }
        let half = Int((Double(best) / 2).rounded())
        if 60 * rate / Double(best) <= 90, half >= lo, peakArea(half) >= 0.82 * peakArea(best) { best = half }
        if 60 * rate / Double(best) >= 120, best * 2 <= hi, peakArea(best) < 0.72 * peakArea(best * 2) { best *= 2 }
        let left = Double(correlation[best - 1]), center = Double(correlation[best]), right = Double(correlation[best + 1])
        let denominator = 2 * (left - 2 * center + right)
        let delta = abs(denominator) > 1e-12 ? min(0.5, max(-0.5, (left - right) / denominator)) : 0
        let raw = min(180, max(60, 60 * rate / (Double(best) + delta)))
        let average = (lo...hi).reduce(0.0) { $0 + Double(correlation[$1]) } / Double(hi - lo + 1)
        beatConfidence = unit((center / max(average, 1e-6) - 1.35) / 2.2)
        if beatConfidence >= 0.25 {
            median[medianHead] = raw; medianHead = (medianHead + 1) % 5; medianCount = min(5, medianCount + 1)
            for i in 0..<medianCount { medianScratch[i] = median[i] }
            // Insertion sort avoids a per-update array allocation.
            for i in 1..<medianCount {
                var j = i
                while j > 0 && medianScratch[j] < medianScratch[j - 1] { medianScratch.swapAt(j, j - 1); j -= 1 }
            }
            estimatedBPM += (medianScratch[medianCount / 2] - estimatedBPM) * (Double(total) / rate < 4.5 ? 0.45 : 0.18)
            var offset = 0, maximum: Float = 0
            for p in 0..<best {
                var value: Float = 0
                for k in 0..<3 {
                    let i = count - 1 - p - Int((Double(k) * (Double(best) + delta)).rounded())
                    if i >= 0 { value += linear[i] }
                }
                if value > maximum { maximum = value; offset = p }
            }
            let error = Double(offset) / (Double(best) + delta) - beatPhase
            beatPhase = (beatPhase + 0.12 * beatConfidence * (error - error.rounded()) + 1).truncatingRemainder(dividingBy: 1)
        }
        return (estimatedBPM, beatPhase, beatConfidence)
    }
}

nonisolated struct PlaybackPresenceEnvelope {
    private(set) var value = 0.0
    private var velocity = 0.0
    mutating func snap(playing: Bool) { value = playing ? 1 : 0; velocity = 0 }
    @discardableResult mutating func advance(playing: Bool, dt: Double) -> Bool {
        if playing {
            let displacement = value - 1
            let c = velocity + 8.5 * displacement
            let decay = exp(-8.5 * dt)
            value = unit(1 + (displacement + c * dt) * decay)
            velocity = (velocity - 8.5 * c * dt) * decay
        } else {
            velocity = 0; value *= exp(-dt / 0.14)
            if value <= 0.004 { value = 0 }
        }
        return playing || value > 0
    }
}

nonisolated struct TrackMoodHint: Equatable, Sendable {
    var title = "", artist = "", bundleID = ""
    var contentKind: MediaContentKind = .music
    var duration = 0.0, playbackRate = 1.0, paletteChroma = 0.12, paletteLuminance = 0.6
    init(title: String = "", artist: String = "", bundleID: String = "", contentKind: MediaContentKind = .music,
         duration: Double = 0, playbackRate: Double = 1, paletteChroma: Double = 0.12, paletteLuminance: Double = 0.6) {
        self.title = title; self.artist = artist; self.bundleID = bundleID; self.contentKind = contentKind
        self.duration = duration; self.playbackRate = playbackRate; self.paletteChroma = paletteChroma; self.paletteLuminance = paletteLuminance
    }
    init(track: NowPlayingTrack, palette: NotchOklabPalette? = nil) {
        self.init(title: track.title, artist: track.artist, bundleID: track.bundleIdentifier,
                  contentKind: track.contentKind, duration: track.duration, playbackRate: max(0.5, track.playbackRate),
                  paletteChroma: palette?.primary.chroma ?? 0.12, paletteLuminance: palette?.primary.L ?? 0.6)
    }
}

nonisolated struct SyntheticMoodProfile: Equatable, Sendable {
    var bpm: Double, loudness: Double, brightness: Double, dynamicWidth: Double, confidence: Double
    var seed: UInt64
    var spoken = false
    static func derive(seed: UInt64, hint: TrackMoodHint?) -> Self {
        let hint = hint ?? TrackMoodHint()
        var state = seed
        func random() -> Double {
            state &+= 0x9e3779b97f4a7c15
            var z = state; z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9; z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
            return Double((z ^ (z >> 31)) >> 11) / 9007199254740992
        }
        let u = [random(), random(), random(), random()]
        var tempo = (96.0, 132.0), energy = (0.48, 0.70), bright = (0.42, 0.66), dynamic = (0.42, 0.64), confidence = 0.78
        let spoken = hint.contentKind == .spokenAudio || hint.bundleID == "com.apple.podcasts"
        if spoken { tempo = (68, 84); energy = (0.30, 0.42); bright = (0.32, 0.44); dynamic = (0.62, 0.78); confidence = 0.25 }
        else if hint.contentKind == .video { tempo = (90, 112); energy = (0.40, 0.54); bright = (0.46, 0.46); dynamic = (0.5, 0.5); confidence = 0.45 }
        else if hint.contentKind == .music {
            let text = (hint.title + " " + hint.artist).lowercased()
            if ["ballad", "발라드", "acoustic", "어쿠스틱", "piano", "피아노", "lofi", "lo-fi", "ambient", "sleep", "rain", "lullaby", "nocturne", "adagio", "slowed", "ost", "jazz", "재즈"].contains(where: text.contains) {
                tempo = (68, 92); energy = (0.26, 0.44); bright = (0.24, 0.42); dynamic = (0.52, 0.74)
            } else if ["remix", "리믹스", "club", "edm", "house", "techno", "dnb", "drum & bass", "rock", "metal", "punk", "hyperpop", "phonk", "dance", "party", "nightcore", "sped up", "workout", "trap"].contains(where: text.contains) {
                tempo = (124, 164); energy = (0.72, 0.92); bright = (0.62, 0.88); dynamic = (0.32, 0.54)
            } else if ["pop", "funk", "disco", "city pop", "summer", "groove"].contains(where: text.contains) {
                tempo = (104, 128); energy = (0.56, 0.76); bright = (0.58, 0.80); dynamic = (0.46, 0.68)
            }
        }
        func pick(_ range: (Double, Double), _ n: Int) -> Double { range.0 + (range.1 - range.0) * u[n] }
        let paletteShift = min(0.08, max(-0.08, (hint.paletteLuminance - 0.6) * 0.1 + (hint.paletteChroma - 0.12) * 0.3))
        var bpm = pick(tempo, 0), width = pick(dynamic, 3)
        if hint.duration > 420 { bpm -= 8; width += 0.10 }
        if (120...220).contains(hint.duration) { confidence += 0.08 }
        return Self(bpm: min(180, max(60, bpm * max(0.5, hint.playbackRate))), loudness: unit(pick(energy, 1) + paletteShift),
                    brightness: unit(pick(bright, 2) + paletteShift), dynamicWidth: unit(width), confidence: unit(confidence), seed: seed, spoken: spoken)
    }
    func snapshot(at time: Double) -> AudioFeatureSnapshot {
        let beat = time * bpm / 60, phase = beat - floor(beat)
        let offset = Double(seed % 997) / 997 * 6
        let phrase = 0.5 + 0.5 * sin(time * 0.19 + offset) * cos(time * 0.073 + offset * 0.7)
        let accent = [1.0, 0.56, 0.80, 0.52][Int(floor(max(0, beat))) % 4]
        let breath = spoken ? 0.45 + 0.55 * max(0, sin(time * 1.45) + 0.35 * sin(time * 2.9)) : 1
        let pulse = exp(-phase * 7) * accent
        var r = AudioFeatureSnapshot()
        r.loudness = unit((loudness + (phrase - 0.5) * 0.32 + (pulse - 0.4) * 0.20) * breath)
        r.dynamicWidth = dynamicWidth; r.brightness = unit(brightness + (phrase - 0.5) * 0.20)
        r.bpm = bpm; r.beatPhase = phase; r.beatConfidence = confidence
        r.low = unit(0.2 + pulse * loudness); r.lowMid = r.loudness; r.mid = unit(r.loudness * 0.9)
        r.highMid = r.brightness * r.loudness; r.high = r.highMid * 0.8; r.air = r.high * 0.7
        return r
    }
}
