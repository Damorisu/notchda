import AppKit
import AVFoundation
import CoreVideo
import CryptoKit
import Foundation
import SwiftUI

final class VisualAuditHardwareBackend: HardwareControlBackend {
    var onExternalChange: (() -> Void)?
    var display = DisplayBrightnessState(
        displayID: 1,
        displayName: "내장 Liquid Retina XDR",
        kind: .builtIn,
        brightness: 0.75,
        isSupported: true,
        statusNote: nil
    )
    var keyboard = KeyboardBacklightState(
        keyboardID: 1,
        isSupported: true,
        brightness: 0.50,
        isAutoBrightnessEnabled: true,
        statusNote: nil
    )
    var audio = AudioOutputState(
        deviceID: 1,
        deviceName: "MacBook Pro 스피커",
        isSupported: true,
        volume: 0.65,
        isMuted: false
    )

    func readDisplayState(preferredScreen: NSScreen?) -> DisplayBrightnessState { display }
    func setDisplayBrightness(_ value: Float, displayID: CGDirectDisplayID) -> Bool {
        display.brightness = value
        return true
    }
    func readKeyboardState() -> KeyboardBacklightState { keyboard }
    func setKeyboardBrightness(_ value: Float, keyboardID: UInt64) -> Bool {
        keyboard.brightness = value
        return true
    }
    var devices = [
        AudioOutputDevice(id: 1, name: "Test Speakers", kind: .builtIn),
        AudioOutputDevice(id: 2, name: "Test Headphones", kind: .headphones),
        AudioOutputDevice(id: 3, name: "Test Bluetooth", kind: .bluetooth)
    ]
    var rejectsDeviceSelection = false
    func readAudioDevices() -> [AudioOutputDevice] { devices }
    func selectAudioDevice(_ id: UInt32) -> Bool {
        guard !rejectsDeviceSelection, let device = devices.first(where: { $0.id == id }) else { return false }
        audio.deviceID = id
        audio.deviceName = device.name
        audio.transportKind = device.kind
        onExternalChange?()
        return true
    }
    func readAudioState() -> AudioOutputState { audio }
    func setAudioVolume(_ value: Float) -> Bool {
        audio.volume = value
        return true
    }
    func setAudioMuted(_ muted: Bool) -> Bool {
        audio.isMuted = muted
        return true
    }
}

enum VisualAudit {
    @MainActor
    static func run(outputDirectoryPath: String) -> Int32 {
        let outputURL = URL(fileURLWithPath: outputDirectoryPath, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: outputURL, withIntermediateDirectories: true)
        } catch {
            fputs("Failed to create output directory: \(error)\n", stderr)
            return 1
        }

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        let defaults = ReadmeDemoDefaults()
        let settings = AppSettings(defaults: defaults)
        settings.reduceMotion = false
        settings.clipboardHistoryEnabled = true
        settings.clipboardHistoryPaused = false

        let nowPlaying = NowPlayingService(autoStart: false)
        let timer = TimerService(
            defaults: defaults,
            persistenceKey: "visual.audit.timer",
            soundEffectRunner: {},
            observeWorkspaceWake: false
        )
        let clipboardDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("NotchdaVisualAudit-\(UUID().uuidString)", isDirectory: true)
        let store = ClipboardEncryptedStore(
            fileURL: clipboardDir.appendingPathComponent("clipboard.enc"),
            keyProvider: { SymmetricKey(data: Data(repeating: 0x5A, count: 32)) }
        )
        let clipboard = ClipboardService(
            settings: settings,
            store: store,
            observeSystemEvents: false
        )

        let hardwareBackend = VisualAuditHardwareBackend()
        let hardware = HardwareControlService(backend: hardwareBackend, observeSystemNotifications: false)
        hardware.start()

