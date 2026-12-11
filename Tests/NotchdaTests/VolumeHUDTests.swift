import AppKit
import CryptoKit
import Foundation
import Testing
@testable import Notchda

@Suite struct VolumeHUDTests {
    @Test func testScrollStepChangesVolumeAndHUDExpires() async {
        let suite = "notchda.tests.hud.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        let backend = VisualAuditHardwareBackend()
        backend.audio.volume = 0.5
        let hardware = HardwareControlService(backend: backend, observeSystemNotifications: false)
        hardware.start()
        let store = ClipboardEncryptedStore(
            fileURL: FileManager.default.temporaryDirectory
                .appendingPathComponent("NotchdaHUDTest-\(UUID().uuidString).enc"),
            keyProvider: { SymmetricKey(size: .bits256) }
        )
        let model = AppState(
            settings: settings,
            nowPlaying: NowPlayingService(autoStart: false),
            calendar: CalendarService(customEventFetcher: { _, _ in [] }),
            weather: WeatherService(fixedSnapshot: .unavailable),
            timer: TimerService(
                defaults: defaults,
                persistenceKey: "tests.hud.timer",
                soundEffectRunner: {},
                observeWorkspaceWake: false
            ),
            hardware: hardware,
            clipboard: ClipboardService(settings: settings, store: store, observeSystemEvents: false),
            desktopContextProvider: { _ in false }
        )
        model.volumeHUDDuration = 0.3

        model.stepVolumeFromScroll(by: 1)
        #expect(model.isVolumeHUDVisible)
        #expect(abs(hardware.audioOutput.level - 0.51) <= 0.0001)

        try? await Task.sleep(for: .milliseconds(200))
        // Extend past the original deadline.
        model.stepVolumeFromScroll(by: 1)
        #expect(model.isVolumeHUDVisible)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(model.isVolumeHUDVisible)
        #expect(await eventually(timeout: 1) { !model.isVolumeHUDVisible })
    }
}
