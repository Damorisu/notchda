import AppKit
import Foundation

enum Diagnostics {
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
                "scale=\(screen.backingScaleFactor)"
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