        let auditCalendar: Calendar = {
            var cal = Calendar(identifier: .gregorian)
            cal.locale = Locale(identifier: "ko_KR")
            cal.firstWeekday = 1
            return cal
        }()
        let auditToday = auditCalendar.date(from: DateComponents(year: 2026, month: 10, day: 21, hour: 13, minute: 30)) ?? Date()
        let dayStart = auditCalendar.startOfDay(for: auditToday)
        let prevDay = auditCalendar.date(byAdding: .day, value: -1, to: dayStart) ?? dayStart
        let nextDay = auditCalendar.date(byAdding: .day, value: 2, to: dayStart) ?? dayStart
        let auditEvents: [CalendarEventItem] = [
            CalendarEventItem(
                id: "ev-1",
                title: "테스트 일정 1",
                startDate: dayStart.addingTimeInterval(14 * 3600),
                endDate: dayStart.addingTimeInterval(15 * 3600),
                isAllDay: false,
                calendarColor: NSColor(calibratedRed: 0.32, green: 0.68, blue: 0.98, alpha: 1),
                calendarTitle: "업무",
                location: "스튜디오 A"
            ),
            CalendarEventItem(
                id: "ev-2",
                title: "테스트 일정 2",
                startDate: dayStart.addingTimeInterval(16.5 * 3600),
                endDate: dayStart.addingTimeInterval(17.5 * 3600),
                isAllDay: false,
                calendarColor: NSColor(calibratedRed: 0.34, green: 0.86, blue: 0.56, alpha: 1),
                calendarTitle: "개발"
            ),
            CalendarEventItem(
                id: "ev-2b",
                title: "테스트 일정 3",
                startDate: dayStart.addingTimeInterval(18 * 3600),
                endDate: dayStart.addingTimeInterval(19 * 3600),
                isAllDay: false,
                calendarColor: NSColor(calibratedRed: 0.96, green: 0.62, blue: 0.28, alpha: 1),
                calendarTitle: "릴리스"
            ),
            CalendarEventItem(
                id: "ev-3",
                title: "테스트 일정 4",
                startDate: prevDay.addingTimeInterval(10 * 3600),
                endDate: prevDay.addingTimeInterval(11 * 3600),
                isAllDay: false,
                calendarColor: NSColor(calibratedRed: 0.96, green: 0.62, blue: 0.28, alpha: 1),
                calendarTitle: "업무"
            ),
            CalendarEventItem(
                id: "ev-4",
                title: "테스트 일정 5",
                startDate: nextDay.addingTimeInterval(15 * 3600),
                endDate: nextDay.addingTimeInterval(16 * 3600),
                isAllDay: false,
                calendarColor: NSColor(calibratedRed: 0.94, green: 0.38, blue: 0.48, alpha: 1),
                calendarTitle: "릴리스"
            )
        ]
        let calendar = CalendarService(
            calendarProvider: { auditCalendar },
            nowProvider: { auditToday },
            customEventFetcher: { _, _ in
                auditEvents
            }
        )
        calendar.start()

        var auditDesktopActive = false
        var model = AppState(
            settings: settings,
            nowPlaying: nowPlaying,
            calendar: calendar,
            weather: WeatherService(fixedSnapshot: WeatherSnapshot(
                temperature: 22,
                conditionSymbol: "sun.max.fill",
                conditionText: "맑음",
                highTemperature: 26,
                lowTemperature: 17,
                locationName: "서울",
                conditionTint: Color(red: 1.0, green: 0.72, blue: 0.18)
            )),
            shelf: ShelfService(inMemoryOnly: true),
            timer: timer,
            hardware: hardware,
            clipboard: clipboard,
            desktopContextProvider: { _ in auditDesktopActive }
        )
        model.acceptsPointerHover = false

        // 14-inch MacBook Pro notch; the notchless captures at the end swap it.
        let geometry = NotchGeometry(
            screenFrame: NSRect(x: 0, y: 0, width: 1512, height: 982),
            hasPhysicalNotch: true,
            physicalNotchWidth: 192,
            physicalNotchHeight: 34
        )
        let notchlessGeometry = NotchGeometry(
            screenFrame: NSRect(x: 0, y: 0, width: 1920, height: 1080),
            hasPhysicalNotch: false,
            physicalNotchWidth: 0,
            physicalNotchHeight: 0
        )
        model.geometry = geometry
        model.volumeHUDDuration = 0.6

        // Populate deterministic clipboard items
        _ = clipboard.ingestClipboardCandidate(
            rawText: "테스트 클립 1",
            sourceBundleID: "com.apple.Safari",
            sourceAppName: "Safari"
        )
        _ = clipboard.ingestClipboardCandidate(
            rawText: "테스트 클립 2",
            sourceBundleID: "com.apple.Terminal",
            sourceAppName: "Terminal"
        )

        // Populate deterministic shelf items
        let readmeURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("README.md")
        let packageURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Package.swift")
        model.shelf.addURLs([readmeURL, packageURL])

        let windowSize = NSSize(width: 560, height: 360)
        let hostWindow = NSWindow(
            contentRect: NSRect(origin: NSPoint(x: 100, y: 100), size: windowSize),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        hostWindow.isReleasedWhenClosed = false
        hostWindow.backgroundColor = NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.12, alpha: 1.0)
        hostWindow.isOpaque = true

        let canvasContainer = AuditCanvasContainerView(frame: NSRect(origin: .zero, size: windowSize))
        hostWindow.contentView = canvasContainer
        hostWindow.orderFrontRegardless()

