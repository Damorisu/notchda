import AppKit
import CoreAudio
import CoreGraphics
import Foundation

// MARK: - Continuous Hardware Levels

/// Drag values stay continuous. Discrete keyboard/wheel actions add one percentage
/// point to the current value without aligning it to a percentage grid.
enum HardwareLevelPolicy {
    static let keyboardIncrement: Double = 0.01
    static let writeTolerance: Double = 0.000001

    static func clamp(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(1, max(0, value))
    }

    static func adjustedValue(from currentValue: Double, direction: Int) -> Double {
        clamp(currentValue + Double(direction) * keyboardIncrement)
    }

    static func valuesMatch(_ lhs: Double, _ rhs: Double) -> Bool {
        abs(lhs - rhs) <= writeTolerance
    }

    /// Formats a `0.0...1.0` hardware level as a percentage string, preserving non-integer external values like `37.5%`.
    static func formatPercentage(_ value: Double) -> String {
        let pct = clamp(value) * 100.0
        let roundedInt = pct.rounded()
        if abs(pct - roundedInt) < 0.15 {
            return "\(Int(roundedInt))%"
        }
        let oneDecimal = (pct * 10.0).rounded() / 10.0
        return String(format: "%.1f%%", oneDecimal)
    }
}

// MARK: - Hardware State Models

nonisolated enum DisplayTargetKind: String, Sendable, Equatable {
    case builtIn
    case externalControllable
    case externalUnsupported
    case unavailable
}

nonisolated struct DisplayBrightnessState: Sendable, Equatable {
    var displayID: CGDirectDisplayID
    var displayName: String
    var kind: DisplayTargetKind
    var brightness: Float // 0.0 ... 1.0
    var isSupported: Bool
    var statusNote: String?
}

nonisolated struct KeyboardBacklightState: Sendable, Equatable {
    var keyboardID: UInt64
    var isSupported: Bool
    var brightness: Float // 0.0 ... 1.0
    var isAutoBrightnessEnabled: Bool
    var statusNote: String?
}

enum AudioTransportKind: String, Equatable {
    case builtIn = "내장 오디오"
    case headphones = "헤드폰"
    case bluetooth = "Bluetooth"
    case usb = "USB"
    case display = "외장 모니터 오디오"
    case airPlay = "AirPlay"
    case virtual = "가상 오디오"
    case unknown = "오디오 출력"
}

nonisolated struct AudioOutputState: Sendable, Equatable {
    var deviceID: AudioDeviceID = 0
    var deviceName: String = "시스템 출력"
    var transportKind: AudioTransportKind = .unknown
    var isSupported: Bool
    var isVolumeSettable: Bool = true
    var isMuteSettable: Bool = true
    var volume: Float // 0.0 ... 1.0
    var isMuted: Bool
    var statusNote: String? = nil
}

struct HardwareSliderState: Equatable {
    var isSupported: Bool
    var level: Double
    var isMuted: Bool = false
    var formattedPercent: String
    var statusText: String
    var lastWriteFailed: Bool = false

    init(
        isSupported: Bool,
        level: Double,
        isMuted: Bool = false,
        formattedPercent: String? = nil,
        statusText: String,
        lastWriteFailed: Bool = false
    ) {
        self.isSupported = isSupported
        self.level = level
        self.isMuted = isMuted
        self.formattedPercent = formattedPercent ?? HardwareLevelPolicy.formatPercentage(level)
        self.statusText = statusText
        self.lastWriteFailed = lastWriteFailed
    }

    var speakerSymbol: String {
        if isMuted || level <= 0.001 { return "speaker.slash.fill" }
        if level < 0.35 { return "speaker.wave.1.fill" }
        if level < 0.70 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }
}

protocol HardwareControlBackend: AnyObject {
    var onExternalChange: (() -> Void)? { get set }
    func readDisplayState(preferredScreen: NSScreen?) -> DisplayBrightnessState
    func setDisplayBrightness(_ value: Float, displayID: CGDirectDisplayID) -> Bool
    func readKeyboardState() -> KeyboardBacklightState
    func setKeyboardBrightness(_ value: Float, keyboardID: UInt64) -> Bool
    func readAudioState() -> AudioOutputState
    func readAudioDevices() -> [AudioOutputDevice]
    func selectAudioDevice(_ id: AudioDeviceID) -> Bool
    func setAudioVolume(_ value: Float) -> Bool
    func setAudioMuted(_ muted: Bool) -> Bool
}

nonisolated struct AudioOutputDevice: Sendable, Identifiable, Equatable {
    let id: AudioDeviceID
    let name: String
    let kind: AudioTransportKind

    var symbol: String { kind.symbol }
}

extension AudioTransportKind {
    nonisolated var symbol: String {
        switch self {
        case .builtIn: "hifispeaker.fill"
        case .headphones: "headphones"
        case .bluetooth: "airpodspro"
        case .airPlay: "airplay.audio"
        case .display: "display"
        case .usb: "cable.connector"
        case .virtual, .unknown: "speaker.wave.2.fill"
        }
    }
}

extension HardwareControlBackend {
    func readAudioDevices() -> [AudioOutputDevice] { [] }
    func selectAudioDevice(_ id: AudioDeviceID) -> Bool { false }
}
