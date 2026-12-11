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
        expect(MediaAmbientContrast.minimumWhiteContrast >= 4.5,
               "ambient guarantees white text contrast", failures: &failures)
        for step in 0...100 {
            let palette = a.interpolated(to: b, t: Double(step) / 100)
            for lab in [palette.primary, palette.secondary, palette.tertiary] {
                for playing in [false, true] {
                    let rgb = MediaAmbientContrast.color(lab, playing: playing)
                    expect(max(rgb.red, rgb.green, rgb.blue) <= MediaAmbientContrast.maximumComponent,
                           "ambient intermediate pixels remain bounded", failures: &failures)
                }
            }
        }
    }
}
