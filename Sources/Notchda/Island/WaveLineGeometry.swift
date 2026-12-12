import Foundation
import CoreGraphics

nonisolated struct WaveStrandSpec {
    let index: Int
    let gain: Double
    let frequency: Double
    let speed: Double
    let lineWidth: CGFloat
    let samples: Int
    let domainScale: Double
    var sign: Double { index.isMultiple(of: 2) ? 1 : -1 }
    func opacity(_ mood: AudioFeatureSnapshot) -> Double {
        func smooth(_ value: Double, _ low: Double, _ high: Double) -> Double {
            let t = min(1, max(0, (value - low) / (high - low))); return t * t * (3 - 2 * t)
        }
        switch index {
        case 0: return 1
        case 1: return 0.36 + 0.32 * mood.arousal
        case 2: return (0.10 + 0.42 * mood.brightness * mood.arousal) * smooth(mood.arousal, 0.20, 0.65)
        default: return (0.12 + 0.20 * mood.energy) * smooth(mood.energy, 0.15, 0.55)
        }
    }
}

nonisolated enum WaveLineGeometry {
    static func attenuation(_ u: Double, domainScale: Double) -> Double {
        func raw(_ x: Double) -> Double { pow(4 / (4 + pow(x, 4)), 4) }
        let edge = raw(domainScale)
        return max(0, (raw(domainScale * u) - edge) / (1 - edge))
    }
    static func strandSpecs(forHeight height: CGFloat) -> [WaveStrandSpec] {
        let values: [(Double, Double, Double, CGFloat)]
        let samples: Int, scale: Double
        if height < 18 {
            values = [(1, 1.65, 1, 1.4), (0.62, 2.20, 1.28, 0.9)]; samples = 13; scale = 1.65
        } else if height <= 30 {
            values = [(1, 2.15, 1, 1.6), (0.68, 2.85, 1.24, 1.1), (0.42, 3.70, 1.52, 0.85)]; samples = 17; scale = 1.8
        } else {
            values = [(1, 2.40, 1, 1.9), (0.72, 3.15, 1.26, 1.3), (0.46, 4.15, 1.58, 0.95), (0.86, 1.50, 0.72, 2.6)]; samples = 25; scale = 2
        }
        return values.enumerated().map { i, v in
            WaveStrandSpec(index: i, gain: v.0, frequency: v.1 * .pi, speed: v.2, lineWidth: v.3, samples: samples, domainScale: scale)
        }
    }
    static func samplePoints(size: CGSize, strand: WaveStrandSpec, mood: AudioFeatureSnapshot, phase: Double, presence: Double) -> [CGPoint] {
        let eta2 = 0.04 + 0.24 * mood.brightness, eta3 = 0.14 * pow(mood.brightness, 2)
        let fundamental = 1 - 0.55 * eta2 - 0.5 * eta3
        let density = 0.85 + 0.35 * mood.brightness + 0.15 * mood.normalizedTempo
        let offset = Double(strand.index) * 1.9
        let band: Double
        switch strand.index {
        case 1: band = (mood.lowMid + mood.mid + mood.highMid) / 3
        case 2: band = (mood.highMid + mood.high + mood.air) / 3
        case 3: band = (mood.low + mood.lowMid) / 2
        default: band = (mood.low + mood.lowMid + mood.mid) / 3
        }
        let amplitude = (0.04 + mood.amplitude * (1 + 0.26 * mood.beatPulse) * strand.gain * (0.65 + 0.35 * band)) * presence
        let maximum = max(1, size.height / 2 - strand.lineWidth - 1.5)
        let clip = max(1, size.height / 2 - strand.lineWidth / 2 - 1)
        return (0..<strand.samples).map { i in
            let x = Double(i) / Double(strand.samples - 1), u = 2 * x - 1
            let angle = strand.frequency * density * u, flow = strand.speed * phase
            let wave = fundamental * sin(angle - flow + offset)
                + eta2 * sin(2 * angle - 1.62 * flow + 1.3 * offset + 0.7)
                + eta3 * sin(3 * angle - 2.35 * flow + 2.1 * offset)
            let y = strand.sign * attenuation(u, domainScale: strand.domainScale) * wave * amplitude * maximum
            return CGPoint(x: x * size.width, y: size.height / 2 + min(clip, max(-clip, y)))
        }
    }
    static func path(size: CGSize, strand: WaveStrandSpec, mood: AudioFeatureSnapshot, phase: Double, presence: Double) -> CGPath {
        let points = samplePoints(size: size, strand: strand, mood: mood, phase: phase, presence: presence)
        let path = CGMutablePath(); path.move(to: points[0])
        let margin = strand.lineWidth / 2 + 1
        func clamp(_ p: CGPoint) -> CGPoint { CGPoint(x: min(size.width, max(0, p.x)), y: min(size.height - margin, max(margin, p.y))) }
        for i in 0..<(points.count - 1) {
            let previous = points[max(0, i - 1)], a = points[i], b = points[i + 1], next = points[min(points.count - 1, i + 2)]
            path.addCurve(to: b, control1: clamp(CGPoint(x: a.x + (b.x - previous.x) / 6, y: a.y + (b.y - previous.y) / 6)),
                          control2: clamp(CGPoint(x: b.x - (next.x - a.x) / 6, y: b.y - (next.y - a.y) / 6)))
        }
        return path
    }
}
