import AppKit
import CoreGraphics

struct DesktopWindowSnapshot {
    let ownerPID: pid_t
    let layer: Int
    let bounds: CGRect
    var alpha: Double = 1
}

nonisolated enum DesktopContextProbe {
    /// Uses window geometry/ownership only. Window titles and contents are never read or stored.
    static func isDesktopActive(on screenFrame: CGRect) -> Bool? {
        guard let foreground = NSWorkspace.shared.frontmostApplication else { return nil }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        guard let descriptions = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
        ) as? [[String: Any]] else { return nil }

        let windows = descriptions.compactMap { description -> DesktopWindowSnapshot? in
            guard let pid = description[kCGWindowOwnerPID as String] as? NSNumber,
                  let layer = description[kCGWindowLayer as String] as? NSNumber,
                  let dictionary = description[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: dictionary as CFDictionary) else { return nil }
            return DesktopWindowSnapshot(
                ownerPID: pid.int32Value,
                layer: layer.intValue,
                bounds: bounds,
                alpha: (description[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
            )
        }
        let primaryTop = NSScreen.screens.first?.frame.maxY ?? screenFrame.maxY
        let desktop = isDesktopActive(
            foregroundPID: foreground.processIdentifier,
            foregroundIsFinder: foreground.bundleIdentifier == "com.apple.finder",
            ownPID: ownPID,
            screenFrame: windowServerFrame(for: screenFrame, primaryTop: primaryTop),
            windows: windows
        )
        // An empty desktop remains a desktop even if an island text field held key focus.
        // Otherwise preserve the context from before the island became active.
        if foreground.processIdentifier == ownPID { return desktop ? true : nil }
        return desktop
    }

    static func windowServerFrame(for appKitFrame: CGRect, primaryTop: CGFloat) -> CGRect {
        CGRect(x: appKitFrame.minX, y: primaryTop - appKitFrame.maxY,
               width: appKitFrame.width, height: appKitFrame.height)
    }

    static func isDesktopActive(
        foregroundPID: pid_t,
        foregroundIsFinder: Bool,
        ownPID: pid_t,
        screenFrame: CGRect,
        windows: [DesktopWindowSnapshot]
    ) -> Bool {
        let applicationWindows = windows.filter {
            $0.ownerPID != ownPID && $0.layer == 0 && $0.alpha > 0.01
                && $0.bounds.width >= 40 && $0.bounds.height >= 40
                && $0.bounds.intersects(screenFrame)
        }
        if applicationWindows.isEmpty { return true }
        if foregroundIsFinder {
            return !applicationWindows.contains { $0.ownerPID == foregroundPID }
        }
        return false
    }
}
