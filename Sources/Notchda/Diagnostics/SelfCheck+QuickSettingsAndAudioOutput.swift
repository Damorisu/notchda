import Observation
import os
import AppKit
import Foundation

extension SelfCheck {
    static func checkQuickSettingsAndAudioOutput(failures: inout [String]) {
        final class MockHardwareBackend: HardwareControlBackend {
            var onExternalChange: (() -> Void)?
            var display = DisplayBrightnessState(
                displayID: 1,
                displayName: "내장 Liquid Retina XDR",
                kind: .builtIn,
                brightness: 0.6,
                isSupported: true,
                statusNote: nil
            )
            var keyboard = KeyboardBacklightState(
                keyboardID: 1,
                isSupported: true,
                brightness: 0.4,
                isAutoBrightnessEnabled: true,
                statusNote: nil
            )
            var audio = AudioOutputState(
                deviceID: 10,
                deviceName: "MacBook Pro 스피커",
                transportKind: .builtIn,
                isSupported: true,
                volume: 0.5,
                isMuted: false
            )

            func readDisplayState(preferredScreen: NSScreen?) -> DisplayBrightnessState { display }
            func setDisplayBrightness(_ value: Float, displayID: CGDirectDisplayID) -> Bool {
                guard display.isSupported else { return false }
                display.brightness = value
                return true
            }
            func readKeyboardState() -> KeyboardBacklightState { keyboard }
            func setKeyboardBrightness(_ value: Float, keyboardID: UInt64) -> Bool {
                guard keyboard.isSupported else { return false }
                keyboard.brightness = value
                return true
            }
            func readAudioState() -> AudioOutputState { audio }
            func setAudioVolume(_ value: Float) -> Bool {
                guard audio.isSupported else { return false }
                audio.volume = value
                if value > 0.005 { audio.isMuted = false }
                return true
            }
            func setAudioMuted(_ muted: Bool) -> Bool {
                guard audio.isSupported else { return false }
                audio.isMuted = muted
                return true
            }
        }

        let devicesBackend = VisualAuditHardwareBackend()
        let devicesService = HardwareControlService(backend: devicesBackend, observeSystemNotifications: false)
        devicesService.start()
        devicesService.selectAudioDevice(2)
        expect(devicesService.audioState.deviceID == 2, "mock output selection updates current device", failures: &failures)
        devicesBackend.rejectsDeviceSelection = true
        devicesService.selectAudioDevice(3)
        expect(devicesService.audioState.deviceID == 2 && devicesService.deviceSelectionError != nil,
               "rejected output selection preserves current device", failures: &failures)
        devicesBackend.devices.removeLast()
        devicesBackend.onExternalChange?()
        expect(devicesService.audioDevices.count == 2, "external device removal refreshes list", failures: &failures)

        let mockHW = MockHardwareBackend()
        let hwService = HardwareControlService(backend: mockHW, observeSystemNotifications: false)
        hwService.start()
        let hardwareNotified = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking {
            _ = (
                hwService.displayState, hwService.keyboardState, hwService.audioState,
                hwService.lastRequestedDisplayValue, hwService.lastRequestedKeyboardValue, hwService.lastRequestedAudioValue,
                hwService.displayWriteError, hwService.keyboardWriteError, hwService.audioWriteError,
                hwService.displayWriteCount, hwService.keyboardWriteCount, hwService.audioWriteCount
            )
        } onChange: {
            hardwareNotified.withLock { $0 = true }
        }
        hwService.refreshFromSystem()
        mockHW.onExternalChange?()
        expect(!hardwareNotified.withLock { $0 }, "unchanged hardware reads do not redraw controls", failures: &failures)
        expect(abs(hwService.displayState.brightness - 0.6) < 0.001, "initial display brightness read", failures: &failures)
        hwService.setDisplayBrightness(Double(0.85))
        expect(hardwareNotified.withLock { $0 }, "changed hardware state notifies controls", failures: &failures)
        expect(abs(mockHW.display.brightness - 0.85) < 0.001, "display slider updates backend brightness", failures: &failures)
        hwService.setDisplayBrightness(0.371)
        hwService.setDisplayBrightness(0.374)
        expect(abs(mockHW.display.brightness - 0.374) < 0.00001, "display drag preserves continuous fractional levels", failures: &failures)
        let displayWrites = hwService.displayWriteCount
        hwService.setDisplayBrightness(0.374)
        expect(hwService.displayWriteCount == displayWrites, "identical continuous display value is not written twice", failures: &failures)

        // Unsupported external display state
        mockHW.display = DisplayBrightnessState(
            displayID: 2,
            displayName: "외장 모니터",
            kind: .externalUnsupported,
            brightness: 0.5,
            isSupported: false,
            statusNote: "외장 모니터 밝기 제어 미지원"
        )
        hwService.refreshFromSystem()
        expect(!hwService.displayBrightness.isSupported, "unsupported external display disables slider", failures: &failures)
        hwService.setDisplayBrightness(Double(0.2))
        expect(abs(mockHW.display.brightness - 0.5) < 0.001, "disabled display slider does not mutate brightness", failures: &failures)

        expect(HardwareLevelPolicy.clamp(1.2) == 1, "continuous hardware maximum is clamped", failures: &failures)
        expect(HardwareLevelPolicy.clamp(-0.1) == 0, "continuous hardware minimum is clamped", failures: &failures)

        // External values stay untouched; discrete input adjusts relative to that value.
        mockHW.audio.volume = 0.375
        hwService.refreshFromSystem()
        expect(abs(hwService.audioState.volume - 0.375) < 0.001, "external 37.5% audio volume is preserved without auto-snapping", failures: &failures)
        hwService.stepAudioVolume(by: 1)
        expect(abs(mockHW.audio.volume - 0.385) < 0.001, "fine input adjusts 37.5% to 38.5% without snapping", failures: &failures)
        mockHW.audio.volume = 0.375
        hwService.refreshFromSystem()
        hwService.stepAudioVolume(by: -1)
        expect(abs(mockHW.audio.volume - 0.365) < 0.001, "fine input adjusts 37.5% to 36.5% without snapping", failures: &failures)

        hwService.setAudioVolume(0.371)
        hwService.setAudioVolume(0.374)
        expect(abs(mockHW.audio.volume - 0.374) < 0.00001, "media volume preserves continuous fractional levels", failures: &failures)
        hwService.setKeyboardBacklight(0.231)
        hwService.setKeyboardBacklight(0.237)
        expect(abs(mockHW.keyboard.brightness - 0.237) < 0.00001, "keyboard backlight preserves continuous fractional levels", failures: &failures)

        var inputTime: TimeInterval = 0
        var writes: [Double] = []
        let input = ContinuousControlInput(now: { inputTime })
        input.submit(0.371) { writes.append($0) }
        inputTime = 0.002
        input.submit(0.372) { writes.append($0) }
        inputTime = 0.004
        input.submit(0.374) { writes.append($0) }
        expect(writes == [0.371], "dense drag samples are coalesced before hardware IO", failures: &failures)
        input.finish()
        expect(writes == [0.371, 0.374], "ending drag flushes the final fractional value", failures: &failures)

        hwService.setKeyboardBacklight(Double(0.75))
        expect(abs(mockHW.keyboard.brightness - 0.75) < 0.001, "keyboard backlight slider updates backend", failures: &failures)
        hwService.toggleAudioMute()
        expect(hwService.audioState.isMuted, "audio mute toggle updates state", failures: &failures)

        // CoreAudio Bluetooth audio output switching remains supported after Bluetooth device management removal
        mockHW.audio = AudioOutputState(
            deviceID: 22,
            deviceName: "AirPods Pro",
            transportKind: .bluetooth,
            isSupported: true,
            volume: 0.65,
            isMuted: false
        )
        mockHW.onExternalChange?()
        hwService.refreshFromSystem()
        expect(
            hwService.audioState.deviceID == 22
                && hwService.audioState.deviceName == "AirPods Pro"
                && hwService.audioState.transportKind == .bluetooth,
            "switching CoreAudio output to Bluetooth audio device updates active audio state",
            failures: &failures
        )
    }

}
