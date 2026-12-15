import AppKit
import Observation
import CoreGraphics
import Foundation

// MARK: - Observable HardwareControlService

@Observable
final class HardwareControlService {
    private(set) var displayState = DisplayBrightnessState(
        displayID: CGMainDisplayID(),
        displayName: "내장 디스플레이",
        kind: .builtIn,
        brightness: 0.5,
        isSupported: false,
        statusNote: nil
    )
    private(set) var keyboardState = KeyboardBacklightState(
        keyboardID: 1,
        isSupported: false,
        brightness: 0,
        isAutoBrightnessEnabled: false,
        statusNote: nil
    )
    private(set) var audioState = AudioOutputState(
        isSupported: false,
        volume: 0.5,
        isMuted: false
    )

    /// Tracks the most recent panel-requested value separately from the confirmed hardware state.
    private(set) var lastRequestedDisplayValue: Double?
    private(set) var lastRequestedKeyboardValue: Double?
    private(set) var lastRequestedAudioValue: Double?

    /// Tracks write failure messages when a hardware write is rejected.
    private(set) var displayWriteError: String?
    private(set) var keyboardWriteError: String?
    private(set) var audioWriteError: String?

    /// Total backend write invocations (used for deterministic duplicate-step suppression verification).
    private(set) var displayWriteCount: Int = 0
    private(set) var keyboardWriteCount: Int = 0
    private(set) var audioWriteCount: Int = 0

    var displayBrightness: HardwareSliderState {
        HardwareSliderState(
            isSupported: displayState.isSupported,
            level: Double(displayState.brightness),
            isMuted: false,
            formattedPercent: HardwareLevelPolicy.formatPercentage(Double(displayState.brightness)),
            statusText: displayWriteError ?? displayState.statusNote ?? displayState.displayName,
            lastWriteFailed: displayWriteError != nil
        )
    }

    var keyboardBacklight: HardwareSliderState {
        HardwareSliderState(
            isSupported: keyboardState.isSupported,
            level: Double(keyboardState.brightness),
            isMuted: false,
            formattedPercent: HardwareLevelPolicy.formatPercentage(Double(keyboardState.brightness)),
            statusText: keyboardWriteError ?? keyboardState.statusNote ?? (keyboardState.isSupported ? "키보드 조명" : "미지원"),
            lastWriteFailed: keyboardWriteError != nil
        )
    }

    var audioOutput: HardwareSliderState {
        let defaultStatus: String
        if let err = audioWriteError {
            defaultStatus = err
        } else if let note = audioState.statusNote, !note.isEmpty {
            defaultStatus = note
        } else if !audioState.isSupported {
            defaultStatus = "오디오 출력 제어 불가"
        } else if audioState.isMuted {
            defaultStatus = "음소거"
        } else {
            defaultStatus = audioState.deviceName
        }
        return HardwareSliderState(
            isSupported: audioState.isSupported && audioState.isVolumeSettable,
            level: Double(audioState.volume),
            isMuted: audioState.isMuted,
            formattedPercent: audioState.isMuted ? "음소거" : HardwareLevelPolicy.formatPercentage(Double(audioState.volume)),
            statusText: defaultStatus,
            lastWriteFailed: audioWriteError != nil
        )
    }

    private(set) var audioDevices: [AudioOutputDevice] = []
    @ObservationIgnored var onDeviceListVisibilityChange: ((Bool) -> Void)?
    var showsAudioDevices = false {
        didSet {
            if showsAudioDevices != oldValue { onDeviceListVisibilityChange?(showsAudioDevices) }
        }
    }
    private(set) var deviceSelectionError: String?

    func selectAudioDevice(_ id: UInt32) {
        guard id != audioState.deviceID, audioDevices.contains(where: { $0.id == id }) else { return }
        deviceSelectionError = backend.selectAudioDevice(id) ? nil : "출력 장치 변경 실패"
        refreshFromSystem()
    }

    private func refreshAudioDevices() {
        let devices = backend.readAudioDevices()
        if devices != audioDevices { audioDevices = devices }
    }

