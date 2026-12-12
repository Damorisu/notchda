import Foundation
import Testing
@testable import Notchda

@Suite struct AudioVisualizationTests {
    @Test func sineFallsInItsLogarithmicBand() throws {
        for (frequency, expected) in [(80.0, 0), (150, 0), (190, 1), (250, 1), (700, 2), (980, 2), (1800, 3), (4000, 4), (9000, 5)] {
            let analyzer = AudioBandAnalyzer()
            let samples = (0..<1024).map { Float(sin(2 * .pi * frequency * Double($0) / 48000)) }
            let bands = try #require(analyzer.consume(samples, sampleRate: 48000))
            #expect(bands.indices.max(by: { bands[$0] < bands[$1] }) == expected)
            #expect(bands[expected] > 0.2)
        }
    }
    @Test func fftAccumulatesShortBuffersAndSilenceDecays() throws {
        let analyzer = AudioBandAnalyzer()
        let samples = (0..<1024).map { Float(sin(2 * .pi * 250 * Double($0) / 48000)) }
        #expect(analyzer.consume(Array(samples.prefix(512)), sampleRate: 48000) == nil)
        let sound = try #require(analyzer.consume(Array(samples.suffix(512)), sampleRate: 48000))
        #expect(sound[1] > 0.2)
        let silence = [Float](repeating: 0, count: 1024)
        var previous = sound[1]
        for _ in 0..<30 {
            let bands = try #require(analyzer.consume(silence, sampleRate: 48000))
            #expect(bands[1] > 0 && bands[1] < previous)
            previous = bands[1]
        }
        #expect(previous < 0.01)
    }
    @Test func peakHoldsThenFallsUnderGravity() {
        var dynamics = VisualizationDynamics()
        dynamics.advance([1])
        let peak = dynamics.peaks[0]
        #expect(peak > 0.7)
        for _ in 0..<4 { dynamics.advance([0]) }
        #expect(dynamics.peaks[0] == peak)
        for _ in 0..<8 { dynamics.advance([0]) }
        #expect(dynamics.peaks[0] < peak)
        #expect(dynamics.peaks[0] >= dynamics.levels[0])
        for _ in 0..<120 { dynamics.advance([0]) }
        #expect(dynamics.peaks[0] < 0.001)
    }
    @Test func perceptualLevelsKeepRestLowAndKicksFull() {
        #expect(VisualizationLevel.mapped(0.17) == 0.2)
        #expect(VisualizationLevel.mapped(1) == 1)
        #expect(VisualizationLevel.mapped(0.9) > 0.93)
        #expect(VisualizationLevel.mapped(0.5) > 0.6)
        var dynamics = VisualizationDynamics()
        let seed = SyntheticBands.seed("test track")
        var litRows = 0.0
        for frame in 0..<300 {
            dynamics.advance(SyntheticBands.values(time: Double(frame) / 30, seed: seed))
            litRows += dynamics.levels.map { ceil(VisualizationLevel.mapped($0) * 8) }.reduce(0, +) / 6
        }
        #expect(litRows / 300 >= 3 && litRows / 300 <= 6)
    }
    @Test func stylesCycleAndPersistWithoutUserPreferences() {
        let defaults = ReadmeDemoDefaults()
        let settings = AppSettings(defaults: defaults)
        #expect(settings.visualizationStyle == .mirrorPeak)
        #expect(!settings.reactsToAudio)
        settings.visualizationStyle = settings.visualizationStyle.next
        #expect(settings.visualizationStyle == .dotMatrix)
        #expect(AppSettings(defaults: defaults).visualizationStyle == .dotMatrix)
        settings.visualizationStyle = settings.visualizationStyle.next
        #expect(settings.visualizationStyle == .jellyWave)
        #expect(settings.visualizationStyle.next == .waveLine)
        #expect(settings.visualizationStyle.next.next == .mirrorPeak)
    }
    @Test func silenceFallsBackAndSoundResetsTheDeadline() {
        var fallback = AudioSilenceFallback()
        for _ in 0..<59 { let fallsBack = fallback.update(bands: [0], dt: 1 / 30); #expect(!fallsBack) }
        let afterSound = fallback.update(bands: [0.3], dt: 1 / 30)
        #expect(!afterSound)
        for _ in 0..<59 { let fallsBack = fallback.update(bands: [0], dt: 1 / 30); #expect(!fallsBack) }
        for _ in 0..<2 { _ = fallback.update(bands: [0], dt: 1 / 30) }
        #expect(fallback.silentDuration >= 2)
        let afterSilence = fallback.update(bands: [0], dt: 1 / 30)
        #expect(afterSilence)
    }
    @Test func motionPolicyRequiresEveryPermissionToAnimate() {
        for disabled in 0..<7 {
            #expect(!WaveformMotion.shouldAnimate(playing: disabled != 0, visible: disabled != 1,
                attached: disabled != 2, reduceMotion: disabled == 3, sleeping: disabled == 4,
                lowPower: disabled == 5 || disabled == 6))
        }
        let view = WaveformLayerView(frame: .zero)
        view.configure(playing: true, visible: true, count: 6, color: .white, glow: 0, reduceMotion: false)
        #expect(view.animatedBarCount == 0) // Detached views never start their display link.
        view.stop()
        #expect(view.animatedBarCount == 0)
    }
    @Test func synthesisIsSeededBoundedAndRhythmic() {
        let seed = SyntheticBands.seed("test track")
        #expect(seed == SyntheticBands.seed("test track"))
        #expect(seed != SyntheticBands.seed("another track"))
        let frames = (0..<90).map { SyntheticBands.values(time: Double($0) / 30, seed: seed) }
        #expect(frames.flatMap { $0 }.allSatisfy { $0 >= 0 && $0 <= 1 })
        #expect((frames.map { $0[0] }.max()! - frames.map { $0[0] }.min()!) > 0.5)
    }
    @Test func synthesisHasRhythmicPeaksAndIndependentBands() {
        for seed: UInt64 in [0, 17, 997, SyntheticBands.seed("test track")] {
            let frames = (0..<1200).map { SyntheticBands.values(time: Double($0) / 120, seed: seed) }
            let bass = frames.map { $0[0] }
            #expect(bass.max()! >= 0.85 && bass.max()! <= 1)
            #expect(bass.min()! >= 0.1 && bass.min()! <= 0.25)
            let peaks = (1..<(bass.count - 1)).filter {
                bass[$0] > bass[$0 - 1] && bass[$0] > bass[$0 + 1] && bass[$0] > 0.6
            }
            #expect(peaks.count >= 12 && peaks.count <= 24)
            #expect(peaks.map { bass[$0] }.max()! - peaks.map { bass[$0] }.min()! > 0.1)
            #expect(frames.filter { $0.max()! - $0.min()! > 0.4 }.count > 60)
        }
    }
    @Test func peakHoldsForAQuarterSecondBeforeAccelerating() {
        var dynamics = VisualizationDynamics()
        dynamics.advance([1], dt: 0.01)
        let peak = dynamics.peaks[0]
        for _ in 0..<25 { dynamics.advance([0], dt: 0.01) }
        #expect(dynamics.peaks[0] == peak)
        dynamics.advance([0], dt: 0.01)
        let firstDrop = peak - dynamics.peaks[0]
        dynamics.advance([0], dt: 0.01)
        #expect(firstDrop > 0)
        #expect(dynamics.peaks[0] < peak - 2 * firstDrop)
    }
    @Test func everyStyleRendersInsideItsTinySurface() {
        for style in AudioVisualizationStyle.allCases {
            let view = WaveformLayerView(frame: CGRect(x: 0, y: 0, width: 26, height: 16))
            view.configure(playing: true, visible: true, count: 6, color: .cyan, glow: 0,
                           reduceMotion: true, style: style, seed: 17)
            view.layoutSubtreeIfNeeded()
            #expect(!view.renderedBounds.isEmpty)
            #expect(view.bounds.contains(view.renderedBounds))
            #expect(view.animatedBarCount == 0)
            view.stop()
        }
    }
    @Test func expandedGraphsFitAndStayStoppedUnderReduceMotion() {
        for style in AudioVisualizationStyle.allCases {
            let view = WaveformLayerView(frame: CGRect(x: 0, y: 0, width: 160, height: 40))
            view.configure(playing: true, visible: true, count: 14, color: .cyan, glow: 2,
                           reduceMotion: true, style: style, seed: 17)
            view.layoutSubtreeIfNeeded()
            #expect(!view.renderedBounds.isEmpty)
            #expect(view.bounds.contains(view.renderedBounds))
            #expect(view.animatedBarCount == 0)
            #expect(view.renderedFrameCount == 0)
            view.stop()
        }
    }
    @Test func graphNeverCrossesTheNotchDuringReveal() {
        for notchWidth in [185.0, 192.0] {
            let geometry = NotchGeometry(screenFrame: .zero, hasPhysicalNotch: true,
                                         physicalNotchWidth: notchWidth, physicalNotchHeight: 32)
            for wingWidth in [35.0, 42.0, 44.0] {
                for reveal in [0.0, 0.25, 0.5, 1.0] {
                    let frame = geometry.compactGraphFrame(panelWidth: 480, wingWidth: wingWidth, revealProgress: reveal)
                    let edge = 240 + notchWidth / 2
                    #expect(frame.minX > edge)
                    #expect(frame.maxX < edge + wingWidth)
                    #expect(frame.width == 26 && frame.height == 16)
                }
            }
        }
    }
    @Test func helpersMatchTheirBrowserFamily() {
        #expect(AudioProcessTarget.matches("com.google.Chrome.helper", source: "com.google.Chrome"))
        #expect(AudioProcessTarget.matches("com.google.Chrome.helper", source: "com.google.Chrome.app.music"))
        #expect(AudioProcessTarget.matches("com.apple.WebKit.WebContent", source: "com.apple.Safari"))
        #expect(AudioProcessTarget.matches("org.mozilla.plugincontainer", source: "org.mozilla.firefox"))
        #expect(!AudioProcessTarget.matches("com.google.ChromeOther", source: "com.google.Chrome"))
        #expect(!AudioProcessTarget.matches("com.apple.Music", source: ""))
    }
    @Test func diagnosticsCannotCreateTapsOrReadKeychain() async throws {
        try #require(DiagnosticIsolation.isActive)
        #expect(throws: (any Error).self) { try ClipboardEncryptedStore.defaultKeychainSymmetricKey() }
        if #available(macOS 14.2, *) {
            let tap = ProcessAudioCapture()
            let started = await withCheckedContinuation { continuation in
                tap.startAsync(bundleID: "com.apple.Music") { continuation.resume(returning: $0) }
            }
            #expect(!started)
            tap.stopAsync()
        }
    }
    @Test func demoCyclesEachStyleOnBothSurfacesUsingMocks() {
        let model = ReadmeDemo.makeModel(scene: .viz)
        let events = ReadmeDemo.timeline(scene: .viz)
        for (index, event) in events.dropFirst().enumerated() {
            event.apply(model)
            #expect(model.settings.visualizationStyle == AudioVisualizationStyle.allCases[index / 2])
            #expect(!model.settings.reactsToAudio)
            #expect(model.presentation.usesExpandedLayout == (index % 2 == 1))
        }
        for (index, event) in events.dropFirst().enumerated() where index % 2 == 1 {
            let next = index + 2 < events.count ? events[index + 2].time : ReadmeDemoScene.viz.duration
            #expect(next - event.time >= 3)
        }
        #expect(ReadmeDemo.validArguments(["Notchda", "--readme-demo", "viz", "--no-backdrop"]))
    }
}
