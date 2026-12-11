import AppKit
import Foundation
import Observation

enum IslandExpandedTab: String, CaseIterable, Identifiable {
    case home = "홈"
    case media = "미디어"
    case shelf = "보관함"

    var id: String { rawValue }
}

private struct TrackRevisions: Equatable {
    let track: Int
    let compact: Int
}

@Observable
final class AppState {
    var presentation: IslandPresentation = .collapsed
    var geometry: NotchGeometry = .fallback
    var activeTab: IslandExpandedTab = .home
    var shelfSubMode: ShelfSubMode = .files
    private(set) var collapsedActivity: CollapsedNotchActivity = .none
    private(set) var isDesktopActive = false

    let settings: AppSettings
    let nowPlaying: NowPlayingService
    let calendar: CalendarService
    let weather: WeatherService
    let shelf: ShelfService
    let timer: TimerService
    let hardware: HardwareControlService
    let clipboard: ClipboardService

    @ObservationIgnored var onOpenSettings: (() -> Void)?
    @ObservationIgnored private(set) var previousFrontmostApp: NSRunningApplication?

    @ObservationIgnored private var observations: [ObservationLoop] = []
    @ObservationIgnored private var notificationTasks: [Task<Void, Never>] = []
    @ObservationIgnored private var collapseTask: Task<Void, Never>?
    @ObservationIgnored private var desktopRefreshTask: Task<Void, Never>?
    private let desktopContextProvider: (CGRect) -> Bool?
    @ObservationIgnored private var isMediaInteractionActive = false
    @ObservationIgnored private var isHardwareInteractionActive = false
    private(set) var isHovering = false
    @ObservationIgnored var acceptsPointerHover = true

    init(
        settings: AppSettings = .shared,
        nowPlaying: NowPlayingService = NowPlayingService(),
        calendar: CalendarService = CalendarService(),
        weather: WeatherService = WeatherService(),
        shelf: ShelfService = ShelfService(),
        timer: TimerService? = nil,
        hardware: HardwareControlService? = nil,
        clipboard: ClipboardService? = nil,
        desktopContextProvider: @escaping (CGRect) -> Bool? = DesktopContextProbe.isDesktopActive
    ) {
        self.settings = settings
        self.nowPlaying = nowPlaying
        self.calendar = calendar
        self.weather = weather
        self.shelf = shelf
        self.timer = timer ?? TimerService()
        self.hardware = hardware ?? HardwareControlService()
        self.clipboard = clipboard ?? ClipboardService(settings: settings)
        self.desktopContextProvider = desktopContextProvider

        let initialPlaying = nowPlaying.isPlaying
            || (nowPlaying.track?.isPlaying == true || (nowPlaying.track?.playbackRate ?? 0) > 0)
            || (nowPlaying.compactTrack?.isPlaying == true || (nowPlaying.compactTrack?.playbackRate ?? 0) > 0)
        self.activeTab = initialPlaying ? .media : .home

        nowPlaying.updateSourceOrnamentPolicies(settings.sourceOrnamentPolicies)
        refreshDesktopContext()
        recomputeCollapsedActivity()

        observations.append(observe({ [settings] in settings.sourceOrnamentPolicies }) { [weak self] policies in
            guard let self else { return }
            self.nowPlaying.updateSourceOrnamentPolicies(policies)
            self.recomputeCollapsedActivity()
        })

        observations.append(observe({ [nowPlaying] in
            TrackRevisions(track: nowPlaying.trackRevision, compact: nowPlaying.compactTrackRevision)
        }) { [weak self] _ in
            guard let self else { return }
            let track = self.nowPlaying.track
            let compact = self.nowPlaying.compactTrack
            let playing = (track?.isPlaying == true || (track?.playbackRate ?? 0) > 0)
                || (compact?.isPlaying == true || (compact?.playbackRate ?? 0) > 0)
                || self.nowPlaying.isPlaying

            if playing {
                if self.presentation == .collapsed && !self.timer.showsUrgentCollapsedPresentation {
                    self.activeTab = .media
                }
            } else if track == nil && compact == nil {
                if self.presentation == .collapsed {
                    self.activeTab = .home
                }
            }
            self.recomputeCollapsedActivity()
        })

        observations.append(observe({ [nowPlaying] in nowPlaying.showsCompactMusicOrnament }) { [weak self] _ in
            self?.recomputeCollapsedActivity()
        })

        observations.append(observe({ [timer = self.timer] in timer.phase }) { [weak self] _ in
            self?.recomputeCollapsedActivity()
        })

        observations.append(observe({ [timer = self.timer] in timer.remainingSeconds }) { [weak self] _ in
            self?.recomputeCollapsedActivity()
        })

        observations.append(observe({ [timer = self.timer] in
            timer.isUserInteracting
        }) { [weak self] isInteracting in
            guard let self else { return }
            if isInteracting {
                self.collapseTask?.cancel()
            } else if !self.isHovering && !self.isMediaInteractionActive
                        && !self.isHardwareInteractionActive && self.presentation == .expanded {
                self.scheduleCollapse()
            }
        })

        let workspaceCenter = NSWorkspace.shared.notificationCenter
        notificationTasks.append(observeNotifications(
            NSWorkspace.didActivateApplicationNotification,
            on: workspaceCenter,
            transform: { note in
                note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            }
        ) { [weak self] app in
            guard let self, app.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
            self.previousFrontmostApp = app
            self.scheduleDesktopContextRefresh()
        })

        for name in [
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification
        ] {
            notificationTasks.append(observeNotifications(name, on: workspaceCenter) { [weak self] in
                self?.scheduleDesktopContextRefresh()
            })
        }
    }

