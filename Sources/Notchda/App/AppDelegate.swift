import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model: AppState
    private var readmeBackdrop: ReadmeDemoBackdrop?
    private var panelController: NotchPanelController?
    private var settingsWindow: SettingsWindowController?
    private var statusItemController: StatusItemController?
    private var animationDemoTimer: Timer?
    private var animationDemoStep = 0
    private var weatherToggle: ObservationLoop?

    override init() {
        let animationDemo = CommandLine.arguments.contains("--animation-demo")
        if let options = QASceneOptions.parse(CommandLine.arguments) {
            model = QAScene.makeModel(options)
        } else if let index = CommandLine.arguments.firstIndex(of: "--readme-demo"),
           let scene = ReadmeDemoScene(rawValue: CommandLine.arguments[index + 1]) {
            model = ReadmeDemo.makeModel(scene: scene)
        } else {
            let diagnostic = CommandLine.arguments.contains("--motion-audit") || animationDemo || CommandLine.arguments.contains("--performance-check")
            if diagnostic {
                model = ReadmeDemo.makeModel(scene: .media)
                model.isReadmeDemo = CommandLine.arguments.contains("--performance-check")
            } else {
                model = AppState()
            }
        }
        if CommandLine.arguments.contains("--performance-check") {
            model.acceptsPointerHover = false
        }
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NowPlayingService.isGUIProcess.withLock { $0 = true }
        NSApp.setActivationPolicy(.accessory)

        let panelController = NotchPanelController(model: model)
        let settingsWindow = SettingsWindowController(model: model)
        let statusItemController = CommandLine.arguments.contains("--motion-audit") ? nil : StatusItemController(
            model: model,
            settingsWindow: settingsWindow
        )

        model.onOpenSettings = { [weak settingsWindow] in
            settingsWindow?.present()
        }

        self.panelController = panelController
        self.settingsWindow = settingsWindow
        self.statusItemController = statusItemController
        panelController.show()

        if let options = QASceneOptions.parse(CommandLine.arguments) {
            readmeBackdrop = ReadmeDemoBackdrop(geometry: model.geometry, style: options.backdrop)
            QAScene.run(options)
        } else if let index = CommandLine.arguments.firstIndex(of: "--readme-demo"),
           let scene = ReadmeDemoScene(rawValue: CommandLine.arguments[index + 1]) {
            if !CommandLine.arguments.contains("--no-backdrop") {
                readmeBackdrop = ReadmeDemoBackdrop(geometry: model.geometry)
            }
            // Allow initial panel layout and the backdrop to reach the window server.
            runAfter(0.5) { [model] in
                for window in NSApp.windows where window.isVisible {
                    window.contentView?.layoutSubtreeIfNeeded()
                    window.displayIfNeeded()
                }
                NSApp.updateWindows()
                runAfter(0.1) {
                    print("READY")
                    fflush(stdout)
                    ReadmeDemo.run(scene: scene, model: model)
                }
            }
        } else if CommandLine.arguments.contains("--animation-demo") {
            model.acceptsPointerHover = false
            runAnimationDemo()
        } else if CommandLine.arguments.contains("--motion-audit") {
            MotionAudit.run(model: model)
        } else if CommandLine.arguments.contains("--performance-check") {
            PerformanceAudit.run(model: model)
        } else {
            model.clipboard.start()
            weatherToggle = Notchda.observe({ [settings = model.settings] in settings.weatherEnabled }) { [weak self] enabled in
                guard let weather = self?.model.weather else { return }
                enabled ? weather.start() : weather.stop()
            }
            model.calendar.start()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        animationDemoTimer?.invalidate()
        model.nowPlaying.stop()
        model.clipboard.stop()
        panelController?.shutdown()
    }

    private func runAnimationDemo() {
        if CommandLine.arguments.contains("--spaces") {
            // A stable synthetic track for inspecting native desktop transitions.
            // No playback, cursor warping, timer changes, or live media metadata.
            model.nowPlaying.setAnimationPreviewTrack(0)
            runAfter(120) { NSApp.terminate(nil) }
            return
        }
        let shouldLoopForever = CommandLine.arguments.contains("--loop")
        CGWarpMouseCursorPosition(CGPoint(x: 120, y: 520))
        model.nowPlaying.setAnimationPreviewPlaying(false)
        animationDemoStep = 0
        animationDemoTimer = Timer.scheduledTimer(withTimeInterval: 0.65, repeats: true) { [weak self] _ in
            // Scheduled on the main run loop.
            MainActor.assumeIsolated {
                guard let self else { return }
                let currentStep = self.animationDemoStep
                self.animationDemoStep += 1
                switch currentStep % 9 {
                case 0:
                    self.model.nowPlaying.setAnimationPreviewTrack(0)
                case 1:
                    self.model.setAnimationPreviewExpanded(true)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        CGWarpMouseCursorPosition(CGPoint(
                            x: self.model.geometry.screenFrame.midX + 50,
                            y: 130
                        ))
                    }
                case 2:
                    self.model.nowPlaying.setAnimationPreviewTrack(1, artworkAvailable: false)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                        self.model.nowPlaying.setAnimationPreviewTrack(1)
                    }
                case 3:
                    self.model.nowPlaying.setAnimationPreviewTrack(2)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                        self.model.nowPlaying.setAnimationPreviewTrack(0)
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                        self.model.nowPlaying.setAnimationPreviewTrack(1)
                    }
                case 4:
                    self.model.nowPlaying.setAnimationPreviewTransientAbsence()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) {
                        self.model.nowPlaying.setAnimationPreviewTrack(2)
                    }
                case 5:
                    CGWarpMouseCursorPosition(CGPoint(x: 120, y: 520))
                    self.model.setAnimationPreviewExpanded(false)
                case 6:
                    // Exercise collapsed timer & last-10-seconds emphasis
                    self.model.timer.start(duration: 9)
                case 7:
                    self.model.timer.cancel()
                    self.model.nowPlaying.setAnimationPreviewPlaying(false)
                default:
                    if !shouldLoopForever {
                        self.animationDemoTimer?.invalidate()
                        self.animationDemoTimer = nil
                        NSApp.terminate(nil)
                        return
                    }
                }
            }
        }
    }
}
