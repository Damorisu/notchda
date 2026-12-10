import AppKit
import Combine
import Foundation

enum IslandExpandedTab: String, CaseIterable, Identifiable {
    case home = "홈"
    case media = "미디어"
    case shelf = "보관함"

    var id: String { rawValue }
}

final class AppState: ObservableObject {
    @Published var presentation: IslandPresentation = .collapsed
    @Published var geometry: NotchGeometry = .fallback
    @Published var activeTab: IslandExpandedTab = .home
    @Published var shelfSubMode: ShelfSubMode = .files
    @Published private(set) var collapsedActivity: CollapsedNotchActivity = .none
    @Published var notice: String?
    @Published private(set) var isDesktopActive = false

    let settings: AppSettings
    let nowPlaying: NowPlayingService
    let calendar: CalendarService
    let weather: WeatherService
    let shelf: ShelfService
    let timer: TimerService
    let hardware: HardwareControlService
    let clipboard: ClipboardService

    var onOpenSettings: (() -> Void)?
    private(set) var previousFrontmostApp: NSRunningApplication?

    private var cancellables = Set<AnyCancellable>()
    private var collapseWorkItem: DispatchWorkItem?
    private var noticeWorkItem: DispatchWorkItem?
    private var desktopRefreshWorkItem: DispatchWorkItem?
    private let desktopContextProvider: (CGRect) -> Bool?
    private var isMediaInteractionActive = false
    private var isHardwareInteractionActive = false
    private(set) var isHovering = false
    var acceptsPointerHover = true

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

        settings.$sourceOrnamentPolicies
            .receive(on: RunLoop.main)
            .sink { [weak self] policies in
                guard let self else { return }
                self.nowPlaying.updateSourceOrnamentPolicies(policies)
                self.recomputeCollapsedActivity()
            }
            .store(in: &cancellables)

        Publishers.CombineLatest(nowPlaying.$track, nowPlaying.$compactTrack)
            .receive(on: RunLoop.main)
            .sink { [weak self] track, compact in
                guard let self else { return }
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
            }
            .store(in: &cancellables)

        nowPlaying.$showsCompactMusicOrnament
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.recomputeCollapsedActivity()
            }
            .store(in: &cancellables)

        self.timer.$phase
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.recomputeCollapsedActivity()
            }
            .store(in: &cancellables)

        self.timer.$remainingSeconds
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.recomputeCollapsedActivity()
            }
            .store(in: &cancellables)

        Publishers.CombineLatest(self.timer.$isDraggingDial, self.timer.$isEditingTimeText)
            .receive(on: RunLoop.main)
            .sink { [weak self] isDragging, isEditing in
                guard let self else { return }
                if isDragging || isEditing {
                    self.collapseWorkItem?.cancel()
                } else if !self.isHovering && !self.isMediaInteractionActive
                            && !self.isHardwareInteractionActive && self.presentation == .expanded {
                    self.scheduleCollapse()
                }
            }
            .store(in: &cancellables)

        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] note in
                guard let self,
                      let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      app.bundleIdentifier != Bundle.main.bundleIdentifier else {
                    return
                }
                self.previousFrontmostApp = app
                self.scheduleDesktopContextRefresh()
            }
            .store(in: &cancellables)

        Publishers.MergeMany([
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification
        ].map { NSWorkspace.shared.notificationCenter.publisher(for: $0) })
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.scheduleDesktopContextRefresh() }
            .store(in: &cancellables)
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
        desktopRefreshWorkItem?.cancel()
        refreshDesktopContext()
        // Recheck after the destination Space has finished arranging its windows.
        let item = DispatchWorkItem { [weak self] in self?.refreshDesktopContext() }
        desktopRefreshWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: item)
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
        collapseWorkItem?.cancel()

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
        collapseWorkItem?.cancel()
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

    func selectTab(_ tab: IslandExpandedTab) {
        guard activeTab != tab else { return }
        activeTab = tab
    }

    func openMedia() {
        collapseWorkItem?.cancel()
        capturePreviousFrontmostAppIfNeeded()
        activeTab = .media
        presentation = .expanded
    }

    func openTimerControls() {
        collapseWorkItem?.cancel()
        capturePreviousFrontmostAppIfNeeded()
        activeTab = .home
        presentation = .expanded
    }

    func openClipboardHistory() {
        collapseWorkItem?.cancel()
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
        collapseWorkItem?.cancel()
        capturePreviousFrontmostAppIfNeeded()
        activeTab = .shelf
        shelfSubMode = .files
        if presentation != .expanded {
            animatePresentation(.expanded)
        }
    }

    func handleDroppedURLs(_ urls: [URL]) {
        collapseWorkItem?.cancel()
        shelf.addURLs(urls)
        activeTab = .shelf
        shelfSubMode = .files
        if presentation != .expanded {
            animatePresentation(.expanded)
        }
    }

    func collapse() {
        collapseWorkItem?.cancel()
        animatePresentation(.collapsed)
    }

    func setMediaInteractionActive(_ active: Bool) {
        guard isMediaInteractionActive != active else { return }
        isMediaInteractionActive = active
        if active {
            collapseWorkItem?.cancel()
        } else if !isHovering, presentation == .expanded {
            scheduleCollapse()
        }
    }

    func setHardwareInteractionActive(_ active: Bool) {
        guard isHardwareInteractionActive != active else { return }
        isHardwareInteractionActive = active
        if active {
            collapseWorkItem?.cancel()
        } else if !isHovering, presentation == .expanded {
            scheduleCollapse()
        }
    }

    func showNotice(_ message: String) {
        noticeWorkItem?.cancel()
        notice = message
        let item = DispatchWorkItem { [weak self] in self?.notice = nil }
        noticeWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.5, execute: item)
    }

    private func scheduleCollapse() {
        guard !timer.isUserInteracting else { return }
        let item = DispatchWorkItem { [weak self] in
            guard let self,
                  !self.isHovering,
                  !self.isMediaInteractionActive,
                  !self.isHardwareInteractionActive,
                  !self.timer.isUserInteracting,
                  self.presentation == .expanded
            else { return }
            self.animatePresentation(.collapsed)
        }
        collapseWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + settings.autoCollapseDelay, execute: item)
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
            collapseWorkItem?.cancel()
            animatePresentation(.collapsed)
        }
    }
}
