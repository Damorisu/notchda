import Foundation

extension SelfCheck {
    static func checkMediaAmbient(failures: inout [String]) {
        let a = NotchOklabPalette.from(accent: MediaAccent(red: 1, green: 0, blue: 0))
        let b = NotchOklabPalette.from(accent: MediaAccent(red: 0, green: 1, blue: 1))
        expect(a.interpolated(to: b, t: 0) == a, "ambient interpolation starts at source", failures: &failures)
        expect(a.interpolated(to: b, t: 1) == b, "ambient interpolation ends at target", failures: &failures)
        let mid = a.interpolated(to: b, t: 0.5)
        expect(abs(mid.primary.L - (a.primary.L + b.primary.L) / 2) < 0.000001,
               "ambient interpolation uses Oklab", failures: &failures)
        let clock = NotchShaderPhaseInterpolator(initialPalette: a)
        clock.setTargetPalette(b, immediate: false)
        _ = clock.step(now: 0, isAnimatingPhase: false)
        for tick in 1...8 {
            _ = clock.step(now: Double(tick) / 10, isAnimatingPhase: false)
        }
        expect(clock.currentPalette.maxComponentDelta(to: b) < 0.000001,
               "ambient transition completes in 0.8 seconds", failures: &failures)
        expect(clock.phase == 0, "paused ambient phase remains stationary", failures: &failures)
        for step in 0...20 {
            let palette = a.interpolated(to: b, t: Double(step) / 20)
            for phase in [0.0, 1.0, 7.0] {
                for y in stride(from: 0, through: 200, by: 20) {
                    for x in 0...10 {
                        let rgb = NotchShaderField.sampleRGB(
                            normalizedX: Double(x) / 10, yFromTop: CGFloat(y),
                            notchHeight: 0, totalHeight: 200, palette: palette, phase: phase)
                        expect(NotchShaderField.whiteTextContrastRatio(over: rgb) >= 4.5 - 0.000001,
                               "ambient field and intermediate palettes preserve contrast", failures: &failures)
                        if y == 0 {
                            expect(rgb == (0, 0, 0), "ambient top edge remains black", failures: &failures)
                        }
                    }
                }
            }
        }
    }
}
