import AppKit
import Testing
@testable import Notchda

@MainActor
struct MediaAmbientTests {
    @Test func testPaletteInterpolationAndContrast() {
        var failures: [String] = []
        SelfCheck.checkMediaAmbient(failures: &failures)
        #expect(failures.isEmpty)
    }

    @Test func testPaletteRetargetingAndPhaseFreeze() {
        let a = NotchOklabPalette.from(accent: MediaAccent(red: 1, green: 0, blue: 0))
        let b = NotchOklabPalette.from(accent: MediaAccent(red: 0, green: 0, blue: 1))
        let clock = NotchShaderPhaseInterpolator(initialPalette: a)
        clock.setTargetPalette(b, immediate: false)
        _ = clock.step(now: 0, isAnimatingPhase: true)
        for tick in 1...4 { _ = clock.step(now: Double(tick) / 10, isAnimatingPhase: true) }
        #expect(clock.currentPalette.maxComponentDelta(to: a.interpolated(to: b, t: 0.5)) < 0.000001)
        let current = clock.currentPalette
        clock.setTargetPalette(a, immediate: false)
        #expect(clock.currentPalette == current)
        let phase = clock.phase
        clock.pauseTrackingClock()
        _ = clock.step(now: 100, isAnimatingPhase: false)
        #expect(clock.phase == phase)
        _ = clock.step(now: 101, isAnimatingPhase: true, reduceMotion: true)
        #expect(clock.phase == phase)
        #expect(clock.currentPalette == a)
    }

    @Test func testRenderedFieldContrastAndMotion() throws {
        let warm = NotchOklabPalette.from(accent: MediaAccent(red: 1, green: 0.7, blue: 0.1))
        let cool = NotchOklabPalette.from(accent: MediaAccent(red: 0.1, green: 0.3, blue: 1))
        var frames: [Data] = []
        for palette in [warm, warm.interpolated(to: cool, t: 0.5), cool] {
            for phase in [0.0, 1.0, 7.0] {
                let image = try #require(NotchMetalFlowingGradientRenderer.shared.renderCGImage(
                    logicalSize: CGSize(width: 448, height: 180), notchHeight: 0,
                    palette: palette, phase: phase))
                let data = try #require(image.dataProvider?.data) as Data
                for offset in stride(from: 0, to: data.count, by: 4) {
                    let rgb = (red: Double(data[offset]) / 255,
                               green: Double(data[offset + 1]) / 255,
                               blue: Double(data[offset + 2]) / 255)
                    #expect(NotchShaderField.whiteTextContrastRatio(over: rgb) >= 4.5)
                }
                frames.append(data)
            }
        }
        #expect(frames[0] != frames[1])
        #expect(frames[0] != frames[6])
        #expect(warm.primary.L >= 0.36)
        #expect(warm.tertiary.L >= 0.38)
    }

    @Test func testPaletteInterpolationClampsAndIsContinuous() {
        let a = NotchOklabPalette.from(accent: MediaAccent(red: 1, green: 1, blue: 1))
        let b = NotchOklabPalette.from(accent: MediaAccent(red: 0, green: 0, blue: 1))
        #expect(a.interpolated(to: b, t: -1) == a)
        #expect(a.interpolated(to: b, t: 2) == b)
        for step in 0..<100 {
            let left = a.interpolated(to: b, t: Double(step) / 100)
            let right = a.interpolated(to: b, t: Double(step + 1) / 100)
            #expect(left.maxComponentDelta(to: right) < 0.02)
        }
    }
}