        func renderCurrentState(
            fileName: String,
            horizontalOffset: CGFloat = 0,
            settleSeconds: TimeInterval = 0.25
        ) {
            let panelFrame = model.geometry.panelFrame(
                for: model.presentation,
                activity: model.collapsedActivity,
                activeTab: model.activeTab
            )
            canvasContainer.geometry = model.geometry
            canvasContainer.updateHostedView(
                rootView: IslandRootView(model: model),
                panelSize: model.geometry.size(for: model.presentation, activity: model.collapsedActivity, activeTab: model.activeTab),
                horizontalOffset: horizontalOffset,
                topOffset: model.geometry.screenFrame.maxY - panelFrame.maxY
            )
            pumpRunLoop(for: settleSeconds)
            canvasContainer.layoutSubtreeIfNeeded()
            canvasContainer.displayIfNeeded()

            guard let rep = canvasContainer.renderBitmap() else {
                return
            }
            if let pngData = rep.representation(using: .png, properties: [:]) {
                try? pngData.write(to: outputURL.appendingPathComponent(fileName))
            }
        }

        model.setAnimationPreviewExpanded(true)
        model.activeTab = .home
        for bright in [false, true] {
            canvasContainer.brightBackground = bright
            for palette in HomePalette.allCases {
                model.auditHomePalette = palette
                for rain in [false, true] {
                    model.auditHomeRain = rain
                    let stem = "background_home_\(palette.rawValue)_\(rain ? "rain" : "clear")_\(bright ? "bright" : "dark")"
                    renderCurrentState(fileName: "\(stem).png", settleSeconds: 1.3)
                    model.auditBackgroundOnly = true
                    renderCurrentState(fileName: "\(stem)_underlay.png", settleSeconds: 0.1)
                    model.auditBackgroundOnly = false
                }
            }
        }
        model.auditHomePalette = nil
        model.auditHomeRain = nil
        model.activeTab = .shelf
        model.shelfSubMode = .files
        renderCurrentState(fileName: "background_files_bright.png", settleSeconds: 0.4)
        model.auditDropTargeted = true
        renderCurrentState(fileName: "background_drop_bright.png", settleSeconds: 0.4)
        model.auditDropTargeted = false
        model.shelfSubMode = .clipboard
        renderCurrentState(fileName: "background_clipboard_bright.png", settleSeconds: 0.4)
        canvasContainer.brightBackground = false

        // 1. Expanded Home: calendar/timer beside filled Control Center surfaces.
        model.setAnimationPreviewExpanded(true)
        model.activeTab = .home
        timer.cancel()
        renderCurrentState(fileName: "01_home.png", settleSeconds: 0.20)
        model.interactionPreview = .hovered
        renderCurrentState(fileName: "01c_home_hover.png", settleSeconds: 0.15)
        model.interactionPreview = .pressed
        renderCurrentState(fileName: "01d_home_pressed.png", settleSeconds: 0.15)
        model.interactionPreview = .none
        timer.beginDialInteraction(initialAngleRadians: 0)
        timer.updateDialInteraction(currentAngleRadians: .pi / 3, stepMode: .fastOneMinute)
        renderCurrentState(fileName: "01e_home_dial_drag.png", settleSeconds: 0.15)
        timer.endDialInteraction(commit: false)
        hardwareBackend.audio.volume = 0.5
        hardwareBackend.display.brightness = 0.5
        hardware.refreshFromSystem()
        renderCurrentState(fileName: "01b_home_fill_boundary.png", settleSeconds: 0.20)

        // 2. Expanded Home - Timer center editing
        timer.beginTimeTextEditing()
        renderCurrentState(fileName: "02_home_timer_editing.png", settleSeconds: 0.12)
        timer.cancelTimeTextEditing()
        model.setAnimationPreviewExpanded(true)

        // 2b. Running timer controls
        timer.start()
        renderCurrentState(fileName: "02b_home_timer_running.png", settleSeconds: 0.12)

        hardwareBackend.audio.isMuted = true
        hardwareBackend.display.brightness = 0.375
        hardwareBackend.keyboard.brightness = 0
        hardware.refreshFromSystem()
        settings.reduceMotion = true
        renderCurrentState(fileName: "03_home_muted_reduced_motion.png", settleSeconds: 0.20)
        settings.reduceMotion = false
        hardwareBackend.audio.isMuted = false
        hardwareBackend.display.brightness = 0.75
        hardwareBackend.keyboard.brightness = 0.50
        hardware.refreshFromSystem()

