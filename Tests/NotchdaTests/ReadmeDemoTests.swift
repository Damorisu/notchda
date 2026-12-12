import AppKit
import CryptoKit
import Testing
@testable import Notchda

@Suite
struct ReadmeDemoTests {
    @Test func testBackdropArgumentsCanPrecedeOrFollowScene() {
        for backdrop in ["glass", "visual"] {
            #expect(ReadmeDemo.validArguments(["Notchda", "--glass-backdrop", backdrop, "--readme-demo", "media"]))
            #expect(ReadmeDemo.validArguments(["Notchda", "--readme-demo", "controls", "--glass-backdrop", backdrop, "--dry-timeline"]))
        }
        #expect(!ReadmeDemo.validArguments(["Notchda", "--readme-demo"]))
        #expect(!ReadmeDemo.validArguments(["Notchda", "--readme-demo", "media", "--glass-backdrop"]))
        #expect(!ReadmeDemo.validArguments(["Notchda", "--readme-demo", "media", "--glass-backdrop", "unknown"]))
    }

    @Test func interactionSceneExercisesFeedbackAndDial() {
        let model = ReadmeDemo.makeModel(scene: .interaction)
        let events = ReadmeDemo.timeline(scene: .interaction)
        for event in events {
            event.apply(model)
            if event.time == 0.5 { #expect(model.interactionPreview == .hovered) }
            if event.time == 1.5 { #expect(model.interactionPreview == .pressed) }
            if event.time == 5.5 {
                #expect(model.timer.isDraggingDial)
                #expect(model.timer.effectiveDialSeconds.truncatingRemainder(dividingBy: 60) == 0)
            }
        }
        #expect(!model.timer.isDraggingDial)
        #expect(model.timer.phase == .paused)
    }

    @Test func testInMemoryDefaultsRemainIsolated() {
        let first = ReadmeDemoDefaults()
        let second = ReadmeDemoDefaults()
        first.register(defaults: ["level": 0.15, "enabled": false])
        first.set(0.95, forKey: "level")
        first.set(true, forKey: "enabled")
        #expect(first.double(forKey: "level") == 0.95)
        #expect(first.bool(forKey: "enabled"))
        #expect(second.object(forKey: "level") == nil)
    }

    @Test func testPreviewShelfNeverOpensOrLoadsUserFiles() {
        let shelf = ShelfService(inMemoryOnly: true)
        #expect(shelf.items.isEmpty)
        shelf.setPreviewItems()
        #expect(shelf.items.count == 3)
        #expect(shelf.items.allSatisfy { $0.isPreview && $0.name.hasPrefix("Test File") })
        shelf.addURLs([URL(fileURLWithPath: "/etc/hosts")])
        #expect(shelf.items.count == 3)
        shelf.clearAll()
        #expect(shelf.items.isEmpty)
    }

    @Test func testInMemoryClipsDoNotPersistOrWritePasteboard() throws {
        let defaults = ReadmeDemoDefaults()
        let settings = AppSettings(defaults: defaults)
        settings.clipboardHistoryEnabled = true
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let initialCount = pasteboard.changeCount
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = ClipboardEncryptedStore(fileURL: file, keyProvider: {
            Issue.record("In-memory clips must not request an encryption key")
            return SymmetricKey(size: .bits256)
        })
        let clips = ClipboardService(settings: settings, pasteboard: pasteboard, store: store,
                                     observeSystemEvents: false, inMemoryOnly: true)
        #expect(clips.ingestClipboardCandidate(rawText: "테스트 클립 1"))
        clips.copyItemToClipboard(try #require(clips.items.first))
        clips.start()
        #expect(!clips.isPolling)
        #expect(pasteboard.changeCount == initialCount)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        clips.clearAll()
    }


    @Test func testScenesFitRecordingDurations() {
        let durations: [ReadmeDemoScene: Double] = [.media: 10, .volume: 8, .tabs: 7, .controls: 9, .shelf: 7, .calendar: 7, .devices: 7, .viz: 12, .interaction: 9]
        for scene in ReadmeDemoScene.allCases {
            let events = ReadmeDemo.timeline(scene: scene)
            #expect(scene.duration == durations[scene])
            #expect(events.first?.time == 0)
            #expect(events.allSatisfy { $0.time >= 0 && $0.time < scene.duration })
            #expect(zip(events, events.dropFirst()).allSatisfy { $0.time <= $1.time })
        }
    }

    @Test func testCalendarAndDevicesUseChangingFixtures() {
        let calendarModel = ReadmeDemo.makeModel(scene: .calendar)
        let calendarEvents = ReadmeDemo.timeline(scene: .calendar)
        #expect(calendarEvents.map(\.time) == [0, 1.5, 3, 4.5])
        for (index, event) in calendarEvents.enumerated() {
            event.apply(calendarModel)
            #expect(calendarModel.activeTab == .home)
            if index > 0 {
                #expect(calendarModel.calendar.selectedDateEvents.first?.title == "테스트 일정 \([2, 4, 6][index - 1])")
            }
        }
        let deviceModel = ReadmeDemo.makeModel(scene: .devices)
        let deviceEvents = ReadmeDemo.timeline(scene: .devices)
        #expect(deviceEvents.map(\.time) == [0, 1, 2.5, 4, 5.5])
        for (index, event) in deviceEvents.enumerated() {
            event.apply(deviceModel)
            if index == 1 { #expect(deviceModel.hardware.showsAudioDevices) }
            if index == 2 { #expect(deviceModel.hardware.audioState.deviceName == "Test Headphones") }
            if index == 3 { #expect(deviceModel.hardware.audioState.deviceName == "Test Speakers") }
        }
        #expect(!deviceModel.hardware.showsAudioDevices)
    }

    @Test func testVolumeHUDRefreshesThroughoutRecording() {
        let events = ReadmeDemo.timeline(scene: .volume).filter { $0.label.contains("volume HUD") }
        #expect(events.first?.time == 0)
        #expect((events.last?.time ?? 0) > 7.8)
        #expect(zip(events, events.dropFirst()).allSatisfy { $1.time - $0.time < 0.15 })
        let model = ReadmeDemo.makeModel(scene: .volume)
        let endpoints: [Double: Double] = [0: 0.2, 2.5: 0.9, 5: 0.2, 7.9: 0.2]
        for event in events {
            event.apply(model)
            if let expected = endpoints[event.time] {
                #expect(abs(Double(model.hardware.audioState.volume) - expected) < 0.001)
            }
            #expect(model.isVolumeHUDVisible)
        }
    }

    @Test func testMediaStartsCollapsedAndPinsAfterExpansion() {
        let model = ReadmeDemo.makeModel(scene: .media)
        #expect(model.presentation == .collapsed)
        let events = ReadmeDemo.timeline(scene: .media)
        #expect(events.map(\.time) == [0, 1.5, 4.5, 7])
        events[0].apply(model)
        #expect(model.presentation == .collapsed)
        events[1].apply(model)
        model.collapse()
        #expect(model.presentation == .expanded)
    }

    @Test func testTabsReturnHomeAtOnePointTwoSecondIntervals() {
        let events = ReadmeDemo.timeline(scene: .tabs).dropFirst()
        #expect(zip(events, [1.2, 2.4, 3.6]).allSatisfy { abs($0.time - $1) < 0.001 })
        #expect(events.map(\.label) == ["tab media", "tab shelf", "tab home"])
    }

    @Test func testShelfSelectsClipsAfterDroppingFiles() {
        let events = ReadmeDemo.timeline(scene: .shelf)
        #expect(events.map(\.time) == [0, 0, 1, 3, 4.2, 5.4])
        #expect(events.suffix(3).allSatisfy { $0.label.contains("preview") })
    }
    @Test func testPinnedScenesKeepFinalTabAndPreviewWithoutHover() {
        for scene in ReadmeDemoScene.allCases {
            let model = ReadmeDemo.makeModel()
            for event in ReadmeDemo.timeline(scene: scene) { event.apply(model) }
            model.hoverChanged(false)
            model.collapse()
            model.toggleExpanded()
            #expect(model.presentation == .expanded)
            if scene == .tabs { #expect(model.activeTab == .home) }
            if scene == .shelf {
                #expect(model.activeTab == .shelf)
                #expect(model.shelfSubMode == .clipboard)
                #expect(model.clipboard.selectedItem?.content == "테스트 클립 1")
            }
        }
    }
}
