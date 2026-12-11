import AppKit
import Foundation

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

