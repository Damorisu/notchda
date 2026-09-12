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

struct NotchGeometry: Equatable {
    let screenFrame: NSRect
    let hasPhysicalNotch: Bool
    let physicalNotchWidth: CGFloat
    let physicalNotchHeight: CGFloat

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

    func size(for presentation: IslandPresentation, mediaActive: Bool = false) -> NSSize {
        switch presentation {
        case .collapsed:
            if hasPhysicalNotch {
                let mediaOverhang = mediaActive ? compactMediaWingWidth * 2 : 0
                return NSSize(width: physicalNotchWidth + mediaOverhang, height: physicalNotchHeight)
            }
            return NSSize(width: mediaActive ? 254 : 176, height: 38)
        case .expanded:
            // Keep the artwork visually dominant instead of surrounding it
            // with a tall empty surface. The physical notch height is already
            // part of the attached shell.
            return NSSize(width: 400, height: hasPhysicalNotch ? physicalNotchHeight + 124 : 156)
        }
    }

    func contentTopInset(for presentation: IslandPresentation) -> CGFloat {
        guard hasPhysicalNotch, presentation != .collapsed else { return 0 }
        return physicalNotchHeight
    }

    func panelFrame(for presentation: IslandPresentation, mediaActive: Bool = false) -> NSRect {
        let size = size(for: presentation, mediaActive: mediaActive)
        let topPadding: CGFloat = hasPhysicalNotch ? 0 : 8
        return NSRect(
            x: screenFrame.midX - size.width / 2,
            y: screenFrame.maxY - size.height - topPadding,
            width: size.width,
            height: size.height
        )
    }
}
