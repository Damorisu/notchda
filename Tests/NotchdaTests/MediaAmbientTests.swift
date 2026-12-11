import Testing
@testable import Notchda

@MainActor
struct MediaAmbientTests {
    @Test func testPaletteInterpolationAndContrast() {
        var failures: [String] = []
        SelfCheck.checkMediaAmbient(failures: &failures)
        #expect(failures.isEmpty)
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
