import AppKit
import Darwin
import QuartzCore

/// Measures this process with real services running and prevents hover from
/// changing the measured state. Never logs media metadata or changes playback.
enum PerformanceAudit {
    static func run(model: AppState) {
        model.acceptsPointerHover = false
        measure(model: model, expanded: false) {
            measure(model: model, expanded: true) {
                NSApp.terminate(nil)
            }
        }
    }

    private static func measure(model: AppState, expanded: Bool, completion: @escaping () -> Void) {
        model.activeTab = .media
        model.setAnimationPreviewExpanded(expanded)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            let renderer = NotchMetalFlowingGradientRenderer.shared
            let start = cpuSeconds()
            let startedAt = CACurrentMediaTime()
            let gpuFrames = renderer.presentedFrameCount
            let imageFrames = renderer.imageFrameCount
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
                let wall = CACurrentMediaTime() - startedAt
                let cpu = max(0, cpuSeconds() - start) / max(wall, 0.001) * 100
                let bars = NSApp.windows.reduce(0) { total, window in
                    total + (window.contentView.map(animatedBarCount(in:)) ?? 0)
                }
                let stateValid = model.presentation.usesExpandedLayout == expanded
                    && model.nowPlaying.isPlaying
                    && (expanded || model.collapsedActivity == .music)
                print(String(format: "PERFORMANCE state=%@ valid=%@ cpu=%.2f%% seconds=%.2f animatedBars=%d gpuFrames=%d imageReadbacks=%d",
                             expanded ? "expanded-media" : "collapsed-music", stateValid.description,
                             cpu, wall, bars, renderer.presentedFrameCount - gpuFrames,
                             renderer.imageFrameCount - imageFrames))
                fflush(stdout)
                completion()
            }
        }
    }

    private static func animatedBarCount(in view: NSView) -> Int {
        (view as? WaveformLayerView)?.animatedBarCount
            ?? view.subviews.reduce(0) { $0 + animatedBarCount(in: $1) }
    }

    private static func cpuSeconds() -> Double {
        var usage = rusage()
        guard getrusage(RUSAGE_SELF, &usage) == 0 else { return 0 }
        return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
            + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1_000_000
    }
}