    private let backend: HardwareControlBackend
    @ObservationIgnored private weak var preferredScreen: NSScreen?
    @ObservationIgnored private var observers: [Task<Void, Never>] = []
    @ObservationIgnored private var isWritingDisplay = false
    @ObservationIgnored private var isWritingKeyboard = false
    @ObservationIgnored private var isWritingAudio = false

    @ObservationIgnored private var lastDisplayWriteTimestamp: TimeInterval = 0
    @ObservationIgnored private var lastKeyboardWriteTimestamp: TimeInterval = 0
    @ObservationIgnored private var lastAudioWriteTimestamp: TimeInterval = 0
    private let staleCallbackSuppressionWindow: TimeInterval = 0.08

    init(backend: HardwareControlBackend? = nil, observeSystemNotifications: Bool = true) {
        self.backend = backend ?? (DiagnosticIsolation.isActive ? VisualAuditHardwareBackend() : LiveHardwareControlBackend())
        self.backend.onExternalChange = { [weak self] in
            self?.handleExternalNotification()
        }

        if observeSystemNotifications {
            let screenObserver = observeNotifications(NSApplication.didChangeScreenParametersNotification) { [weak self] in
                self?.refreshFromSystem()
            }
            let wakeObserver = observeNotifications(NSWorkspace.didWakeNotification, on: NSWorkspace.shared.notificationCenter) { [weak self] in
                self?.refreshFromSystem()
            }
            observers = [screenObserver, wakeObserver]
        }
    }

    deinit {
        observers.forEach { $0.cancel() }
    }

    func start(preferredScreen: NSScreen? = nil) {
        if let preferredScreen {
            self.preferredScreen = preferredScreen
        }
        refreshFromSystem()
    }

    func updatePreferredScreen(_ screen: NSScreen?) {
        guard preferredScreen !== screen else { return }
        preferredScreen = screen
        refreshFromSystem()
    }

    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    func refreshFromSystemAsync() {
        guard backend is LiveHardwareControlBackend else { refreshFromSystem(); return }
        guard refreshTask == nil else { return }
        let targets = DisplayBrightnessAdapter.targets(for: preferredScreen)
        let writes = (displayWriteCount, keyboardWriteCount, audioWriteCount)
        refreshTask = Task { [weak self] in
            let snapshot = await Task.detached(priority: .userInitiated) {
                let state = DisplayBrightnessAdapter().queryState(targets: targets)
                let keyboard = KeyboardBacklightAdapter().queryState()
                let audio = SystemAudioOutputAdapter()
                return (state, keyboard, audio.queryState(), audio.outputDevices())
            }.value
            guard let self else { return }
            defer { self.refreshTask = nil }
            if writes.0 == self.displayWriteCount && !self.isWritingDisplay && self.displayState != snapshot.0 { self.displayState = snapshot.0 }
            if writes.1 == self.keyboardWriteCount && !self.isWritingKeyboard && self.keyboardState != snapshot.1 { self.keyboardState = snapshot.1 }
            if writes.2 == self.audioWriteCount && !self.isWritingAudio && self.audioState != snapshot.2 { self.audioState = snapshot.2 }
            if self.audioDevices != snapshot.3 { self.audioDevices = snapshot.3 }
        }
    }

    /// Reads current hardware values without writing back or snapping external values (e.g. 37.5% stays 37.5%).
    func refreshFromSystem() {
        refreshAudioDevices()
        if !isWritingDisplay {
            let latestDisplay = backend.readDisplayState(preferredScreen: preferredScreen)
            if displayState != latestDisplay { displayState = latestDisplay }
            if lastRequestedDisplayValue != nil { lastRequestedDisplayValue = nil }
        }
        if !isWritingKeyboard {
            let latestKeyboard = backend.readKeyboardState()
            if keyboardState != latestKeyboard { keyboardState = latestKeyboard }
            if lastRequestedKeyboardValue != nil { lastRequestedKeyboardValue = nil }
        }
        if !isWritingAudio {
            let latestAudio = backend.readAudioState()
            if audioState != latestAudio { audioState = latestAudio }
            if lastRequestedAudioValue != nil { lastRequestedAudioValue = nil }
        }
    }

