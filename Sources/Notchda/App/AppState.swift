import AppKit
import Foundation
import Observation
import SwiftUI

enum IslandExpandedTab: String, CaseIterable, Identifiable {
    case home = "홈"
    case media = "미디어"
    case shelf = "보관함"

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .home: "house.fill"
        case .media: "play.fill"
        case .shelf: "tray.fill"
        }
    }

    /// The tab `offset` steps away in header order, or nil past either end.
    func adjacent(_ offset: Int) -> IslandExpandedTab? {
        let tabs = Self.allCases
        guard let index = tabs.firstIndex(of: self) else { return nil }
        let target = index + offset
        return tabs.indices.contains(target) ? tabs[target] : nil
    }
}

private struct TrackRevisions: Equatable {
    let track: Int
    let compact: Int
}

@Observable
final class AppState {
    var auditHomePalette: HomePalette?
    var auditHomeRain: Bool?
    var auditBackgroundOnly = false
    var auditDropTargeted = false
    var interactionPreview: InteractionPreview = .none
    @ObservationIgnored private var isButtonInteractionActive = false
    @ObservationIgnored private var isMenuInteractionActive = false

    var keyboardNavigation = false
    var isQAScene = false
    var isReadmeDemo = false
    var presentation: IslandPresentation = .collapsed
    var geometry: NotchGeometry = .fallback
    var activeTab: IslandExpandedTab = .home {
        didSet {
            if activeTab != oldValue { preparation.selectionChanged(to: .tab(activeTab)) }
        }
    }
    let preparation = IslandPreparation()
    @ObservationIgnored var contentPreparationAvailable = false
    @ObservationIgnored private var expansionPending = false
    @ObservationIgnored private var presentationRevision = 0
    var presentedTab: IslandExpandedTab = .home
    private var hoverTab: IslandExpandedTab?
    private enum HoverLayout: Equatable {
        case mounting
        case ready(IslandExpandedTab)
    }
    @ObservationIgnored private var hoverLayout: HoverLayout?
    var contentTab: IslandExpandedTab { hoverTab ?? activeTab }
    static let hoverDelay: Duration = .milliseconds(150)
    var shelfSubMode: ShelfSubMode = .files {
        didSet {
            if shelfSubMode != oldValue { preparation.selectionChanged(to: .shelf(shelfSubMode)) }
        }
    }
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
    @ObservationIgnored private var hoverEntryTask: Task<Void, Never>?
    @ObservationIgnored private var collapseTask: Task<Void, Never>?
    @ObservationIgnored private var desktopRefreshTask: Task<Void, Never>?
    private let desktopContextProvider: (CGRect) -> Bool?
    @ObservationIgnored private var isMediaInteractionActive = false
    @ObservationIgnored private var isHardwareInteractionActive = false
    private(set) var isHovering = false
    @ObservationIgnored var acceptsPointerHover = true
    /// True while a media-surface scroll is changing the volume; the right
    /// ear shows the level instead of the tabs.
    private(set) var isVolumeHUDVisible = false
    @ObservationIgnored var volumeHUDDuration: TimeInterval = 1.2
    @ObservationIgnored private var volumeHUDTask: Task<Void, Never>?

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
        self.hardware.onDeviceListVisibilityChange = { [weak preparation] visible in
            preparation?.selectionChanged(to: .devices(visible))
        }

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
                if self.presentation == .collapsed && !self.expansionPending && !self.timer.showsUrgentCollapsedPresentation {
                    self.activeTab = .media
                }
            } else if track == nil && compact == nil {
                if self.presentation == .collapsed && !self.expansionPending {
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
        volumeHUDTask?.cancel()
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
        hoverEntryTask?.cancel()
        if !hovering { hoverTab = nil }
        guard hovering != isHovering else { return }
        if hovering, presentation == .collapsed {
            // Anchor the deadline to entry, before SwiftUI can begin layout.
            let deadline = ContinuousClock.now + Self.hoverDelay
            hoverEntryTask = Task { @MainActor [weak self] in
                do { try await Task.sleep(until: deadline, tolerance: .zero) } catch { return }
                guard !Task.isCancelled else { return }
                self?.applyHoverChange(true)
            }
            if contentPreparationAvailable, !expansionPending, !preparation.isMoving {
                hoverTab = defaultTabOnExpand
            }
        } else {
            applyHoverChange(hovering)
        }
    }

    func resetTransientInteractions() {
        hoverEntryTask?.cancel()
        hoverTab = nil
        collapseTask?.cancel()
        isHovering = false
        isButtonInteractionActive = false
        isMenuInteractionActive = false
        isMediaInteractionActive = false
        isHardwareInteractionActive = false
        timer.endDialInteraction(commit: false)
        timer.cancelTimeTextEditing()
        hardware.showsAudioDevices = false
        animatePresentation(.collapsed)
    }

    private func applyHoverChange(_ hovering: Bool) {
        isHovering = hovering
        collapseTask?.cancel()

        if hovering {
            guard presentation == .collapsed else { return }
            capturePreviousFrontmostAppIfNeeded()
            hardware.refreshFromSystemAsync()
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
            hardware.refreshFromSystemAsync()
            updateDefaultTabOnExpand()
            animatePresentation(.expanded)
        case .expanded:
            animatePresentation(.collapsed)
        }
    }

    private var defaultTabOnExpand: IslandExpandedTab {
        if timer.isActive { return .home }

        let isPlaying = nowPlaying.isPlaying
            || (nowPlaying.track?.isPlaying == true || (nowPlaying.track?.playbackRate ?? 0) > 0)
            || (nowPlaying.compactTrack?.isPlaying == true || (nowPlaying.compactTrack?.playbackRate ?? 0) > 0)

        return isPlaying ? .media : .home
    }

    private func updateDefaultTabOnExpand() {
        activeTab = defaultTabOnExpand
    }

    func openMedia() {
        collapseTask?.cancel()
        capturePreviousFrontmostAppIfNeeded()
        activeTab = .media
        animatePresentation(.expanded)
    }

    func openTimerControls() {
        collapseTask?.cancel()
        capturePreviousFrontmostAppIfNeeded()
        activeTab = .home
        animatePresentation(.expanded)
    }

    func openClipboardHistory() {
        collapseTask?.cancel()
        capturePreviousFrontmostAppIfNeeded()
        activeTab = .shelf
        shelfSubMode = .clipboard
        animatePresentation(.expanded)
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

    func setMenuInteractionActive(_ active: Bool) {
        guard isMenuInteractionActive != active else { return }
        isMenuInteractionActive = active
        if active { collapseTask?.cancel() }
        else if !isHovering, presentation == .expanded { scheduleCollapse() }
    }

    func setButtonInteractionActive(_ active: Bool) {
        guard isButtonInteractionActive != active else { return }
        isButtonInteractionActive = active
        if active { collapseTask?.cancel() }
        else if !isHovering, presentation == .expanded { scheduleCollapse() }
    }

    var blocksGlobalScroll: Bool { hardware.showsAudioDevices || timer.isUserInteracting }

    func collapse() {
        guard !isReadmeDemo, !isButtonInteractionActive, !isMenuInteractionActive, !timer.isUserInteracting, !hardware.showsAudioDevices, NSApp?.currentEvent?.type != .leftMouseDragged, NSApp?.modalWindow == nil else { return }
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

    /// One scroll step over the media surface: change the volume and keep
    /// the HUD up until `volumeHUDDuration` after the last step.
    func stepVolumeFromScroll(by direction: Int) {
        guard !blocksGlobalScroll else { return }
        hardware.stepAudioVolume(by: direction)
        showVolumeHUD()
    }

    func showVolumeHUD() {
        volumeHUDTask?.cancel()
        if !isVolumeHUDVisible { isVolumeHUDVisible = true }
        setHardwareInteractionActive(true)
        volumeHUDTask = runAfter(volumeHUDDuration) { [weak self] in
            guard let self else { return }
            self.isVolumeHUDVisible = false
            self.setHardwareInteractionActive(false)
        }
    }

    private func scheduleCollapse() {
        guard !isReadmeDemo, !timer.isUserInteracting else { return }
        collapseTask = runAfter(max(0.45, settings.autoCollapseDelay)) { [weak self] in
            guard let self,
                  !self.isHovering,
                  !self.isButtonInteractionActive,
                  !self.isMenuInteractionActive,
                  !self.hardware.showsAudioDevices,
                  NSApp?.modalWindow == nil,
                  NSApp?.currentEvent?.type != .leftMouseDown,
                  !self.isMediaInteractionActive,
                  !self.isHardwareInteractionActive,
                  !self.timer.isUserInteracting,
                  self.presentation == .expanded
            else { return }
            self.animatePresentation(.collapsed)
        }
    }

    func collapsedContentWillChange() {
        // Once the old tree is replaced, even a return to presentedTab must
        // wait for layout. A hover cancelled before mounting needs no fence.
        if hoverTab != nil || hoverLayout != nil { hoverLayout = .mounting }
    }

    func contentPrepared(for tab: IslandExpandedTab) {
        // A hidden layout probe can return after the pointer has already left.
        guard presentation != .collapsed || tab == contentTab else { return }
        // Keep the header and its spring at the last presented tab during dwell.
        // On exit, the restored tree's layout supersedes this hidden result.
        if presentation == .collapsed, hoverTab == tab {
            hoverLayout = .ready(tab)
            return
        }
        hoverLayout = nil
        presentedTab = tab
        if expansionPending, tab == activeTab {
            let revision = presentationRevision
            DispatchQueue.main.async { [weak self] in
                guard let self, self.expansionPending, self.presentationRevision == revision,
                      self.activeTab == tab, self.presentedTab == tab else { return }
                self.animatePresentation(.expanded)
            }
        }
    }

    private func animatePresentation(_ next: IslandPresentation) {
        guard !isReadmeDemo || next == .expanded || presentation != .expanded else { return }
        hoverTab = nil
        presentationRevision += 1
        let revision = presentationRevision
        if next == .expanded { collapseTask?.cancel() }
        if contentPreparationAvailable, next == .expanded, presentation == .collapsed,
           presentedTab != activeTab || hoverLayout != nil {
            expansionPending = true
            if hoverLayout == .ready(activeTab) { contentPrepared(for: activeTab) }
            return
        }
        hoverLayout = nil
        expansionPending = false
        // A no-op must not install a delayed collapse completion.
        guard presentation != next else { return }
        let animation = settings.reduceMotion ? IslandDesignTokens.reduceMotionAnimation
            : next == .expanded ? IslandDesignTokens.shellExpandSpring : IslandDesignTokens.shellCollapseSpring
        preparation.beginMotion()
        PreparedMotionSignal.animationWillStart?()
        withAnimation(animation, completionCriteria: .removed) {
            presentation = next
        } completion: { [weak self] in
            self?.preparation.endMotion()
            guard let self, self.presentationRevision == revision,
                  next == .collapsed, self.presentation == .collapsed else { return }
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) { self.updateDefaultTabOnExpand() }
        }
    }

    func setAnimationPreviewExpanded(_ expanded: Bool) {
        if expanded {
            isHovering = true
            animatePresentation(.expanded)
        } else {
            isHovering = false
            collapseTask?.cancel()
            // Explicit demo timeline steps may collapse even while automatic collapse is pinned.
            if isReadmeDemo { presentation = .collapsed }
            else { animatePresentation(.collapsed) }
        }
    }
}
