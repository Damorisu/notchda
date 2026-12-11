import AppKit
import SwiftUI

nonisolated enum ReadmeDemoScene: String, CaseIterable {
    case media, volume, tabs, controls, shelf

    var duration: TimeInterval {
        switch self {
        case .media: 10
        case .volume: 8
        case .tabs: 7
        case .controls: 9
        case .shelf: 7
        }
    }
}

/// An isolated preference store that never reads or writes preference files.
nonisolated final class ReadmeDemoDefaults: UserDefaults {
    private let lock = NSLock()
    private var values: [String: Any] = [:]

    override func register(defaults registrationDictionary: [String: Any]) {
        lock.withLock {
            for (key, value) in registrationDictionary where values[key] == nil { values[key] = value }
        }
    }

    override func bool(forKey defaultName: String) -> Bool { object(forKey: defaultName) as? Bool ?? false }
    override func double(forKey defaultName: String) -> Double { object(forKey: defaultName) as? Double ?? 0 }
    override func integer(forKey defaultName: String) -> Int { object(forKey: defaultName) as? Int ?? 0 }
    override func string(forKey defaultName: String) -> String? { object(forKey: defaultName) as? String }
    override func dictionary(forKey defaultName: String) -> [String: Any]? { object(forKey: defaultName) as? [String: Any] }
    override func data(forKey defaultName: String) -> Data? { object(forKey: defaultName) as? Data }
    override func stringArray(forKey defaultName: String) -> [String]? { object(forKey: defaultName) as? [String] }

    override func object(forKey defaultName: String) -> Any? {
        lock.withLock { values[defaultName] }
    }

    override func set(_ value: Any?, forKey defaultName: String) {
        lock.withLock { values[defaultName] = value }
    }

    override func removeObject(forKey defaultName: String) {
        _ = lock.withLock { values.removeValue(forKey: defaultName) }
    }
}

enum ReadmeDemo {
    static func makeModel() -> AppState {
        let defaults = ReadmeDemoDefaults()
        let settings = AppSettings(defaults: defaults)
        settings.reduceMotion = false
        settings.clipboardHistoryEnabled = true
        settings.clipboardHistoryPaused = false
        let hardware = HardwareControlService(backend: VisualAuditHardwareBackend(), observeSystemNotifications: false)
        let clipboard = ClipboardService(settings: settings, pasteboard: NSPasteboard(name: .init("notchda.readme-demo")), observeSystemEvents: false, inMemoryOnly: true)
        let model = AppState(
            settings: settings,
            nowPlaying: NowPlayingService(resources: nil, autoStart: false),
            calendar: CalendarService(customEventFetcher: { _, _ in
                let day = Calendar.current.startOfDay(for: Date())
                return [CalendarEventItem(
                    id: "readme-test-event", title: "테스트 일정 1",
                    startDate: day.addingTimeInterval(14 * 3600),
                    endDate: day.addingTimeInterval(15 * 3600), isAllDay: false,
                    calendarColor: .white, calendarTitle: "테스트 일정"
                )]
            }),
            weather: WeatherService(),
            shelf: ShelfService(inMemoryOnly: true),
            timer: TimerService(defaults: defaults, soundEffectRunner: {}, observeWorkspaceWake: false),
            hardware: hardware,
            clipboard: clipboard,
            desktopContextProvider: { _ in false }
        )
        model.isReadmeDemo = true
        model.acceptsPointerHover = false
        model.nowPlaying.setAnimationPreviewTrack(0, playing: false, immediately: true)
        for index in 1...3 {
            clipboard.ingestClipboardCandidate(rawText: "테스트 클립 \(index)")
        }
        hardware.start()
        return model
    }

    static func run(scene: ReadmeDemoScene, model: AppState) {
        model.activeTab = [.tabs, .controls, .shelf].contains(scene) ? .home : .media
        model.setAnimationPreviewExpanded(scene != .media && scene != .shelf)
        // Every scene holds its initial frame for one second.
        switch scene {
        case .media:
            runAfter(1) { model.nowPlaying.setAnimationPreviewTrack(0, immediately: true) }
            runAfter(2) { model.setAnimationPreviewExpanded(true) }
            runAfter(4.5) { model.nowPlaying.setAnimationPreviewTrack(1) }
            runAfter(7) { model.nowPlaying.setAnimationPreviewTrack(2) }
        case .volume:
            Task {
                try? await Task.sleep(for: .seconds(1))
                for step in 0..<40 {
                    model.stepVolumeFromScroll(by: step < 20 ? 1 : -1)
                    try? await Task.sleep(for: .seconds(0.14))
                }
            }
        case .tabs:
            runAfter(2) { withAnimation(IslandDesignTokens.spring) { model.activeTab = .media } }
            runAfter(4) { withAnimation(IslandDesignTokens.spring) { model.activeTab = .shelf } }
        case .controls:
            model.hardware.setAudioVolume(0.15)
            model.hardware.setDisplayBrightness(0.15)
            Task {
                try? await Task.sleep(for: .seconds(1))
                for frame in 0...210 {
                    let level = 0.15 + 0.4 * (1 - cos(Double(frame) / 210 * .pi * 4))
                    model.hardware.setAudioVolume(level)
                    model.hardware.setDisplayBrightness(level)
                    try? await Task.sleep(for: .seconds(1.0 / 30))
                }
            }
        case .shelf:
            runAfter(1) {
                model.shelf.setPreviewItems()
                model.expandForDrop()
                model.setAnimationPreviewExpanded(true)
            }
            runAfter(4) { withAnimation(IslandDesignTokens.spring) { model.shelfSubMode = .clipboard } }
        }
        runAfter(scene.duration) { NSApp.terminate(nil) }
    }
}
