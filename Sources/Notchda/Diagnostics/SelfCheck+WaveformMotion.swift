import AppKit
import CryptoKit
import Foundation
import Observation
import os

extension SelfCheck {
    static func checkWaveformMotion(failures: inout [String]) {
        expect(WaveformMotion.shouldAnimate(playing: true, visible: true, attached: true, reduceMotion: false, sleeping: false, lowPower: false), "visible playing waveform animates", failures: &failures)
        expect(!WaveformMotion.shouldAnimate(playing: false, visible: true, attached: true, reduceMotion: false, sleeping: false, lowPower: false), "paused waveform stops", failures: &failures)
        expect(!WaveformMotion.shouldAnimate(playing: true, visible: false, attached: true, reduceMotion: false, sleeping: false, lowPower: false), "hidden waveform stops", failures: &failures)
        expect(!WaveformMotion.shouldAnimate(playing: true, visible: true, attached: false, reduceMotion: false, sleeping: false, lowPower: false), "detached waveform stops", failures: &failures)
        expect(!WaveformMotion.shouldAnimate(playing: true, visible: true, attached: true, reduceMotion: true, sleeping: false, lowPower: false), "waveform honors reduced motion", failures: &failures)
        expect(!WaveformMotion.shouldAnimate(playing: true, visible: true, attached: true, reduceMotion: false, sleeping: true, lowPower: false), "waveform stops during screen sleep", failures: &failures)
        expect(!WaveformMotion.shouldAnimate(playing: true, visible: true, attached: true, reduceMotion: false, sleeping: false, lowPower: true), "waveform stops in low power mode", failures: &failures)
        for count in 1...8 {
            for bar in 0..<count {
                let fractions = WaveformMotion.fractions(bar: bar, count: count)
                expect(fractions.allSatisfy { $0.isFinite && $0 >= 0.23 && $0 <= 0.97 }, "waveform heights stay bounded", failures: &failures)
                expect(abs((fractions.first ?? 0) - (fractions.last ?? 1)) < 0.000001, "waveform loops without a height jump", failures: &failures)
                expect((fractions.max() ?? 0) - (fractions.min() ?? 0) > 0.2, "waveform retains visible motion", failures: &failures)
            }
        }
    }

}
