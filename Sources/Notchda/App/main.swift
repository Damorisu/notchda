import AppKit
import Darwin

if CommandLine.arguments.contains("--qa-scene"), QASceneOptions.parse(CommandLine.arguments) == nil {
    fputs("usage: Notchda --qa-scene <collapsed|home|media|shelf-files|shelf-clips|devices> [--backdrop none|light|dark|art] [--duration seconds]\n", stderr)
    Darwin.exit(2)
}

if CommandLine.arguments.contains("--readme-demo"),
   !ReadmeDemo.validArguments(CommandLine.arguments) {
    fputs("usage: Notchda --readme-demo <media|volume|tabs|controls|shelf|calendar|devices|viz> [--glass-backdrop <glass|visual>] [--dry-timeline] [--no-backdrop]\n", stderr)
    Darwin.exit(2)
}

if CommandLine.arguments.contains("--dry-timeline"),
   let index = CommandLine.arguments.firstIndex(of: "--readme-demo"),
   let scene = ReadmeDemoScene(rawValue: CommandLine.arguments[index + 1]) {
    ReadmeDemo.printTimeline(scene: scene, backdrop: !CommandLine.arguments.contains("--no-backdrop"))
    Darwin.exit(0)
} else if CommandLine.arguments.contains("--screen-info") {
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
    if CommandLine.arguments.contains("--motion-audit"), NSScreen.screens.isEmpty {
        fputs("MOTION unavailable reason=no-display\n", stderr)
        Darwin.exit(1)
    }
    let application = NSApplication.shared
    let delegate = AppDelegate()
    application.delegate = delegate
    application.run()
}
