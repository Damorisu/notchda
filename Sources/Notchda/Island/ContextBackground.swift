import AppKit
import SwiftUI

enum HomePalette: String, CaseIterable {
    case dawn, day, dusk, night

    static func resolve(hour: Int, symbol: String) -> Self {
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

    var body: some View {
        let palette = override ?? HomePalette.resolve(hour: hour, symbol: weather.snapshot.conditionSymbol)
        ZStack {
            mesh(palette, rain: rainOverride ?? HomePalette.isPrecipitating(weather.snapshot.conditionSymbol))
                .id(palette).transition(.opacity)
            if palette == .night {
                ProceduralGrain().opacity(0.025).blendMode(.screen)
            }
        }
        .opacity(0.68)
        .mask {
            VStack(spacing: 0) {
                Color.clear.frame(height: headerHeight + 22)
                LinearGradient(stops: [
                    .init(color: .clear, location: 0), .init(color: .black.opacity(0.45), location: 0.35),
                    .init(color: .black.opacity(0.9), location: 0.72), .init(color: .black, location: 1)
                ], startPoint: .top, endPoint: .bottom)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 1.2), value: palette)
        .task {
            while !Task.isCancelled {
                let now = Date()
                let next = Calendar.current.nextDate(after: now, matching: DateComponents(minute: 0, second: 0), matchingPolicy: .nextTime) ?? now.addingTimeInterval(3600)
                do { try await Task.sleep(for: .seconds(next.timeIntervalSince(now))) } catch { return }
                hour = Calendar.current.component(.hour, from: Date())
            }
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder private func mesh(_ palette: HomePalette, rain: Bool) -> some View {
        let colors = palette.colors(rain: rain)
        if #available(macOS 15, *) {
            MeshGradient(width: 3, height: 3, points: [
                SIMD2<Float>(0, 0), SIMD2<Float>(0.5, 0), SIMD2<Float>(1, 0),
                SIMD2<Float>(0, 0.5), SIMD2<Float>(0.5, 0.5), SIMD2<Float>(1, 0.5),
                SIMD2<Float>(0, 1), SIMD2<Float>(0.5, 1), SIMD2<Float>(1, 1)
            ], colors: [.black, .black, .black, colors[0], colors[2], colors[0], colors[0], colors[2], colors[1]])
        } else {
            ZStack {
                LinearGradient(colors: [.black, colors[2]], startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [colors[1], .clear], center: .bottomTrailing, startRadius: 0, endRadius: 300)
            }
        }
    }
}

struct ShelfContextBackground: View {
    let clipboard: Bool
    let targeted: Bool
    let reduceMotion: Bool

    var body: some View {
        ZStack {
            depth.id(clipboard).transition(.opacity)
            ProceduralGrain().opacity(0.03).blendMode(.overlay)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: clipboard)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: targeted)
        .allowsHitTesting(false)
    }

    private var depth: some View {
        RadialGradient(colors: [
            Color(rgb: clipboard ? 0x1A1F29 : targeted ? 0x25436B : 0x1C2433).opacity(clipboard ? 0.38 : targeted ? 0.45 : 0.42),
            Color(rgb: clipboard ? 0x0E1118 : 0x0F141D).opacity(clipboard ? 0.20 : 0.24), .clear
        ], center: UnitPoint(x: clipboard ? 0.25 : 0.5, y: clipboard ? 0.15 : 0.12), startRadius: 0, endRadius: 420)
    }
}