        // 3. Expanded Media - Bright album cover
        model.activeTab = .media
        let brightTrack = makeAuditTrack(
            id: "audit-bright",
            title: "Test Track 01",
            artist: "Test Artist",
            sourceName: "Apple Music",
            bundleID: "com.apple.Music",
            contentKind: .music,
            accent: MediaAccent(red: 0.96, green: 0.88, blue: 0.72),
            coverPrimary: NSColor(calibratedRed: 0.97, green: 0.95, blue: 0.90, alpha: 1),
            coverSecondary: NSColor(calibratedRed: 0.95, green: 0.65, blue: 0.32, alpha: 1)
        )
        nowPlaying.applySnapshotForTesting(brightTrack)
        renderCurrentState(fileName: "04_media_bright_cover.png", settleSeconds: 0.32)

        // 4b. Capture the empty timer ear, then restore the timer and show the volume HUD.
        timer.cancel()
        renderCurrentState(fileName: "04b_media_no_timer.png", settleSeconds: 0.12)
        timer.start()
        model.stepVolumeFromScroll(by: 1)
        renderCurrentState(fileName: "04c_media_volume_hud.png", settleSeconds: 0.3)
        timer.cancel()
        pumpRunLoop(for: model.volumeHUDDuration)

        // 5. Expanded Media - Dark / vivid album cover
        let darkTrack = makeAuditTrack(
            id: "audit-dark",
            title: "Test Track 02",
            artist: "Test Artist",
            sourceName: "YouTube Music",
            bundleID: MediaSourceIconResolver.youTubeMusicBundleIdentifier,
            contentKind: .music,
            accent: MediaAccent(red: 0.34, green: 0.56, blue: 0.98),
            coverPrimary: NSColor(calibratedRed: 0.06, green: 0.08, blue: 0.16, alpha: 1),
            coverSecondary: NSColor(calibratedRed: 0.28, green: 0.52, blue: 0.96, alpha: 1)
        )
        nowPlaying.applySnapshotForTesting(darkTrack)
        renderCurrentState(fileName: "05a_media_transition_early.png", settleSeconds: 0.16)
        renderCurrentState(fileName: "05b_media_transition_middle.png", settleSeconds: 0.24)
        renderCurrentState(fileName: "05c_media_transition_late.png", settleSeconds: 0.24)
        renderCurrentState(fileName: "05_media_dark_cover.png", settleSeconds: 0.30)

        // 6. Expanded Media - Non-music (video / lecture)
        let videoTrack = makeAuditTrack(
            id: "audit-video",
            title: "Test Track 03",
            artist: "Test Artist",
            sourceName: "Safari",
            bundleID: "com.apple.Safari",
            contentKind: .video,
            accent: MediaAccent(red: 0.42, green: 0.78, blue: 0.96),
            coverPrimary: NSColor(calibratedRed: 0.10, green: 0.18, blue: 0.28, alpha: 1),
            coverSecondary: NSColor(calibratedRed: 0.22, green: 0.62, blue: 0.88, alpha: 1)
        )
        nowPlaying.applySnapshotForTesting(videoTrack)
        renderCurrentState(fileName: "06_media_non_music.png", settleSeconds: 0.15)

        // 7. Collapsed Non-music notch (no wings)
        model.setAnimationPreviewExpanded(false)
        renderCurrentState(fileName: "11_collapsed_non_music_notch.png", settleSeconds: 0.20)
        renderCurrentState(fileName: "13_spaces_idle_shifted.png", horizontalOffset: 180, settleSeconds: 0.20)

        // 8. Collapsed Music notch (wings visible)
        nowPlaying.applySnapshotForTesting(darkTrack)
        model.recomputeCollapsedActivity()
        renderCurrentState(fileName: "10_collapsed_music_notch.png", settleSeconds: 0.20)
        auditDesktopActive = true
        model.refreshDesktopContext()
        renderCurrentState(fileName: "14_desktop_music_hidden.png", settleSeconds: 0.20)
        renderCurrentState(fileName: "15_desktop_music_shifted.png", horizontalOffset: 180, settleSeconds: 0.20)
        auditDesktopActive = false
        model.refreshDesktopContext()
        renderCurrentState(fileName: "16_app_music_restored.png", settleSeconds: 0.20)

        // 9. Expanded Media - Empty state
        model.setAnimationPreviewExpanded(true)
        model.activeTab = .media
        nowPlaying.applySnapshotForTesting(nil)
        renderCurrentState(fileName: "07_media_empty.png", settleSeconds: 0.15)

        // 10. Expanded Shelf - Files
        model.activeTab = .shelf
        model.shelfSubMode = .files
        renderCurrentState(fileName: "08_shelf_files.png", settleSeconds: 0.12)

