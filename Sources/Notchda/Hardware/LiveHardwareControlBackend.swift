import AppKit
import CoreGraphics

final class LiveHardwareControlBackend: HardwareControlBackend {
    var onExternalChange: (() -> Void)?
    private let displayAdapter = DisplayBrightnessAdapter()
    private let keyboardAdapter = KeyboardBacklightAdapter()
    private let audioAdapter = SystemAudioOutputAdapter()

    init() {
        displayAdapter.onBrightnessNotification = { [weak self] in
            Task { @MainActor in self?.onExternalChange?() }
        }
        keyboardAdapter.onKeyboardBrightnessNotification = { [weak self] in
            Task { @MainActor in self?.onExternalChange?() }
        }
        audioAdapter.onAudioChangeNotification = { [weak self] in
            Task { @MainActor in self?.onExternalChange?() }
        }
    }

    func readDisplayState(preferredScreen: NSScreen?) -> DisplayBrightnessState {
        displayAdapter.queryState(for: preferredScreen)
    }

    func setDisplayBrightness(_ value: Float, displayID: CGDirectDisplayID) -> Bool {
        displayAdapter.setBrightness(value, displayID: displayID)
    }

    func readKeyboardState() -> KeyboardBacklightState {
        keyboardAdapter.queryState()
    }

    func setKeyboardBrightness(_ value: Float, keyboardID: UInt64) -> Bool {
        keyboardAdapter.setBrightness(value, keyboardID: keyboardID)
    }

    func readAudioState() -> AudioOutputState {
        audioAdapter.queryState()
    }

    func readAudioDevices() -> [AudioOutputDevice] { audioAdapter.outputDevices() }
    func selectAudioDevice(_ id: UInt32) -> Bool { audioAdapter.selectOutputDevice(id) }

    func setAudioVolume(_ value: Float) -> Bool {
        audioAdapter.setVolume(value)
    }

    func setAudioMuted(_ muted: Bool) -> Bool {
        audioAdapter.setMuted(muted)
    }
}
