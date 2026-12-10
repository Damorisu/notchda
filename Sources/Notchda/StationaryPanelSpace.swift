import AppKit
import Darwin

/// Keeps our panel out of the ordinary desktop Spaces that the compositor slides.
/// AppKit's `stationary` collection behavior only controls Mission Control layout;
/// `canJoinAllSpaces` alone still leaves a copy in each animated desktop.
final class StationaryPanelSpace {
    struct Backend {
        let create: () -> UInt64?
        let placeWindow: (CGWindowID, UInt64) -> Void
        let windowSpaces: (CGWindowID) -> [UInt64]?
        let destroy: (UInt64) -> Void
    }

    private let backend: Backend?
    private(set) var identifier: UInt64?

    init(backend: Backend? = StationaryPanelSpace.systemBackend) {
        self.backend = backend
    }

    /// Reuse the same application-owned Space after display/wake changes. Only
    /// our own window is moved; user desktops and other apps are never changed.
    @discardableResult
    func attach(windowNumber: Int) -> Bool {
        guard let windowID = CGWindowID(exactly: windowNumber), windowID != 0,
              let backend else { return false }
        if identifier == nil { identifier = backend.create() }
        guard let identifier else { return false }
        backend.placeWindow(windowID, identifier)
        // Verify actual membership, rather than assuming that a resolved private
        // symbol means the compositor honored the request on this macOS release.
        return windowSpaces(windowNumber: windowNumber) == [identifier]
    }

    func windowSpaces(windowNumber: Int) -> [UInt64]? {
        guard let windowID = CGWindowID(exactly: windowNumber), windowID != 0 else { return nil }
        return backend?.windowSpaces(windowID)
    }

    /// Close the panel before destroying its Space. Safe to call more than once.
    func stop() {
        guard let identifier else { return }
        backend?.destroy(identifier)
        self.identifier = nil
    }

    // Function pointers remain valid for the process lifetime. If an OS update
    // removes a symbol, leave the public AppKit collection behavior in place.
    private static let systemBackend: Backend? = {
        guard let library = dlopen(
            "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",
            RTLD_LAZY | RTLD_LOCAL
        ) else { return nil }
        guard let connectionSymbol = dlsym(library, "SLSMainConnectionID"),
              let createSymbol = dlsym(library, "SLSSpaceCreate"),
              let levelSymbol = dlsym(library, "SLSSpaceSetAbsoluteLevel"),
              let showSymbol = dlsym(library, "SLSShowSpaces"),
              let placeSymbol = dlsym(library, "SLSSpaceAddWindowsAndRemoveFromSpaces"),
              let membershipSymbol = dlsym(library, "SLSCopySpacesForWindows"),
              let hideSymbol = dlsym(library, "SLSHideSpaces"),
              let destroySymbol = dlsym(library, "SLSSpaceDestroy") else {
            dlclose(library)
            return nil
        }
        let connection = unsafeBitCast(connectionSymbol, to: (@convention(c) () -> Int32).self)
        let create = unsafeBitCast(createSymbol, to: (@convention(c) (Int32, Int32, CFDictionary?) -> UInt64).self)
        let setLevel = unsafeBitCast(levelSymbol, to: (@convention(c) (Int32, UInt64, Int32) -> Void).self)
        let show = unsafeBitCast(showSymbol, to: (@convention(c) (Int32, CFArray) -> Void).self)
        let place = unsafeBitCast(placeSymbol, to: (@convention(c) (Int32, UInt64, CFArray, Int32) -> Void).self)
        let memberships = unsafeBitCast(membershipSymbol, to: (@convention(c) (Int32, UInt32, CFArray) -> Unmanaged<CFArray>?).self)
        let hide = unsafeBitCast(hideSymbol, to: (@convention(c) (Int32, CFArray) -> Void).self)
        let destroy = unsafeBitCast(destroySymbol, to: (@convention(c) (Int32, UInt64) -> Void).self)

        return Backend(
            create: {
                let cid = connection()
                guard cid != 0 else { return nil }
                // A non-managed application Space at level 0, independent of
                // desktop transitions. Window levels continue to apply normally.
                // API reference: https://github.com/starkwm/sbar/blob/main/Sources/SbarCore/Windowing/BarSpace.swift
                let space = create(cid, 1, nil)
                guard space != 0 else { return nil }
                setLevel(cid, space, 0)
                show(cid, [NSNumber(value: space)] as CFArray)
                return space
            },
            placeWindow: { window, space in
                let cid = connection()
                show(cid, [NSNumber(value: space)] as CFArray)
                // Remove ordinary Space memberships as we attach the panel.
                place(cid, space, [NSNumber(value: window)] as CFArray, 0x7)
            },
            windowSpaces: { window in
                // Include application/system Spaces (0x8), not only user
                // desktop/fullscreen Spaces (0x7), in the readback.
                guard let result = memberships(connection(), 0xF, [NSNumber(value: window)] as CFArray)?.takeRetainedValue()
                    as? [NSNumber] else { return nil }
                return result.map(\.uint64Value)
            },
            destroy: { space in
                let cid = connection()
                hide(cid, [NSNumber(value: space)] as CFArray)
                destroy(cid, space)
            }
        )
    }()
}