    deinit {
        collapseTask?.cancel()
        desktopRefreshTask?.cancel()
        notificationTasks.forEach { $0.cancel() }
    }

    func recomputeCollapsedActivity() {
        let musicEligible = !isDesktopActive
            && (nowPlaying.compactTrack != nil) && nowPlaying.showsCompactMusicOrnament
        let next = timer.resolvedCollapsedActivity(musicOrnamentEligible: musicEligible)
        if collapsedActivity != next {
            collapsedActivity = next
        }
    }

    func refreshDesktopContext() {
        guard let desktop = desktopContextProvider(geometry.screenFrame), desktop != isDesktopActive else { return }
        isDesktopActive = desktop
        recomputeCollapsedActivity()
    }

    func scheduleDesktopContextRefresh() {
        desktopRefreshTask?.cancel()
        refreshDesktopContext()
        // Recheck after the destination Space has finished arranging its windows.
        desktopRefreshTask = runAfter(0.45) { [weak self] in self?.refreshDesktopContext() }
    }

    func capturePreviousFrontmostAppIfNeeded() {
        if let front = NSWorkspace.shared.frontmostApplication,
           front.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousFrontmostApp = front
        }
    }

    func hoverChanged(_ hovering: Bool) {
        guard acceptsPointerHover else { return }
        guard hovering != isHovering else { return }
        applyHoverChange(hovering)
    }

    private func applyHoverChange(_ hovering: Bool) {
        isHovering = hovering
        collapseTask?.cancel()

        if hovering {
            guard presentation == .collapsed else { return }
            capturePreviousFrontmostAppIfNeeded()
            hardware.refreshFromSystem()
            updateDefaultTabOnExpand()
            animatePresentation(.expanded)
        } else if presentation == .expanded {
            scheduleCollapse()
        }
    }

    func toggleExpanded() {
        collapseTask?.cancel()
        switch presentation {
        case .collapsed:
            capturePreviousFrontmostAppIfNeeded()
            hardware.refreshFromSystem()
            updateDefaultTabOnExpand()
            animatePresentation(.expanded)
        case .expanded:
            animatePresentation(.collapsed)
        }
    }

    private func updateDefaultTabOnExpand() {
        if timer.isActive {
            activeTab = .home
            return
        }

        let isPlaying = nowPlaying.isPlaying
            || (nowPlaying.track?.isPlaying == true || (nowPlaying.track?.playbackRate ?? 0) > 0)
            || (nowPlaying.compactTrack?.isPlaying == true || (nowPlaying.compactTrack?.playbackRate ?? 0) > 0)

        if isPlaying {
            activeTab = .media
        } else {
            activeTab = .home
        }
    }

    func openMedia() {
        collapseTask?.cancel()
        capturePreviousFrontmostAppIfNeeded()
        activeTab = .media
        presentation = .expanded
    }

    func openTimerControls() {
        collapseTask?.cancel()
        capturePreviousFrontmostAppIfNeeded()
        activeTab = .home
        presentation = .expanded
    }

    func openClipboardHistory() {
        collapseTask?.cancel()
        capturePreviousFrontmostAppIfNeeded()
        activeTab = .shelf
        shelfSubMode = .clipboard
        presentation = .expanded
    }

    func openSettings() {
        collapse()
        onOpenSettings?()
    }

    func openSourceApp() {
        guard let track = nowPlaying.track ?? nowPlaying.compactTrack else { return }
        MediaAppActivator.activate(for: track)
    }

    func openWeatherApp() {
        weather.openWeatherApp()
    }

    func openCalendarApp() {
        calendar.openCalendarApp()
    }

    func copyClipboardItem(_ item: ClipboardHistoryItem) {
        clipboard.copyItemToClipboard(item)
    }

    func pasteClipboardItem(_ item: ClipboardHistoryItem) {
        clipboard.pasteItem(item, targetApplication: previousFrontmostApp) { [weak self] in
            self?.collapse()
        }
    }

    func expandForDrop() {
        collapseTask?.cancel()
        capturePreviousFrontmostAppIfNeeded()
        activeTab = .shelf
        shelfSubMode = .files
        if presentation != .expanded {
            animatePresentation(.expanded)
        }
    }

    func handleDroppedURLs(_ urls: [URL]) {
        collapseTask?.cancel()
        shelf.addURLs(urls)
        activeTab = .shelf
        shelfSubMode = .files
        if presentation != .expanded {
            animatePresentation(.expanded)
        }
    }

    func collapse() {
        collapseTask?.cancel()
        animatePresentation(.collapsed)
    }

    func setMediaInteractionActive(_ active: Bool) {
        guard isMediaInteractionActive != active else { return }
        isMediaInteractionActive = active
        if active {
            collapseTask?.cancel()
        } else if !isHovering, presentation == .expanded {
            scheduleCollapse()
        }
    }

    func setHardwareInteractionActive(_ active: Bool) {
        guard isHardwareInteractionActive != active else { return }
        isHardwareInteractionActive = active
        if active {
            collapseTask?.cancel()
        } else if !isHovering, presentation == .expanded {
            scheduleCollapse()
        }
    }

    private func scheduleCollapse() {
        guard !timer.isUserInteracting else { return }
        collapseTask = runAfter(settings.autoCollapseDelay) { [weak self] in
            guard let self,
                  !self.isHovering,
                  !self.isMediaInteractionActive,
                  !self.isHardwareInteractionActive,
                  !self.timer.isUserInteracting,
                  self.presentation == .expanded
            else { return }
            self.animatePresentation(.collapsed)
        }
    }

    private func animatePresentation(_ next: IslandPresentation) {
        presentation = next
    }

    func setAnimationPreviewExpanded(_ expanded: Bool) {
        if expanded {
            isHovering = true
            animatePresentation(.expanded)
        } else {
            isHovering = false
            collapseTask?.cancel()
            animatePresentation(.collapsed)
        }
    }
}
