import AppKit
import SwiftUI

nonisolated enum ReadmeDemoScene: String, CaseIterable {
    case media, volume, tabs, controls, shelf, calendar, devices, viz, interaction

    var duration: TimeInterval {
        switch self {
        case .viz: Double(AudioVisualizationStyle.allCases.count) * 4
        case .media: 10
        case .volume: 8
        case .tabs: 7
        case .controls, .interaction: 9
        case .shelf, .calendar, .devices: 7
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
    static func validArguments(_ arguments: [String]) -> Bool {
        var index = 1
        var seen = Set<String>()
        while index < arguments.count {
            let option = arguments[index]
            guard seen.insert(option).inserted else { return false }
            switch option {
            case "--dry-timeline", "--no-backdrop": index += 1
            case "--readme-demo", "--glass-backdrop":
                guard index + 1 < arguments.count else { return false }
                let value = arguments[index + 1]
                guard option == "--readme-demo"
                    ? ReadmeDemoScene(rawValue: value) != nil
                    : ["glass", "visual"].contains(value) else { return false }
                index += 2
            default: return false
            }
        }
        return seen.contains("--readme-demo")
    }

    static func makeModel(scene: ReadmeDemoScene = .media, qa: Bool = false) -> AppState {
        let defaults = ReadmeDemoDefaults()
        let settings = AppSettings(defaults: defaults)
        settings.reduceMotion = false
        settings.clipboardHistoryEnabled = true
        settings.clipboardHistoryPaused = false
        let hardwareBackend = VisualAuditHardwareBackend()
        hardwareBackend.audio.deviceName = "Test Speakers"
        hardwareBackend.audio.transportKind = .builtIn
        if qa {
            hardwareBackend.devices += (4...18).map { AudioOutputDevice(id: UInt32($0), name: "Test Output \($0)", kind: .headphones) }
        }
        let hardware = HardwareControlService(backend: hardwareBackend, observeSystemNotifications: false)
        let clipboard = ClipboardService(settings: settings, pasteboard: NSPasteboard(name: .init("notchda.readme-demo")), observeSystemEvents: false, inMemoryOnly: true)
        let model = AppState(
            settings: settings,
            nowPlaying: NowPlayingService(resources: nil, autoStart: false),
            calendar: CalendarService(customEventFetcher: { weekStart, _ in
                (0..<7).map { index in
                    let day = Calendar.current.date(byAdding: .day, value: index, to: weekStart)!
                    return CalendarEventItem(
                        id: "readme-test-event-\(index)", title: "테스트 일정 \(index + 1)",
                        startDate: day.addingTimeInterval(14 * 3600),
                        endDate: day.addingTimeInterval(15 * 3600), isAllDay: false,
                        calendarColor: .white, calendarTitle: "테스트 일정"
                    )
                }
            }),
            weather: WeatherService(fixedSnapshot: WeatherSnapshot(
                temperature: 22, conditionSymbol: "sun.max.fill", conditionText: "맑음",
                highTemperature: 26, lowTemperature: 17, locationName: "서울",
                conditionTint: Color(red: 1, green: 0.72, blue: 0.18)
            )),
            shelf: ShelfService(inMemoryOnly: true),
            timer: TimerService(defaults: defaults, soundEffectRunner: {}, observeWorkspaceWake: false),
            hardware: hardware,
            clipboard: clipboard,
            desktopContextProvider: { _ in false }
        )
        if [.controls, .calendar, .interaction].contains(scene) {
            model.auditHomePalette = .dusk
            model.auditHomeRain = false
        }
        model.isReadmeDemo = true
        model.acceptsPointerHover = false
        model.nowPlaying.setAnimationPreviewTrack(0, playing: scene == .media || scene == .viz, immediately: true)
        for index in 1...3 {
            clipboard.ingestClipboardCandidate(rawText: "테스트 클립 \(index)")
        }
        hardware.start()
        model.calendar.checkAuthorization()
        model.setAnimationPreviewExpanded(scene != .media && scene != .viz)
        return model
    }

    struct Event {
        let time: TimeInterval
        let label: String
        let apply: (AppState) -> Void
    }

    static func timeline(scene: ReadmeDemoScene) -> [Event] {
        var events: [Event] = [Event(time: 0, label: [.media, .viz].contains(scene) ? "collapsed; playing track 0; artwork wing + waveform" : "expanded, pinned; clean 800x360 backdrop") { model in
            model.activeTab = [.tabs, .controls, .shelf, .calendar, .interaction].contains(scene) ? .home : .media
            model.setAnimationPreviewExpanded(scene != .media && scene != .viz)
        }]
        func add(_ time: TimeInterval, _ label: String, _ apply: @escaping (AppState) -> Void) {
            events.append(Event(time: time, label: label, apply: apply))
        }
        switch scene {
        case .interaction:
            add(0.5, "mock pointer entered controls") { $0.interactionPreview = .hovered }
            add(1.5, "mock mouse down") { $0.interactionPreview = .pressed }
            add(1.8, "mock mouse up") { $0.interactionPreview = .hovered }
            add(2.5, "mock dial drag began") {
                $0.interactionPreview = .none
                $0.timer.beginDialInteraction(initialAngleRadians: 0)
            }
            for frame in 1...30 {
                add(2.5 + Double(frame) / 10, "mock dial drag sample \(frame)") {
                    $0.timer.updateDialInteraction(currentAngleRadians: Double(frame) * .pi / 60, stepMode: .fastOneMinute)
                }
            }
            add(5.6, "mock dial drag ended") { $0.timer.endDialInteraction() }
            add(6.5, "start timer") { $0.timer.start() }
            add(7.5, "pause timer") { $0.timer.pause() }
        case .viz:
            for (index, style) in AudioVisualizationStyle.allCases.enumerated() {
                for expanded in [false, true] {
                    add(Double(index) * 4 + (expanded ? 0.7 : 0), "\(style.title); \(expanded ? "media" : "ear")") {
                        $0.settings.visualizationStyle = style
                        $0.settings.reactsToAudio = false
                        $0.setAnimationPreviewExpanded(expanded)
                    }
                }
            }
        case .media:
            add(1.5, "expand, then pin; playing gradient") { $0.setAnimationPreviewExpanded(true) }
            add(4.5, "track 1") { $0.nowPlaying.setAnimationPreviewTrack(1) }
            add(7, "track 2") { $0.nowPlaying.setAnimationPreviewTrack(2) }
        case .volume:
            // Refresh the HUD while sweeping up for 2.5s, down for 2.5s,
            // then holding the low endpoint through the end of the recording.
            for frame in 0..<80 {
                let time = Double(frame) / 10
                let level = time <= 2.5 ? 0.2 + 0.7 * time / 2.5
                    : time <= 5 ? 0.9 - 0.7 * (time - 2.5) / 2.5 : 0.2
                add(time, "right-ear volume HUD \(Int((level * 100).rounded()))%") {
                    $0.hardware.setAudioVolume(level)
                    $0.showVolumeHUD()
                }
            }
        case .tabs:
            for (index, tab) in [IslandExpandedTab.media, .shelf, .home].enumerated() {
                add(Double(index + 1) * 1.2, "tab \(tab)") { model in
                    withAnimation(IslandDesignTokens.spring) { model.activeTab = tab }
                }
            }
        case .controls:
            for frame in 0...240 {
                let level = 0.15 + 0.4 * (1 - cos(Double(frame) / 240 * .pi * 4))
                add(Double(frame) / 30, "volume + brightness \(String(format: "%.2f", level))") {
                    $0.hardware.setAudioVolume(level)
                    $0.hardware.setDisplayBrightness(level)
                }
            }
        case .calendar:
            for (index, dayIndex) in [1, 3, 5].enumerated() {
                add(Double(index + 1) * 1.5, "select weekday \(dayIndex + 1); 테스트 일정 \(dayIndex + 1)") { model in
                    let day = model.calendar.weekDays[dayIndex].date
                    withAnimation(IslandDesignTokens.spring) { model.calendar.selectDate(day) }
                }
            }
        case .devices:
            add(1, "open output device list") { $0.hardware.showsAudioDevices = true }
            add(2.5, "select Test Headphones") { $0.hardware.selectAudioDevice(2) }
            add(4, "select Test Speakers") { $0.hardware.selectAudioDevice(1) }
            add(5.5, "close output device list") { $0.hardware.showsAudioDevices = false }
        case .shelf:
            add(0, "files: empty drop shelf") { $0.expandForDrop() }
            add(1, "drop three fixture files") { $0.shelf.setPreviewItems() }
            add(3, "clipboard; select first item + preview") {
                $0.shelfSubMode = .clipboard
                $0.clipboard.selectedItemID = $0.clipboard.visibleItems.first?.id
            }
            add(4.2, "select second clip + preview") { $0.clipboard.selectedItemID = $0.clipboard.visibleItems.dropFirst().first?.id }
            add(5.4, "select third clip + preview") { $0.clipboard.selectedItemID = $0.clipboard.visibleItems.dropFirst(2).first?.id }
        }
        return events
    }

    static func printTimeline(scene: ReadmeDemoScene, backdrop: Bool = true) {
        let presentation = scene == .viz ? "each style: ear 0.7s, media 3.3s"
            : scene == .media ? "collapsed until 1.50s; pinned after expansion" : "expanded throughout"
        let background = backdrop ? "backdrop above menu bar, below panel" : "desktop; no backdrop"
        print("\(scene.rawValue): \(scene.duration)s; \(presentation); \(background)")
        for event in timeline(scene: scene) {
            print(String(format: "%.2fs %@", event.time, event.label))
        }
        print(String(format: "%.2fs end", scene.duration))
    }

    static func run(scene: ReadmeDemoScene, model: AppState) {
        for event in timeline(scene: scene) {
            if event.time == 0 { event.apply(model) }
            else { runAfter(event.time) { event.apply(model) } }
        }
        runAfter(scene.duration + 1) { NSApp.terminate(nil) }
    }
}