    private func handleExternalNotification() {
        refreshAudioDevices()
        let now = ProcessInfo.processInfo.systemUptime
        if !isWritingDisplay {
            let latestDisplay = backend.readDisplayState(preferredScreen: preferredScreen)
            if now - lastDisplayWriteTimestamp >= staleCallbackSuppressionWindow
                || latestDisplay.displayID != displayState.displayID
                || abs(Double(latestDisplay.brightness) - (lastRequestedDisplayValue ?? Double(displayState.brightness))) <= 0.01 {
                if displayState != latestDisplay { displayState = latestDisplay }
                if displayWriteError != nil { displayWriteError = nil }
                if lastRequestedDisplayValue != nil { lastRequestedDisplayValue = nil }
            }
        }
        if !isWritingKeyboard {
            let latestKeyboard = backend.readKeyboardState()
            if now - lastKeyboardWriteTimestamp >= staleCallbackSuppressionWindow
                || abs(Double(latestKeyboard.brightness) - (lastRequestedKeyboardValue ?? Double(keyboardState.brightness))) <= 0.01 {
                if keyboardState != latestKeyboard { keyboardState = latestKeyboard }
                if keyboardWriteError != nil { keyboardWriteError = nil }
                if lastRequestedKeyboardValue != nil { lastRequestedKeyboardValue = nil }
            }
        }
        if !isWritingAudio {
            let latestAudio = backend.readAudioState()
            if now - lastAudioWriteTimestamp >= staleCallbackSuppressionWindow
                || latestAudio.deviceID != audioState.deviceID
                || latestAudio.isMuted != audioState.isMuted
                || abs(Double(latestAudio.volume) - (lastRequestedAudioValue ?? Double(audioState.volume))) <= 0.01 {
                if audioState != latestAudio { audioState = latestAudio }
                if audioWriteError != nil { audioWriteError = nil }
                if lastRequestedAudioValue != nil { lastRequestedAudioValue = nil }
            }
        }
    }

    // MARK: - Display Brightness

    func setDisplayBrightness(_ value: Double) {
        guard displayState.isSupported else { return }
        let target = HardwareLevelPolicy.clamp(value)
        applyDisplayBrightness(target)
    }

    func stepDisplayBrightness(by direction: Int) {
        guard displayState.isSupported, direction != 0 else { return }
        let target = HardwareLevelPolicy.adjustedValue(from: Double(displayState.brightness), direction: direction)
        applyDisplayBrightness(target)
    }

    private func applyDisplayBrightness(_ target: Double) {
        guard displayState.isSupported else { return }
        if displayWriteError == nil,
           (lastRequestedDisplayValue.map { HardwareLevelPolicy.valuesMatch($0, target) } == true
                || HardwareLevelPolicy.valuesMatch(Double(displayState.brightness), target)) {
            lastRequestedDisplayValue = target
            return
        }

        lastRequestedDisplayValue = target
        lastDisplayWriteTimestamp = ProcessInfo.processInfo.systemUptime
        isWritingDisplay = true
        defer { isWritingDisplay = false }

        displayWriteCount += 1
        let targetFloat = Float(target)
        let ok = backend.setDisplayBrightness(targetFloat, displayID: displayState.displayID)
        let readback = backend.readDisplayState(preferredScreen: preferredScreen)

        if ok {
            displayWriteError = nil
            displayState = readback
            // If driver commits asynchronously, reflect the requested target while keeping readback metadata
            if abs(readback.brightness - targetFloat) > 0.06 {
                displayState.brightness = targetFloat
            }
        } else {
            displayWriteError = "화면 밝기 변경 실패"
            displayState = readback
            if lastRequestedDisplayValue != nil { lastRequestedDisplayValue = nil }
        }
    }

    // MARK: - Keyboard Backlight

    func setKeyboardBacklight(_ value: Double) {
        guard keyboardState.isSupported else { return }
        let target = HardwareLevelPolicy.clamp(value)
        applyKeyboardBrightness(target)
    }