        // 11. Expanded Shelf - Clipboard
        model.shelfSubMode = .clipboard
        renderCurrentState(fileName: "09_shelf_clipboard.png", settleSeconds: 0.12)

        // 12. Displays without a notch: the ears use a 30 pt band.
        canvasContainer.brightBackground = true
        for tab in IslandExpandedTab.allCases {
            model.activeTab = tab
            model.shelfSubMode = .clipboard
            for mode in ["contrast", "opaque", "motion", "hover", "pressed"] {
                canvasContainer.increasedContrast = mode == "contrast"
                canvasContainer.reducedTransparency = mode == "opaque"
                canvasContainer.reducedMotion = mode == "motion"
                model.interactionPreview = mode == "hover" ? .hovered : mode == "pressed" ? .pressed : .none
                renderCurrentState(fileName: "quality_\(tab.symbolName)_\(mode).png", settleSeconds: 0.12)
            }
        }
        model.interactionPreview = .none
        canvasContainer.increasedContrast = false
        canvasContainer.reducedTransparency = false
        canvasContainer.reducedMotion = false
        canvasContainer.brightBackground = false
        model.geometry = notchlessGeometry
        model.activeTab = .home
        renderCurrentState(fileName: "20_notchless_home.png", settleSeconds: 0.20)
        model.activeTab = .media
        nowPlaying.applySnapshotForTesting(darkTrack)
        renderCurrentState(fileName: "21_notchless_media.png", settleSeconds: 0.32)
        model.activeTab = .shelf
        model.shelfSubMode = .files
        renderCurrentState(fileName: "22_notchless_shelf_files.png", settleSeconds: 0.12)
        model.geometry = geometry
        nowPlaying.applySnapshotForTesting(nil)

        // 13. Record 6-second 30fps MP4 motion video + frame-pacing telemetry
        let videoURL = outputURL.appendingPathComponent("panel_motion.mp4")
        let telemetryURL = outputURL.appendingPathComponent("frame_telemetry.json")
        recordMotionVideoAndTelemetry(
            canvasContainer: canvasContainer,
            model: model,
            geometry: geometry,
            nowPlaying: nowPlaying,
            darkTrack: darkTrack,
            brightTrack: brightTrack,
            videoURL: videoURL,
            telemetryURL: telemetryURL
        )

        // Render the actual README event states with isolated demo fixtures.
        canvasContainer.showsMenuBar = false
        hostWindow.setContentSize(NSSize(width: 800, height: 360))
        for scene in [ReadmeDemoScene.volume, .tabs, .controls, .calendar, .shelf, .viz, .devices] {
            model = ReadmeDemo.makeModel(scene: scene)
            model.geometry = geometry
            for (index, event) in ReadmeDemo.timeline(scene: scene).enumerated() {
                event.apply(model)
                if scene == .volume && index % 10 != 1 { continue }
                renderCurrentState(
                    fileName: String(format: "readme_%@_%05.2f.png", scene.rawValue, event.time),
                    settleSeconds: 0.20
                )
            }
        }

