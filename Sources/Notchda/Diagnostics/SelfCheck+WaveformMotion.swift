
extension SelfCheck {
    static func checkWaveformMotion(failures: inout [String]) {
        expect(WaveformMotion.shouldAnimate(playing: true, visible: true, attached: true, reduceMotion: false, sleeping: false, lowPower: false), "visible playing waveform animates", failures: &failures)
        expect(!WaveformMotion.shouldAnimate(playing: false, visible: true, attached: true, reduceMotion: false, sleeping: false, lowPower: false), "paused waveform stops", failures: &failures)
        expect(!WaveformMotion.shouldAnimate(playing: true, visible: false, attached: true, reduceMotion: false, sleeping: false, lowPower: false), "hidden waveform stops", failures: &failures)
        expect(!WaveformMotion.shouldAnimate(playing: true, visible: true, attached: false, reduceMotion: false, sleeping: false, lowPower: false), "detached waveform stops", failures: &failures)
        expect(!WaveformMotion.shouldAnimate(playing: true, visible: true, attached: true, reduceMotion: true, sleeping: false, lowPower: false), "waveform honors reduced motion", failures: &failures)
        expect(!WaveformMotion.shouldAnimate(playing: true, visible: true, attached: true, reduceMotion: false, sleeping: true, lowPower: false), "waveform stops during screen sleep", failures: &failures)
        expect(!WaveformMotion.shouldAnimate(playing: true, visible: true, attached: true, reduceMotion: false, sleeping: false, lowPower: true), "waveform stops in low power mode", failures: &failures)
        let seed = SyntheticBands.seed("self-check-track")
        let samples = (0..<90).map { SyntheticBands.values(time: Double($0) / 30, seed: seed) }
        expect(samples.flatMap { $0 }.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 1 }, "synthetic bands stay bounded", failures: &failures)
        expect(seed != SyntheticBands.seed("another-track"), "tracks receive different rhythm seeds", failures: &failures)
        var dynamics = VisualizationDynamics()
        dynamics.advance([1])
        let peak = dynamics.peaks[0]
        dynamics.advance([0])
        expect(dynamics.peaks[0] == peak, "peak cap holds after an attack", failures: &failures)
        for _ in 0..<120 { dynamics.advance([0]) }
        expect(dynamics.peaks[0] < 0.001, "peak cap falls to silence", failures: &failures)
        var fallback = AudioSilenceFallback()
        for _ in 0..<61 { _ = fallback.update(bands: [0], dt: 1 / 30) }
        expect(fallback.silentDuration >= 2, "silent capture falls back to synthesis", failures: &failures)
        expect(AudioVisualizationStyle.mirrorPeak.next.next.next.next == .mirrorPeak, "visualization styles cycle", failures: &failures)
    }
}