    func stepKeyboardBrightness(by direction: Int) {
        guard keyboardState.isSupported, direction != 0 else { return }
        let target = HardwareLevelPolicy.adjustedValue(from: Double(keyboardState.brightness), direction: direction)
        applyKeyboardBrightness(target)
    }

    private func applyKeyboardBrightness(_ target: Double) {
        guard keyboardState.isSupported else { return }
        if keyboardWriteError == nil,
           (lastRequestedKeyboardValue.map { HardwareLevelPolicy.valuesMatch($0, target) } == true
                || HardwareLevelPolicy.valuesMatch(Double(keyboardState.brightness), target)) {
            lastRequestedKeyboardValue = target
            return
        }

        lastRequestedKeyboardValue = target
        lastKeyboardWriteTimestamp = ProcessInfo.processInfo.systemUptime
        isWritingKeyboard = true
        defer { isWritingKeyboard = false }

        keyboardWriteCount += 1
        let targetFloat = Float(target)
        let ok = backend.setKeyboardBrightness(targetFloat, keyboardID: keyboardState.keyboardID)
        let readback = backend.readKeyboardState()

        if ok {
            keyboardWriteError = nil
            keyboardState = readback
            if abs(readback.brightness - targetFloat) > 0.06 {
                keyboardState.brightness = targetFloat
            }
        } else {
            keyboardWriteError = "키보드 조명 변경 실패"
            keyboardState = readback
            if lastRequestedKeyboardValue != nil { lastRequestedKeyboardValue = nil }
        }
    }

    // MARK: - Audio Output Volume

    func setAudioVolume(_ value: Double) {
        guard audioState.isSupported, audioState.isVolumeSettable else { return }
        let target = HardwareLevelPolicy.clamp(value)
        applyAudioVolume(target)
    }

    func stepAudioVolume(by direction: Int) {
        guard audioState.isSupported, audioState.isVolumeSettable, direction != 0 else { return }
        let effectiveCurrent = (audioState.isMuted && direction > 0 && audioState.volume <= 0.001)
            ? 0.0
            : Double(audioState.volume)
        let target = HardwareLevelPolicy.adjustedValue(from: effectiveCurrent, direction: direction)
        applyAudioVolume(target)
    }

    private func applyAudioVolume(_ target: Double) {
        guard audioState.isSupported, audioState.isVolumeSettable else { return }
        let willUnmute = target > 0.001 && audioState.isMuted
        if !willUnmute, audioWriteError == nil,
           (lastRequestedAudioValue.map { HardwareLevelPolicy.valuesMatch($0, target) } == true
                || HardwareLevelPolicy.valuesMatch(Double(audioState.volume), target)) {
            lastRequestedAudioValue = target
            return
        }

        lastRequestedAudioValue = target
        lastAudioWriteTimestamp = ProcessInfo.processInfo.systemUptime
        isWritingAudio = true
        defer { isWritingAudio = false }

        audioWriteCount += 1
        let targetFloat = Float(target)
        let ok = backend.setAudioVolume(targetFloat)
        let readback = backend.readAudioState()

        if ok {
            audioWriteError = nil
            audioState = readback
            if abs(readback.volume - targetFloat) > 0.06 {
                audioState.volume = targetFloat
            }
            if targetFloat > 0.001 {
                audioState.isMuted = false
            }
        } else {
            audioWriteError = "음량 변경 실패"
            audioState = readback
            if lastRequestedAudioValue != nil { lastRequestedAudioValue = nil }
        }
    }

    func toggleAudioMute() {
        guard audioState.isSupported else { return }
        let nextMuted = !audioState.isMuted
        isWritingAudio = true
        defer { isWritingAudio = false }
        lastAudioWriteTimestamp = ProcessInfo.processInfo.systemUptime

        if backend.setAudioMuted(nextMuted) {
            audioWriteError = nil
            let readback = backend.readAudioState()
            audioState = readback
            audioState.isMuted = nextMuted
        } else {
            audioWriteError = "음소거 변경 실패"
            audioState = backend.readAudioState()
        }
    }

    func openDisplaySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    func openKeyboardSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    func openSoundSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}
