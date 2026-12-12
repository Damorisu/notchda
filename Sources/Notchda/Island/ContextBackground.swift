import AppKit
import SwiftUI

enum HomePalette: String, CaseIterable {
    case day, dusk, night

    static func resolve(hour: Int, symbol: String) -> Self {
        if symbol.contains("rain") || symbol.contains("drizzle") || symbol.contains("snow") || symbol.contains("sleet") || hour < 6 || hour >= 20 { return .night }
        return (17..<20).contains(hour) || hour == 6 ? .dusk : .day
    }

    var colors: [Color] {
        let hex: [UInt32]
        switch self {
        case .day: hex = [0x070C16, 0x142642, 0x0A1626]
        case .dusk: hex = [0x100B14, 0x2B1828, 0x1F1418]
        case .night: hex = [0x050810, 0x0E1C2E, 0x08111C]
        }
        return hex.map { Color(rgb: $0) }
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
    @State private var hour = Calendar.current.component(.hour, from: Date())

    var body: some View {
        let palette = override ?? HomePalette.resolve(hour: hour, symbol: weather.snapshot.conditionSymbol)
        ZStack {
            mesh(palette).id(palette).transition(.opacity)
        }
        .opacity(0.48)
        .mask {
            VStack(spacing: 0) {
                Color.clear.frame(height: headerHeight + 22)
                LinearGradient(stops: [
                    .init(color: .clear, location: 0), .init(color: .black.opacity(0.9), location: 0.18),
                    .init(color: .black.opacity(0.55), location: 0.72), .init(color: .black.opacity(0.18), location: 1)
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

    @ViewBuilder private func mesh(_ palette: HomePalette) -> some View {
        let colors = palette.colors
        if #available(macOS 15, *) {
            MeshGradient(width: 3, height: 3, points: [
                SIMD2<Float>(0, 0), SIMD2<Float>(0.5, 0), SIMD2<Float>(1, 0),
                SIMD2<Float>(0, 0.5), SIMD2<Float>(0.5, 0.5), SIMD2<Float>(1, 0.5),
                SIMD2<Float>(0, 1), SIMD2<Float>(0.5, 1), SIMD2<Float>(1, 1)
            ], colors: [colors[0], colors[1], colors[0], colors[2], colors[1], colors[2], colors[0], colors[2], colors[0]])
        } else {
            RadialGradient(colors: [colors[1], colors[0]], center: .top, startRadius: 0, endRadius: 450)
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
