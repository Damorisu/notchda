import AppKit
import Foundation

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
            return 264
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

    static let panelShadowHorizontalPadding: CGFloat = 20
    static let panelShadowBottomPadding: CGFloat = 24
    func fixedHostPanelFrame() -> NSRect {
        let width = Self.expandedWidth + 2 * Self.panelShadowHorizontalPadding
        let height = headerHeight + (IslandExpandedTab.allCases.map(Self.contentHeight).max() ?? 264) + Self.panelShadowBottomPadding
        return NSRect(x: screenFrame.midX - width / 2, y: screenFrame.maxY - height - (hasPhysicalNotch ? 0 : 8), width: width, height: height)
    }

    func compactGraphFrame(panelWidth: CGFloat, wingWidth: CGFloat, revealProgress: CGFloat) -> CGRect {
        let width = min(26, max(0, wingWidth - 9))
        let inward = 10 * (1 - min(1, max(0, revealProgress)))
        let cutoutEdge = panelWidth / 2 + physicalNotchWidth / 2
        let center = cutoutEdge + max(width / 2 + 1, (max(wingWidth, 35) - 8) / 2 - inward)
        return CGRect(x: center - width / 2, y: (physicalNotchHeight - 16) / 2, width: width, height: 16)
    }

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