        // Render native graph layers directly: ImageRenderer cannot evaluate
        // asynchronous NSViewRepresentable snapshots in a fresh display list.
        for style in AudioVisualizationStyle.allCases {
            let graph = WaveformLayerView(frame: CGRect(x: 0, y: 0, width: 160, height: 40))
            graph.configure(playing: true, visible: true, count: 14, color: .cyan, glow: 5,
                            reduceMotion: true, style: style, seed: 17, palette: .fallback)
            graph.layoutSubtreeIfNeeded()
            if let context = CGContext(data: nil, width: 640, height: 160, bitsPerComponent: 8,
                                       bytesPerRow: 2560, space: CGColorSpaceCreateDeviceRGB(),
                                       bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                context.scaleBy(x: 4, y: 4)
                context.setFillColor(NSColor(srgbRed: 0.08, green: 0.13, blue: 0.24, alpha: 1).cgColor)
                context.fill(graph.bounds)
                graph.layer?.render(in: context)
                if let image = context.makeImage(),
                   let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) {
                    try? data.write(to: outputURL.appendingPathComponent("graph_\(style.rawValue).png"))
                }
            }
            graph.stop()
        }

        hostWindow.close()
        try? FileManager.default.removeItem(at: clipboardDir)
        print("VISUAL-AUDIT COMPLETED: \(outputURL.path)")
        return 0
    }

    @MainActor
    private static func recordMotionVideoAndTelemetry(
        canvasContainer: AuditCanvasContainerView,
        model: AppState,
        geometry: NotchGeometry,
        nowPlaying: NowPlayingService,
        darkTrack: NowPlayingTrack,
        brightTrack: NowPlayingTrack,
        videoURL: URL,
        telemetryURL: URL
    ) {
        try? FileManager.default.removeItem(at: videoURL)
        let width = Int(canvasContainer.bounds.width)
        let height = Int(canvasContainer.bounds.height)
        let fps = 30
        let totalFrames = fps * 6
        let dt = 1.0 / Double(fps)

        model.setAnimationPreviewExpanded(true)
        model.activeTab = .media
        nowPlaying.applySnapshotForTesting(darkTrack)
        canvasContainer.geometry = geometry

        let initialSize = geometry.size(
            for: model.presentation,
            activity: model.collapsedActivity,
            activeTab: model.activeTab
        )
        let initialFrame = NSRect(origin: .zero, size: initialSize)
        var springAnimator = PanelFrameSpringAnimator(initialFrame: initialFrame)
        let telemetry = FramePacingTelemetry()
        telemetry.reset()

        var writer: AVAssetWriter?
        var writerInput: AVAssetWriterInput?
        var adaptor: AVAssetWriterInputPixelBufferAdaptor?

        if let w = try? AVAssetWriter(outputURL: videoURL, fileType: .mp4) {
            let outputSettings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: width,
                AVVideoHeightKey: height
            ]
            let input = AVAssetWriterInput(mediaType: .video, outputSettings: outputSettings)
            input.expectsMediaDataInRealTime = false
            let sourcePixelBufferAttributes: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32ARGB),
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height
            ]
            let pixelAdaptor = AVAssetWriterInputPixelBufferAdaptor(
                assetWriterInput: input,
                sourcePixelBufferAttributes: sourcePixelBufferAttributes
            )
            if w.canAdd(input) {
                w.add(input)
                w.startWriting()
                w.startSession(atSourceTime: .zero)
                writer = w
                writerInput = input
                adaptor = pixelAdaptor
            }
        }

        for frameIdx in 0..<totalFrames {
            if frameIdx == Int(1.6 * Double(fps)) {
                nowPlaying.applySnapshotForTesting(brightTrack)
            } else if frameIdx == Int(3.0 * Double(fps)) {
                model.activeTab = .home
                let nextSize = geometry.size(for: model.presentation, activity: model.collapsedActivity, activeTab: model.activeTab)
                springAnimator.retarget(to: NSRect(origin: .zero, size: nextSize), targetExpanded: true)
            } else if frameIdx == Int(3.8 * Double(fps)) {
                model.activeTab = .shelf
                model.shelfSubMode = .files
                let nextSize = geometry.size(for: model.presentation, activity: model.collapsedActivity, activeTab: model.activeTab)
                springAnimator.retarget(to: NSRect(origin: .zero, size: nextSize), targetExpanded: true)
            } else if frameIdx == Int(4.5 * Double(fps)) {
                model.activeTab = .home
                let nextSize = geometry.size(for: model.presentation, activity: model.collapsedActivity, activeTab: model.activeTab)
                springAnimator.retarget(to: NSRect(origin: .zero, size: nextSize), targetExpanded: true)
            } else if frameIdx == Int(5.1 * Double(fps)) {
                model.setAnimationPreviewExpanded(false)
                let nextSize = geometry.size(for: model.presentation, activity: model.collapsedActivity, activeTab: model.activeTab)
                springAnimator.retarget(to: NSRect(origin: .zero, size: nextSize), targetExpanded: false)
            } else if frameIdx == Int(5.5 * Double(fps)) {
                model.setAnimationPreviewExpanded(true)
                model.activeTab = .media
                let nextSize = geometry.size(for: model.presentation, activity: model.collapsedActivity, activeTab: model.activeTab)
                springAnimator.retarget(to: NSRect(origin: .zero, size: nextSize), targetExpanded: true)
            }

            let steppedRect = springAnimator.step(dt: dt)
            canvasContainer.updateHostedView(
                rootView: IslandRootView(model: model),
                panelSize: steppedRect.size
            )
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(dt * 0.5))
            canvasContainer.layoutSubtreeIfNeeded()
            canvasContainer.displayIfNeeded()

            // Real elapsed time per rendered frame, not an assumed 60 fps.
            telemetry.recordFrame(timestamp: CACurrentMediaTime())

            if let input = writerInput,
               let pixelAdaptor = adaptor,
               input.isReadyForMoreMediaData,
               let rep = canvasContainer.renderBitmap() {
                if let cgImage = rep.cgImage,
                   let pixelBuffer = makePixelBuffer(from: cgImage, width: width, height: height) {
                    let presentationTime = CMTime(value: CMTimeValue(frameIdx), timescale: CMTimeScale(fps))
                    pixelAdaptor.append(pixelBuffer, withPresentationTime: presentationTime)
                }
            }
        }

        if let input = writerInput, let w = writer {
            input.markAsFinished()
            let sema = DispatchSemaphore(value: 0)
            w.finishWriting {
                sema.signal()
            }
            _ = sema.wait(timeout: .now() + 5.0)
        }

        // Frame-pacing metrics
        let summary = telemetry.summary()
        let report: [String: Any] = [
            "sampleCount": summary.sampleCount,
            "meanIntervalMs": (summary.meanIntervalMs * 100).rounded() / 100,
            "meanFPS": (summary.meanFPS * 10).rounded() / 10,
            "p95IntervalMs": (summary.p95IntervalMs * 100).rounded() / 100,
            "longFrameCount": summary.longFrameCount
        ]
        if let jsonData = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]) {
            try? jsonData.write(to: telemetryURL)
        }
    }

    private static func makePixelBuffer(from cgImage: CGImage, width: Int, height: Int) -> CVPixelBuffer? {
        var pxBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32ARGB,
            [
                kCVPixelBufferCGImageCompatibilityKey: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey: true
            ] as CFDictionary,
            &pxBuffer
        )
        guard status == kCVReturnSuccess, let buffer = pxBuffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let baseAddress = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: baseAddress,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue
        ) else {
            return nil
        }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        return buffer
    }

    private static func pumpRunLoop(for duration: TimeInterval) {
        let end = Date().addingTimeInterval(duration)
        while Date() < end {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(1.0 / 60.0))
        }
    }

    private static func makeAuditTrack(
        id: String,
        title: String,
        artist: String,
        sourceName: String,
        bundleID: String,
        contentKind: MediaContentKind,
        accent: MediaAccent,
        coverPrimary: NSColor,
        coverSecondary: NSColor
    ) -> NowPlayingTrack {
        let size = NSSize(width: 240, height: 240)
        let image = NSImage(size: size)
        image.lockFocus()
        let gradient = NSGradient(starting: coverPrimary, ending: coverSecondary)
        gradient?.draw(in: NSRect(origin: .zero, size: size), angle: 38)
        NSColor.black.withAlphaComponent(0.18).setFill()
        NSBezierPath(ovalIn: NSRect(x: 34, y: 34, width: 172, height: 172)).fill()
        NSColor.white.withAlphaComponent(0.18).setStroke()
        let ring1 = NSBezierPath(ovalIn: NSRect(x: 52, y: 52, width: 136, height: 136))
        ring1.lineWidth = 2.0
        ring1.stroke()
        let ring2 = NSBezierPath(ovalIn: NSRect(x: 74, y: 74, width: 92, height: 92))
        ring2.lineWidth = 1.5
        ring2.stroke()
        coverSecondary.blended(withFraction: 0.35, of: .white)?.setFill()
        NSBezierPath(ovalIn: NSRect(x: 96, y: 96, width: 48, height: 48)).fill()
        NSColor.black.withAlphaComponent(0.65).setFill()
        NSBezierPath(ovalIn: NSRect(x: 114, y: 114, width: 12, height: 12)).fill()
        image.unlockFocus()

        return NowPlayingTrack(
            transitionIdentifier: id,
            logicalIdentifier: id,
            artworkIdentifier: "\(id)-art",
            title: title,
            artist: artist,
            album: "Test Album",
            bundleIdentifier: bundleID,
            parentBundleIdentifier: "",
            sourceName: sourceName,
            contentKind: contentKind,
            rawMediaType: contentKind == .music ? "kMRMediaRemoteMediaTypeMusic" : "kMRMediaRemoteNowPlayingInfoTypeVideo",
            rawIsMusicApp: contentKind == .music,
            supportsFastForward15Seconds: true,
            supportsRewind15Seconds: true,
            isPlaying: true,
            duration: 215,
            elapsedTime: 68,
            timestamp: Date(),
            playbackRate: 1.0,
            artworkData: nil,
            artwork: image,
            artworkIsInherited: false,
            accent: accent
        )
    }
}

