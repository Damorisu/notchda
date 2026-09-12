import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model: AppState
    private var panelController: NotchPanelController?
    private var settingsWindow: SettingsWindowController?
    private var statusItemController: StatusItemController?
    private var animationDemoTimer: Timer?

    override init() {
        let animationDemo = CommandLine.arguments.contains("--animation-demo")
        let nowPlaying = NowPlayingService(autoStart: !animationDemo)
        model = AppState(nowPlaying: nowPlaying)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let panelController = NotchPanelController(model: model)
        let settingsWindow = SettingsWindowController(model: model)
        let statusItemController = StatusItemController(model: model, settingsWindow: settingsWindow)

        self.panelController = panelController
        self.settingsWindow = settingsWindow
        self.statusItemController = statusItemController
        panelController.show()

        if CommandLine.arguments.contains("--animation-demo") {
            model.acceptsPointerHover = false
            runAnimationDemo()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        animationDemoTimer?.invalidate()
        model.nowPlaying.stop()
    }

    private func runAnimationDemo() {
        CGWarpMouseCursorPosition(CGPoint(x: 120, y: 520))
        model.nowPlaying.setAnimationPreviewPlaying(false)
        var step = 0
        animationDemoTimer = Timer.scheduledTimer(withTimeInterval: 1.25, repeats: true) { [weak self] _ in
            guard let self else { return }
            switch step % 8 {
            case 0:
                self.model.nowPlaying.setAnimationPreviewTrack(0)
            case 1:
                self.model.setAnimationPreviewExpanded(true)
                // Keep the QA pointer over the seek track so the diagnostic
                // loop also exercises its fixed-layout hover enlargement.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    CGWarpMouseCursorPosition(CGPoint(
                        x: self.model.geometry.screenFrame.midX + 50,
                        y: 130
                    ))
                }
            case 2:
                // Commit metadata first, then deliver the real cover. This
                // reproduces browser sessions whose artwork arrives late.
                self.model.nowPlaying.setAnimationPreviewTrack(1, artworkAvailable: false)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                    self.model.nowPlaying.setAnimationPreviewTrack(1)
                }
            case 3:
                // Exercise latest-wins retargeting faster than one animation
                // duration, including app-icon and album-colour replacement.
                self.model.nowPlaying.setAnimationPreviewTrack(2)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                    self.model.nowPlaying.setAnimationPreviewTrack(0)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    self.model.nowPlaying.setAnimationPreviewTrack(1)
                }
            case 4:
                self.model.nowPlaying.setAnimationPreviewTransientAbsence()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) {
                    self.model.nowPlaying.setAnimationPreviewTrack(2)
                }
            case 5:
                self.model.nowPlaying.setAnimationPreviewTrack(0)
            case 6:
                CGWarpMouseCursorPosition(CGPoint(x: 120, y: 520))
                self.model.setAnimationPreviewExpanded(false)
            default:
                self.model.nowPlaying.setAnimationPreviewPlaying(false)
            }
            step += 1
        }
    }
}
