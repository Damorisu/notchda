import AppKit
import Foundation

nonisolated enum IslandPresentation: Equatable {
    case collapsed
    case expanded

    var usesExpandedLayout: Bool {
        self == .expanded
    }
}

enum ScreenPolicy: String, CaseIterable, Identifiable {
    case notchedDisplay
    case activeDisplay

    var id: String { rawValue }

    var title: String {
        switch self {
        case .notchedDisplay: "내장/노치 디스플레이"
        case .activeDisplay: "현재 디스플레이"
        }
    }
}

nonisolated enum MediaContentKind: String, Codable, Equatable, CaseIterable, Identifiable, Sendable {
    case music
    case video
    case spokenAudio
    case unknown

    var id: String { rawValue }

    var title: String {
        switch self {
        case .music: "음악"
        case .video: "영상"
        case .spokenAudio: "팟캐스트·음성"
        case .unknown: "미디어"
        }
    }
}

nonisolated enum MediaSourceOrnamentPolicy: String, Codable, Equatable, CaseIterable, Identifiable, Sendable {
    case automatic
    case alwaysMusic
    case alwaysHidden

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: "자동 (음악만 표시)"
        case .alwaysMusic: "음악으로 표시"
        case .alwaysHidden: "접힘 장식 숨김"
        }
    }

    func resolvesMusicOrnament(for classifiedKind: MediaContentKind) -> Bool {
        switch self {
        case .automatic:
            return classifiedKind == .music
        case .alwaysMusic:
            return true
        case .alwaysHidden:
            return false
        }
    }
}

enum ShelfSubMode: String, CaseIterable, Identifiable {
    case files = "파일"
    case clipboard = "클립"

    var id: String { rawValue }
}

nonisolated struct CollapsedNotchActivity: Equatable {
    enum WingMode: Equatable {
        case none
        case music
        case timerNormal
        case musicAndTimer
        case timerUrgent
    }

    let hasMusicOrnament: Bool
    let hasActiveTimer: Bool
    let isTimerUrgent: Bool

    static let none = CollapsedNotchActivity(
        hasMusicOrnament: false,
        hasActiveTimer: false,
        isTimerUrgent: false
    )
    static let music = CollapsedNotchActivity(
        hasMusicOrnament: true,
        hasActiveTimer: false,
        isTimerUrgent: false
    )
    static let timerNormal = CollapsedNotchActivity(
        hasMusicOrnament: false,
        hasActiveTimer: true,
        isTimerUrgent: false
    )
    static let musicAndTimer = CollapsedNotchActivity(
        hasMusicOrnament: true,
        hasActiveTimer: true,
        isTimerUrgent: false
    )
    static let timerUrgent = CollapsedNotchActivity(
        hasMusicOrnament: false,
        hasActiveTimer: true,
        isTimerUrgent: true
    )

    var wingMode: WingMode {
        if hasActiveTimer && isTimerUrgent {
            // Final 10 seconds (or completion alert) takes priority over music wings.
            return .timerUrgent
        }
        if hasMusicOrnament && hasActiveTimer {
            return .musicAndTimer
        }
        if hasActiveTimer {
            return .timerNormal
        }
        if hasMusicOrnament {
            return .music
        }
        return .none
    }

    var singleSideWingWidth: CGFloat {
        switch wingMode {
        case .none:
            return 0
        case .music:
            return 35
        case .timerNormal:
            return 38
        case .musicAndTimer:
            return 42
        case .timerUrgent:
            return 44
        }
    }
}

