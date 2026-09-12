import AppKit
import Darwin

if CommandLine.arguments.contains("--screen-info") {
    Darwin.exit(Diagnostics.printScreenInfo())
} else if CommandLine.arguments.contains("--media-check") {
    Darwin.exit(Diagnostics.checkMediaRemote())
} else if CommandLine.arguments.contains("--now-playing-info") {
    Darwin.exit(Diagnostics.printNowPlayingInfo())
} else if CommandLine.arguments.contains("--self-check") {
    Darwin.exit(SelfCheck.run())
} else {
    let application = NSApplication.shared
    let delegate = AppDelegate()
    application.delegate = delegate
    application.run()
}
