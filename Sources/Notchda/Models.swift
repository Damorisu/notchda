import AppKit
import Foundation

enum IslandPresentation: Equatable {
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

enum MediaContentKind: String, Codable, Equatable, CaseIterable, Identifiable {
    case music
    case video
    case spokenAudio
    case unknown

    var id: String { rawValue }

    var isMusic: Bool {
        self == .music
    }

    var badgeTitle: String {
        title
    }

    var showsCollapsedMusicOrnamentByDefault: Bool {
        isMusic
    }

    var title: String {
        switch self {
        case .music: "음악"
        case .video: "영상"
        case .spokenAudio: "팟캐스트·음성"
        case .unknown: "미디어"
        }
    }
}

enum MediaSourceOrnamentPolicy: String, Codable, Equatable, CaseIterable, Identifiable {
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

    var shortTitle: String {
        switch self {
        case .automatic: "자동"
        case .alwaysMusic: "음악 표시"
        case .alwaysHidden: "장식 숨김"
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
    case clipboard = "복사 기록"

    var id: String { rawValue }
}

struct CollapsedNotchActivity: Equatable {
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

    var showsAnyWing: Bool {
        wingMode != .none
    }

    var hasAnyOrnament: Bool {
        showsAnyWing
    }

    var wingWidthPerSide: CGFloat {
        singleSideWingWidth
    }

    var showsMusicArtworkLeftWing: Bool {
        switch wingMode {
        case .music, .musicAndTimer:
            return true
        case .none, .timerNormal, .timerUrgent:
            return false
        }
    }

    var showsMusicWaveformRightWing: Bool {
        wingMode == .music
    }

    var showsTimerLeftIconWing: Bool {
        switch wingMode {
        case .timerNormal, .timerUrgent:
            return true
        case .none, .music, .musicAndTimer:
            return false
        }
    }

    var showsTimerRightCountdownWing: Bool {
        switch wingMode {
        case .timerNormal, .musicAndTimer, .timerUrgent:
            return true
        case .none, .music:
            return false
        }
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

struct NotchGeometry: Equatable {
    let screenFrame: NSRect
    let hasPhysicalNotch: Bool
    let physicalNotchWidth: CGFloat
    let physicalNotchHeight: CGFloat

    static let expandedWidth: CGFloat = 460
    static let expandedContentHeight: CGFloat = 280
    static let expandedMediaContentHeight: CGFloat = 190
    static let expandedShelfContentHeight: CGFloat = 236

    static func contentHeight(for tab: IslandExpandedTab) -> CGFloat {
        switch tab {
        case .home:
            return expandedContentHeight
        case .media:
            return expandedMediaContentHeight
        case .shelf:
            return expandedShelfContentHeight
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
        } else if hasTopCutout {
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

    /// NotchNook keeps the compact media affordances close to the hardware
    /// cutout. On a 16-inch panel each side is roughly 35 pt wide.
    private var compactMediaWingWidth: CGFloat { 35 }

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
            let tabContentHeight = Self.contentHeight(for: activeTab)
            return NSSize(
                width: Self.expandedWidth,
                height: hasPhysicalNotch
                    ? physicalNotchHeight + tabContentHeight
                    : tabContentHeight + 32
            )
        }
    }

    func contentTopInset(for presentation: IslandPresentation) -> CGFloat {
        guard hasPhysicalNotch, presentation != .collapsed else { return 0 }
        return physicalNotchHeight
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