private final class AuditCanvasContainerView: NSView {
    private var hostingView: NSHostingView<IslandRootView>?
    var geometry: NotchGeometry = .fallback {
        didSet { if geometry != oldValue { needsDisplay = true } }
    }

    var showsMenuBar = true
    var brightBackground = false
    var reducedTransparency = false
    var increasedContrast = false
    var reducedMotion = false

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let topColor = NSColor(calibratedRed: 0.11, green: 0.13, blue: 0.18, alpha: 1.0)
        let bottomColor = NSColor(calibratedRed: 0.06, green: 0.07, blue: 0.10, alpha: 1.0)
        NSGradient(starting: topColor, ending: bottomColor)?.draw(in: bounds, angle: 90)

        let menuBarHeight = geometry.hasPhysicalNotch ? geometry.physicalNotchHeight : 24
        if showsMenuBar {
            NSColor.white.withAlphaComponent(0.06).setFill()
            NSRect(x: 0, y: 0, width: bounds.width, height: menuBarHeight).fill()
        }

        // The physical camera stays fixed when a Space moves the app's window snapshot.
        guard geometry.hasPhysicalNotch else { return }
        let hardwareFrame = CGRect(
            x: bounds.midX - geometry.physicalNotchWidth / 2,
            y: 0,
            width: geometry.physicalNotchWidth,
            height: geometry.physicalNotchHeight
        )
        if let context = NSGraphicsContext.current?.cgContext {
            context.setFillColor(NSColor.black.cgColor)
            context.addPath(IslandShape(hasPhysicalNotch: true, expansion: 0).path(in: hardwareFrame).cgPath)
            context.fillPath()
        }
    }

    /// Render SwiftUI directly so masks survive both still and video audits.
    func renderBitmap() -> NSBitmapImageRep? {
        guard let hostingView else { return nil }
        let size = bounds.size
        let panelFrame = hostingView.frame
        let menuHeight = geometry.hasPhysicalNotch ? geometry.physicalNotchHeight : 24
        let content = ZStack(alignment: .topLeading) {
            LinearGradient(
                colors: brightBackground ? [.white, .white] : [Color(red: 0.11, green: 0.13, blue: 0.18), Color(red: 0.06, green: 0.07, blue: 0.10)],
                startPoint: .top, endPoint: .bottom
            )
            if showsMenuBar {
                Color.white.opacity(0.06).frame(height: menuHeight)
            }
            if geometry.hasPhysicalNotch {
                IslandShape(hasPhysicalNotch: true, expansion: 0)
                    .fill(.black)
                    .frame(width: geometry.physicalNotchWidth, height: geometry.physicalNotchHeight)
                    .offset(x: (size.width - geometry.physicalNotchWidth) / 2)
            }
            hostingView.rootView
                .frame(width: panelFrame.width, height: panelFrame.height)
                .offset(x: panelFrame.minX, y: panelFrame.minY)
        }
        .frame(width: size.width, height: size.height)
        .environment(\.colorScheme, .dark)
        .environment(\.auditImageRendering, true)
        .environment(\.islandAuditAccessibility, IslandAuditAccessibility(reduceTransparency: reducedTransparency, reduceMotion: reducedMotion, increasedContrast: increasedContrast))
        let renderer = ImageRenderer(content: content)
        renderer.scale = window?.backingScaleFactor ?? 2
        guard let image = renderer.cgImage else { return nil }
        return NSBitmapImageRep(cgImage: image)
    }

    func updateHostedView(
        rootView: IslandRootView,
        panelSize: NSSize,
        horizontalOffset: CGFloat = 0,
        topOffset: CGFloat = 0
    ) {
        let originX = ((bounds.width - panelSize.width) * 0.5).rounded() + horizontalOffset
        let frame = NSRect(x: originX, y: topOffset, width: panelSize.width, height: panelSize.height)
        if let hostingView {
            hostingView.rootView = rootView
            hostingView.frame = frame
        } else {
            let hv = NSHostingView(rootView: rootView)
            hv.frame = frame
            addSubview(hv)
            hostingView = hv
        }
    }
}

private struct AuditImageRenderingKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var auditImageRendering: Bool {
        get { self[AuditImageRenderingKey.self] }
        set { self[AuditImageRenderingKey.self] = newValue }
    }
}

/// AppKit surfaces are rasterized separately; SwiftUI retains its mask display list.
struct AuditNativeSnapshot<Content: View>: View {
    let content: Content
    @State private var image: NSImage?

    var body: some View {
        GeometryReader { proxy in
            Group {
                if let image {
                    Image(nsImage: image).resizable()
                }
            }
            .task(id: proxy.size) {
                // Creating another hosting graph during a body update is reentrant.
                await Task.yield()
                image = snapshot(size: proxy.size)
            }
        }
    }

    private func snapshot(size: CGSize) -> NSImage? {
        guard size.width > 0, size.height > 0 else { return nil }
        let host = NSHostingView(rootView: content)
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
        host.cacheDisplay(in: host.bounds, to: rep)
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        return image
    }
}
