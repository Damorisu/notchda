import SwiftUI

enum HomePalette: String, CaseIterable {
    case dawn, day, dusk, night

    static func resolve(hour: Int) -> Self {
        if hour < 5 || hour >= 20 { return .night }
        if hour < 7 { return .dawn }
        return (17..<20).contains(hour) ? .dusk : .day
    }

    static func isPrecipitating(_ symbol: String) -> Bool {
        ["rain", "drizzle", "snow", "sleet"].contains { symbol.contains($0) }
    }

    // Lower-body anchors in Oklab: L 0.34–0.38, chroma 0.07–0.09.
    func colors(rain: Bool) -> [Color] {
        let anchors: [(Double, Double, Double)]
        switch self {
        case .dawn: anchors = [(0.36, 0.07, -0.05), (0.38, 0.065, 0.035), (0.35, 0.035, -0.07)]
        case .day: anchors = [(0.35, -0.025, -0.085), (0.38, -0.035, -0.075), (0.36, 0.005, -0.09)]
        case .dusk: anchors = [(0.36, 0.075, -0.05), (0.38, 0.065, 0.055), (0.35, 0.065, -0.045)]
        case .night: anchors = [(0.34, 0.005, -0.075), (0.36, -0.015, -0.08), (0.35, 0, -0.07)]
        }
        return anchors.map { lightness, a, b in
            let lab = OklabColor(L: lightness - (rain ? 0.015 : 0),
                                 a: a * (rain ? 0.8 : 1), b: b * (rain ? 0.8 : 1))
            let rgb = lab.toLinearRGB()
            return Color(red: OklabColor.linearToSRGB(rgb.red),
                         green: OklabColor.linearToSRGB(rgb.green),
                         blue: OklabColor.linearToSRGB(rgb.blue))
        }
    }
}

private extension Color {
    init(rgb: UInt32) {
        self.init(red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}

/// Only the weather snapshot and hourly clock invalidate this boundary.
struct HomeContextBackground: View {
    let weather: WeatherService
    let headerHeight: CGFloat
    let reduceMotion: Bool
    var override: HomePalette?
    var rainOverride: Bool?
    @State private var hour = Calendar.current.component(.hour, from: Date())

    var body: some View { Color.clear.allowsHitTesting(false) }
}

struct ShelfContextBackground: View {
    let clipboard: Bool
    let targeted: Bool
    let reduceMotion: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    var body: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(Color(rgb: 0x25436B).opacity(targeted && !reduceTransparency ? 0.28 : 0), lineWidth: 1.5)
            .animation(reduceMotion || systemReduceMotion ? nil : .easeOut(duration: 0.15), value: targeted)
            .allowsHitTesting(false)
    }
}
