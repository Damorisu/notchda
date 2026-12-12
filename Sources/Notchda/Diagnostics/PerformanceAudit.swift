import AppKit
import Darwin
import QuartzCore

/// Measures a deterministic in-memory media fixture and prevents hover from
/// changing the measured state. Never logs media metadata or changes playback.
enum PerformanceAudit {
    static func run(model: AppState) {
        model.acceptsPointerHover = false
        Task {
            for style in AudioVisualizationStyle.allCases {
                model.settings.visualizationStyle = style
                await measure(model: model, expanded: false)
                await measure(model: model, expanded: true)
            }
            await measureHome(model: model)
            NSApp.terminate(nil)
        }
    }

    private static func measure(model: AppState, expanded: Bool) async {
        model.activeTab = .media
        model.setAnimationPreviewExpanded(expanded)
        try? await Task.sleep(for: .seconds(3))

        let initialFrames = frameCount()
        let start = cpuSeconds()
        let startedAt = CACurrentMediaTime()
        try? await Task.sleep(for: .seconds(8))
        let wall = CACurrentMediaTime() - startedAt
        let cpu = max(0, cpuSeconds() - start) / max(wall, 0.001) * 100
        let bars = NSApp.windows.reduce(0) { total, window in
            total + (window.contentView.map(animatedBarCount(in:)) ?? 0)
        }
        let frames = max(0, frameCount() - initialFrames)
        let stateValid = model.presentation.usesExpandedLayout == expanded
            && model.nowPlaying.isPlaying && bars == (expanded ? 14 : 6)
            && Double(frames) / wall >= 24 && Double(frames) / wall <= 36
            && (expanded || model.collapsedActivity == .music)
        print(String(format: "PERFORMANCE style=%@ source=synthetic state=%@ valid=%@ cpu=%.2f%% seconds=%.2f animatedBars=%d renderedFrames=%d fps=%.1f",
                     model.settings.visualizationStyle.rawValue, expanded ? "expanded-media" : "collapsed-music", stateValid.description,
                     cpu, wall, bars, frames, Double(frames) / wall))
        if !stateValid {
            func report(_ view: NSView) {
                if let graph = view as? WaveformLayerView { print("PERFORMANCE stopped: \(graph.motionStatus)") }
                view.subviews.forEach(report)
            }
            NSApp.windows.forEach { if let view = $0.contentView { report(view) } }
        }
        fflush(stdout)
    }

    private static func measureHome(model: AppState) async {
        model.activeTab = .home
        model.setAnimationPreviewExpanded(true)
        try? await Task.sleep(for: .seconds(3))
        let start = cpuSeconds()
        let startedAt = CACurrentMediaTime()
        let frames = frameCount()
        try? await Task.sleep(for: .seconds(8))
        let wall = CACurrentMediaTime() - startedAt
        let cpu = max(0, cpuSeconds() - start) / max(wall, 0.001) * 100
        let valid = model.presentation.usesExpandedLayout && model.activeTab == .home && frameCount() == frames
        print(String(format: "PERFORMANCE state=expanded-home valid=%@ cpu=%.2f%% seconds=%.2f renderedFrames=%d", valid.description, cpu, wall, frameCount() - frames))
        fflush(stdout)
    }

    private static func animatedBarCount(in view: NSView) -> Int {
        (view as? WaveformLayerView)?.animatedBarCount
            ?? view.subviews.reduce(0) { $0 + animatedBarCount(in: $1) }
    }

    private static func frameCount() -> Int {
        WaveformLayerView.totalRenderedFrameCount
    }

    private static func cpuSeconds() -> Double {
        var usage = rusage()
        guard getrusage(RUSAGE_SELF, &usage) == 0 else { return 0 }
        return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
            + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1_000_000
    }
}
