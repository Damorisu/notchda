import Testing
@testable import Notchda

@MainActor
struct MediaAmbientTests {
    @Test func testPaletteInterpolationAndContrast() {
        var failures: [String] = []
        SelfCheck.checkMediaAmbient(failures: &failures)
        #expect(failures.isEmpty)
    }

    @Test func testAnimatedVectorMatchesOklabPaletteInterpolation() {
        let a = NotchOklabPalette.from(accent: MediaAccent(red: 1, green: 0, blue: 0))
        let b = NotchOklabPalette.from(accent: MediaAccent(red: 0, green: 0, blue: 1))
        for step in 0...100 {
            let fraction = Double(step) / 100
            var delta = AmbientPaletteVector(b) - AmbientPaletteVector(a)
            delta.scale(by: fraction)
            let rendered = AmbientPaletteVector(a) + delta
            let expected = a.interpolated(to: b, t: fraction)
            for (actual, target) in zip(rendered.colors, [expected.primary, expected.secondary, expected.tertiary]) {
                #expect(abs(actual.L - target.L) < 0.000001)
                #expect(abs(actual.a - target.a) < 0.000001)
                #expect(abs(actual.b - target.b) < 0.000001)
            }
        }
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
