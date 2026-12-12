import AppKit
import Testing
@testable import Notchda

@Suite struct AudioMoodTests {
    nonisolated static func analyze(seconds: Double, sampleRate: Double = 48000, signal: (Double) -> Float) -> [(Double, AudioFeatureSnapshot)] {
        let analyzer = AudioBandAnalyzer()
        var results: [(Double, AudioFeatureSnapshot)] = []
        let total = Int(seconds * sampleRate)
        for start in stride(from: 0, to: total, by: 512) {
            let samples = (start..<min(total, start + 512)).map { signal(Double($0) / sampleRate) }
            if let f = analyzer.consumeFeatures(samples, sampleRate: sampleRate) { results.append((Double(start + samples.count) / sampleRate, f)) }
        }
        return results
    }
    @Test(arguments: [75.0, 120.0, 150.0]) func syntheticClicksConverge(bpm: Double) throws {
        let output = Self.analyze(seconds: 6) { time in
            let age = time.truncatingRemainder(dividingBy: 60 / bpm)
            guard age < 0.06 else { return 0 }
            let noise = sin(time * 23791) * sin(time * 59317)
            return Float(0.65 * exp(-age / 0.005) * noise + 0.35 * exp(-age / 0.025) * sin(2 * .pi * 100 * age))
        }
        let final = try #require(output.last?.1)
        print("tempo input=\(bpm), final=\(final.bpm), confidence=\(final.beatConfidence)")
        #expect(abs(final.bpm - bpm) <= (bpm == 120 ? 2 : 3))
        #expect(final.beatConfidence >= 0.55)
        if bpm == 120 {
            let atFour = try #require(output.first { $0.0 >= 4 }?.1)
            #expect(abs(atFour.bpm - bpm) <= 3)
        }
    }
    @Test func silenceAndSteadyToneHaveNoBeat() throws {
        for amplitude in [0.0, 0.5] {
            let output = Self.analyze(seconds: 6) { Float(amplitude * sin(2 * .pi * 440 * $0)) }
            let f = try #require(output.last?.1)
            #expect(f.beatConfidence < 0.25)
            #expect(f.beatPulse < 0.25)
        }
    }
    @Test func rmsCrestAndCentroidAreCalibrated() throws {
        var previousBrightness = -1.0
        for frequency in [250.0, 1200.0, 4000.0] {
            let f = try #require(Self.analyze(seconds: 3) { Float(0.5 * sin(2 * .pi * frequency * $0)) }.last?.1)
            #expect(abs(f.rmsDBFS + 9.03) < 0.5)
            #expect(abs(f.crestFactorDB - 3.01) < 0.4)
            #expect(abs(f.spectralCentroidHz - frequency) < 150)
            #expect(f.brightness > previousBrightness)
            previousBrightness = f.brightness
        }
    }
    @Test func transientsAndDropsIncreaseDynamics() throws {
        let steady = try #require(Self.analyze(seconds: 6) { Float(0.5 * sin(2 * .pi * 440 * $0)) }.last?.1)
        let pulses = Self.analyze(seconds: 6) { time in
            time.truncatingRemainder(dividingBy: 0.16) < 0.01 ? Float(0.8 * sin(2 * .pi * 440 * time)) : 0
        }
        #expect(pulses.map { $0.1.crestFactorDB }.max()! > 11)
        #expect(pulses.map { $0.1.dynamicWidth }.max()! > steady.dynamicWidth + 0.3)
        let drop = Self.analyze(seconds: 3.5) { time in
            Float((time < 3 ? 0.03162 : 0.3162) * sin(2 * .pi * 440 * time))
        }
        #expect(drop.filter { $0.0 > 3 }.map { $0.1.surge }.max()! > 0.35)
        #expect(drop.last!.1.dynamicWidth > drop.first { $0.0 >= 2.9 }!.1.dynamicWidth)
    }
    @Test func metadataIsDeterministicAndMoodChangesGeometry() {
        let calm = SyntheticMoodProfile.derive(seed: 17, hint: TrackMoodHint(title: "Nocturne Piano Ballad"))
        let fast = SyntheticMoodProfile.derive(seed: 17, hint: TrackMoodHint(title: "Club EDM Remix"))
        #expect(calm.bpm < 95 && calm.loudness < 0.50)
        #expect(fast.bpm > 120 && fast.loudness > 0.70)
        #expect(calm == SyntheticMoodProfile.derive(seed: 17, hint: TrackMoodHint(title: "Nocturne Piano Ballad")))
        let faster = SyntheticMoodProfile.derive(seed: 17, hint: TrackMoodHint(title: "Club EDM Remix", playbackRate: 1.5))
        #expect(faster.bpm > fast.bpm)
        let low = calm.snapshot(at: 0), high = fast.snapshot(at: 0)
        #expect(low.amplitude < high.amplitude && low.flowSpeed < high.flowSpeed && low.brightness < high.brightness)
        let specs = WaveLineGeometry.strandSpecs(forHeight: 40)
        #expect(specs[2].opacity(low) < specs[2].opacity(high))
        #expect(specs[3].opacity(low) < specs[3].opacity(high))
    }
    @Test func playbackEnvelopeSettlesAndStops() {
        var envelope = PlaybackPresenceEnvelope()
        envelope.snap(playing: false)
        for _ in 0..<15 { envelope.advance(playing: true, dt: 1 / 30) }
        #expect(envelope.value >= 0.92 && envelope.value <= 1)
        for _ in 0..<5 { envelope.advance(playing: true, dt: 1 / 30) }
        for _ in 0..<25 { envelope.advance(playing: false, dt: 1 / 30) }
        #expect(envelope.value == 0)
        let running = envelope.advance(playing: false, dt: 1 / 30)
        #expect(!running)
    }
    @Test func smoothPathsStayInsideAllSurfaces() {
        for size in [CGSize(width: 26, height: 16), CGSize(width: 30, height: 17), CGSize(width: 160, height: 40)] {
            let mood = SyntheticMoodProfile.derive(seed: 17, hint: nil).snapshot(at: 0.02)
            let specs = WaveLineGeometry.strandSpecs(forHeight: size.height)
            #expect(specs.count == (size.height < 18 ? 2 : 4))
            for spec in specs {
                #expect(WaveLineGeometry.attenuation(-1, domainScale: spec.domainScale) == 0)
                #expect(WaveLineGeometry.attenuation(1, domainScale: spec.domainScale) == 0)
                for phase in stride(from: 0.0, to: 7, by: 0.3) {
                    let path = WaveLineGeometry.path(size: size, strand: spec, mood: mood, phase: phase, presence: 1)
                    #expect(CGRect(origin: .zero, size: size).contains(path.boundingBoxOfPath))
                }
            }
            let view = WaveformLayerView(frame: CGRect(origin: .zero, size: size))
            view.configure(playing: true, visible: true, count: 14, color: .cyan, glow: 2, reduceMotion: true, style: .waveLine, seed: 17)
            #expect(!view.renderedBounds.isEmpty && view.bounds.contains(view.renderedBounds))
            #expect(view.animatedBarCount == 0 && view.renderedFrameCount == 0)
            view.stop()
        }
    }
    @Test func capturedFeaturesArePublishedTogether() {
        let capture = CapturedAudioBands()
        #expect(capture.featureSnapshot() == nil)
        var features = AudioFeatureSnapshot(); features.low = 0.7; features.bpm = 150; features.isLive = true
        capture.publish(features)
        #expect(capture.featureSnapshot() == features)
        #expect(capture.snapshot()[0] == 0.7)
    }
}
