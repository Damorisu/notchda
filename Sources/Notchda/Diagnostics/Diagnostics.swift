import AppKit
import Foundation

enum Diagnostics {
    static func checkStationaryPanelSpace() -> Int32 {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        // An unordered test window exercises WindowServer membership without
        // displaying anything or accessing another application's content.
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 40, height: 20),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let space = StationaryPanelSpace()
        defer {
            panel.close()
            space.stop()
        }
        let attached = space.attach(windowNumber: panel.windowNumber)
        let firstIdentifier = space.identifier
        let reused = space.attach(windowNumber: panel.windowNumber)
            && space.identifier == firstIdentifier
        panel.setFrame(NSRect(x: 100, y: 100, width: 255, height: 32), display: false)
        let survivesResize = firstIdentifier.map { space.windowSpaces(windowNumber: panel.windowNumber) == [$0] } ?? false
        guard attached && reused && survivesResize else {
            fputs("SPACES-CHECK FAILED: independent panel membership unavailable window=\(panel.windowNumber) space=\(String(describing: space.identifier)) memberships=\(String(describing: space.windowSpaces(windowNumber: panel.windowNumber)))\n", stderr)
            return 1
        }
        print("SPACES-CHECK PASSED membership=independent ordinaryDesktopCopies=0 reused=true resize=true")
        return 0
    }

    static func printScreenInfo() -> Int32 {
        _ = NSApplication.shared
        guard !NSScreen.screens.isEmpty else {
            fputs("No displays reported by WindowServer.\n", stderr)
            return 1
        }

        for (index, screen) in NSScreen.screens.enumerated() {
            let geometry = NotchGeometry.read(from: screen)
            print(
                "screen=\(index) name=\(screen.localizedName) " +
                "frame=\(screen.frame.debugDescription) safeTop=\(screen.safeAreaInsets.top) " +
                "left=\(String(describing: screen.auxiliaryTopLeftArea)) " +
                "right=\(String(describing: screen.auxiliaryTopRightArea)) " +
                "notch=\(geometry.physicalNotchWidth)x\(geometry.physicalNotchHeight) " +
                "scale=\(screen.backingScaleFactor) " +
                "captureX=\(Int(screen.frame.minX)) " +
                "captureY=\(Int((NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY) - screen.frame.maxY)) " +
                "screenWidth=\(Int(screen.frame.width))"
            )
        }
        return 0
    }

    static func checkMediaRemote() -> Int32 {
        let status = NowPlayingService.runAdapterSelfTest()
        if status == 0 {
            print("MEDIA-CHECK PASSED adapter=ready")
        } else {
            fputs("MEDIA-CHECK FAILED: adapter status \(status)\n", stderr)
        }
        return status
    }

    static func printNowPlayingInfo() -> Int32 {
        let service = NowPlayingService()
        let deadline = Date().addingTimeInterval(4)
        while Date() < deadline {
            if let track = service.track {
                print(
                    "source=\(track.sourceName) playing=\(track.isPlaying) " +
                    "title=\(track.title) artist=\(track.artist) artwork=\(track.artwork != nil)"
                )
                service.stop()
                return 0
            }
            _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.1))
        }

        service.stop()
        print("source=none playing=false")
        return 0
    }
}
