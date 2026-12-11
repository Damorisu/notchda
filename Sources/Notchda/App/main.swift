import AppKit
import Darwin

if let index = CommandLine.arguments.firstIndex(of: "--readme-demo"),
   (index + 1 >= CommandLine.arguments.count
    || !ReadmeDemoScene.allCases.map(\.rawValue).contains(CommandLine.arguments[index + 1])
    || index + 2 != CommandLine.arguments.count) {
    fputs("usage: Notchda --readme-demo <media|volume|tabs|controls|shelf>\n", stderr)
    Darwin.exit(2)
}

if CommandLine.arguments.contains("--screen-info") {
    Darwin.exit(Diagnostics.printScreenInfo())
} else if CommandLine.arguments.contains("--spaces-check") {
    Darwin.exit(Diagnostics.checkStationaryPanelSpace())
} else if CommandLine.arguments.contains("--media-check") {
    Darwin.exit(Diagnostics.checkMediaRemote())
} else if CommandLine.arguments.contains("--now-playing-info") {
    Darwin.exit(Diagnostics.printNowPlayingInfo())
} else if CommandLine.arguments.contains("--self-check") {
    Darwin.exit(SelfCheck.run())
} else if let idx = CommandLine.arguments.firstIndex(of: "--visual-audit"),
          idx + 1 < CommandLine.arguments.count {
    let dir = CommandLine.arguments[idx + 1]
    Darwin.exit(MainActor.assumeIsolated { VisualAudit.run(outputDirectoryPath: dir) })
} else {
    let application = NSApplication.shared
    let delegate = AppDelegate()
    application.delegate = delegate
    application.run()
}
