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
    @Published var notice: String?

    let settings: AppSettings
    let nowPlaying: NowPlayingService
    let calendar: CalendarService
    let weather: WeatherService
    let shelf: ShelfService

    private var cancellables = Set<AnyCancellable>()
    private var collapseWorkItem: DispatchWorkItem?
    private var noticeWorkItem: DispatchWorkItem?
    private var isMediaInteractionActive = false
    private(set) var isHovering = false
    var acceptsPointerHover = true

    init(
        settings: AppSettings = AppSettings(),
        nowPlaying: NowPlayingService = NowPlayingService(),
        calendar: CalendarService = CalendarService(),
        weather: WeatherService = WeatherService(),
        shelf: ShelfService = ShelfService()
    ) {
        self.settings = settings
        self.nowPlaying = nowPlaying
        self.calendar = calendar
        self.weather = weather
        self.shelf = shelf

        let initialPlaying = nowPlaying.isPlaying
            || (nowPlaying.track?.isPlaying == true || (nowPlaying.track?.playbackRate ?? 0) > 0)
            || (nowPlaying.compactTrack?.isPlaying == true || (nowPlaying.compactTrack?.playbackRate ?? 0) > 0)
        self.activeTab = initialPlaying ? .media : .home

        Publishers.CombineLatest(nowPlaying.$track, nowPlaying.$compactTrack)
            .receive(on: RunLoop.main)
            .sink { [weak self] track, compact in
                guard let self else { return }
                let playing = (track?.isPlaying == true || (track?.playbackRate ?? 0) > 0)
                    || (compact?.isPlaying == true || (compact?.playbackRate ?? 0) > 0)
                    || self.nowPlaying.isPlaying

                if playing {
                    if self.presentation == .collapsed {
                        self.activeTab = .media
                    }
                } else if track == nil && compact == nil {
                    if self.presentation == .collapsed {
                        self.activeTab = .home
                    }
                }
            }
            .store(in: &cancellables)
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
            updateDefaultTabOnExpand()
            animatePresentation(.expanded)
        case .expanded:
            animatePresentation(.collapsed)
        }
    }

    private func updateDefaultTabOnExpand() {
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
        activeTab = .media
        presentation = .expanded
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

    func expandForDrop() {
        collapseWorkItem?.cancel()
        activeTab = .shelf
        if presentation != .expanded {
            animatePresentation(.expanded)
        }
    }

    func handleDroppedURLs(_ urls: [URL]) {
        collapseWorkItem?.cancel()
        shelf.addURLs(urls)
        activeTab = .shelf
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

    func showNotice(_ message: String) {
        noticeWorkItem?.cancel()
        notice = message
        let item = DispatchWorkItem { [weak self] in self?.notice = nil }
        noticeWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.5, execute: item)
    }

    private func scheduleCollapse() {
        let item = DispatchWorkItem { [weak self] in
            guard let self,
                  !self.isHovering,
                  !self.isMediaInteractionActive,
                  self.presentation == .expanded
            else { return }
            self.animatePresentation(.collapsed)
        }
        collapseWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + settings.autoCollapseDelay, execute: item)
    }

    /// Presentation is a target state only. The panel's current bounds are the
    /// single animation clock for the shell and its content, so SwiftUI must
    /// not independently interpolate this state change.
    private func animatePresentation(_ next: IslandPresentation) {
        presentation = next
    }

    /// Deterministic preview used only by the local animation QA mode.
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