nonisolated struct NotchGeometry: Equatable {
    let screenFrame: NSRect
    let hasPhysicalNotch: Bool
    let physicalNotchWidth: CGFloat
    let physicalNotchHeight: CGFloat

    static let expandedWidth: CGFloat = 480
    /// Header band height on displays without a camera housing.
    static let notchlessHeaderHeight: CGFloat = 30
    /// Clear space kept between an ear's content and the camera cutout.
    static let earCutoutClearance: CGFloat = 10

    /// Height of the tab body below the header ears.
    static func contentHeight(for tab: IslandExpandedTab) -> CGFloat {
        switch tab {
        case .home:
            return 238
        case .media:
            return 156
        case .shelf:
            return 214
        }
    }

    static let fallback = NotchGeometry(
        screenFrame: NSRect(x: 0, y: 0, width: 1_440, height: 900),
        hasPhysicalNotch: false,
        physicalNotchWidth: 0,
        physicalNotchHeight: 0
    )

    static func read(from screen: NSScreen) -> NotchGeometry {
        calculate(
            screenFrame: screen.frame,
            safeTop: screen.safeAreaInsets.top,
            auxiliaryLeft: screen.auxiliaryTopLeftArea,
            auxiliaryRight: screen.auxiliaryTopRightArea
        )
    }

    static func calculate(
        screenFrame: NSRect,
        safeTop: CGFloat,
        auxiliaryLeft: NSRect?,
        auxiliaryRight: NSRect?
    ) -> NotchGeometry {
        let inferredGap: CGFloat
        if let left = auxiliaryLeft, let right = auxiliaryRight {
            inferredGap = max(0, right.minX - left.maxX)
        } else {
            inferredGap = 0
        }

        let hasTopCutout = safeTop >= 20
        let resolvedWidth: CGFloat
        if inferredGap >= 80 {
            resolvedWidth = min(max(inferredGap, 120), 280)
        } else if hasTopCutout, auxiliaryLeft == nil || auxiliaryRight == nil {
            // Distinguish 14-inch (1512 pt, 192×34 notch) from 16-inch (1728 pt, 185×32 notch)
            // when macOS reports a top cutout but temporarily omits the auxiliary rectangles.
            resolvedWidth = screenFrame.width <= 1600 ? 192 : 185
        } else {
            resolvedWidth = 0
        }

        let hasNotch = hasTopCutout && resolvedWidth >= 80
        return NotchGeometry(
            screenFrame: screenFrame,
            hasPhysicalNotch: hasNotch,
            physicalNotchWidth: resolvedWidth,
            physicalNotchHeight: hasNotch ? min(max(safeTop, 30), 48) : 0
        )
    }

    func size(
        for presentation: IslandPresentation,
        mediaActive: Bool = false,
        activeTab: IslandExpandedTab = .home
    ) -> NSSize {
        let activity = CollapsedNotchActivity(
            hasMusicOrnament: mediaActive,
            hasActiveTimer: false,
            isTimerUrgent: false
        )
        return size(for: presentation, activity: activity, activeTab: activeTab)
    }

    func size(
        for presentation: IslandPresentation,
        activity: CollapsedNotchActivity,
        activeTab: IslandExpandedTab = .home
    ) -> NSSize {
        switch presentation {
        case .collapsed:
            let wingWidth = activity.singleSideWingWidth
            if hasPhysicalNotch {
                return NSSize(
                    width: physicalNotchWidth + wingWidth * 2,
                    height: physicalNotchHeight
                )
            }
            let baseFloatingWidth: CGFloat = 176
            let floatingOverhang: CGFloat
            switch activity.wingMode {
            case .none:
                floatingOverhang = 0
            case .music:
                floatingOverhang = 78
            case .timerNormal:
                floatingOverhang = 84
            case .musicAndTimer:
                floatingOverhang = 92
            case .timerUrgent:
                floatingOverhang = 96
            }
            return NSSize(width: baseFloatingWidth + floatingOverhang, height: 38)
        case .expanded:
            return NSSize(
                width: Self.expandedWidth,
                height: headerHeight + Self.contentHeight(for: activeTab)
            )
        }
    }

    /// The expanded header band: the strip beside the camera, or a fixed
    /// band when the display has no notch.
    var headerHeight: CGFloat {
        hasPhysicalNotch ? physicalNotchHeight : Self.notchlessHeaderHeight
    }

    /// Left and right header ears for a panel `panelWidth` wide. Both stay
    /// `sideInset` from the panel edges and clear of the camera cutout.
    func earRects(panelWidth: CGFloat, sideInset: CGFloat) -> (left: CGRect, right: CGRect) {
        let cutoutWidth = hasPhysicalNotch ? physicalNotchWidth : 0
        let centerGap = cutoutWidth + 2 * Self.earCutoutClearance
        let earWidth = max(0, (panelWidth - centerGap) / 2 - sideInset)
        return (
            CGRect(x: sideInset, y: 0, width: earWidth, height: headerHeight),
            CGRect(x: panelWidth - sideInset - earWidth, y: 0, width: earWidth, height: headerHeight)
        )
    }

    func hardwareCutoutRect(in bounds: CGRect) -> CGRect? {
        guard hasPhysicalNotch, physicalNotchWidth > 0, physicalNotchHeight > 0 else { return nil }
        let width = min(bounds.width, physicalNotchWidth)
        let height = min(bounds.height, physicalNotchHeight)
        return CGRect(x: bounds.midX - width / 2, y: bounds.minY, width: width, height: height)
    }

    func panelFrame(
        for presentation: IslandPresentation,
        mediaActive: Bool = false,
        activeTab: IslandExpandedTab = .home
    ) -> NSRect {
        let activity = CollapsedNotchActivity(
            hasMusicOrnament: mediaActive,
            hasActiveTimer: false,
            isTimerUrgent: false
        )
        return panelFrame(for: presentation, activity: activity, activeTab: activeTab)
    }

    func panelFrame(
        for presentation: IslandPresentation,
        activity: CollapsedNotchActivity,
        activeTab: IslandExpandedTab = .home
    ) -> NSRect {
        let size = size(for: presentation, activity: activity, activeTab: activeTab)
        let topPadding: CGFloat = hasPhysicalNotch ? 0 : 8
        return NSRect(
            x: screenFrame.midX - size.width / 2,
            y: screenFrame.maxY - size.height - topPadding,
            width: size.width,
            height: size.height
        )
    }
}
