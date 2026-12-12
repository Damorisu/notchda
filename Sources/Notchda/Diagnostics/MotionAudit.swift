import AppKit
import QuartzCore
import SwiftUI

/// Main-run-loop display callbacks measure delivered frames, including main-thread stalls.
/// This is not a substitute for compositor/GPU hitch measurements from an attached trace.
final class MotionAudit: NSObject {
    private var link: CADisplayLink?
    private var start = 0.0
    private var previous = 0.0
    private var intervals: [Double] = []
    private var first = 0.0
    private var nominal = 1.0 / 60
    private var totalFrames = 0
    private var totalLate = 0
    private var totalLong = 0
    private var maximum = 0.0

    private var commitObservers: [CFRunLoopObserver] = []
    private var commitWindowStart = 0.0
    private var commitWindowTotal = 0.0
    private var commitWindows = 0

    // Bracket beforeWaiting observers, including Core Animation's implicit commit.
    // This is main-thread wall time, also including other beforeWaiting observers;
    // it excludes GPU execution and is not an exact CA-only CPU measurement.
    private func startCommitMeasurement() {
        commitWindowTotal = 0
        commitWindows = 0
        commitWindowStart = 0
        let activities = CFRunLoopActivity.beforeWaiting.rawValue
        let begin = CFRunLoopObserverCreateWithHandler(nil, activities, true, CFIndex.min) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.commitWindowStart = CACurrentMediaTime() }
        }!
        let end = CFRunLoopObserverCreateWithHandler(nil, activities, true, CFIndex.max) { [weak self] _, _ in
            MainActor.assumeIsolated {
                guard let self, self.commitWindowStart > 0 else { return }
                self.commitWindowTotal += CACurrentMediaTime() - self.commitWindowStart
                self.commitWindows += 1
                self.commitWindowStart = 0
            }
        }!
        commitObservers = [begin, end]
        for observer in commitObservers { CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes) }
    }

    private func stopCommitMeasurement() {
        for observer in commitObservers { CFRunLoopObserverInvalidate(observer) }
        commitObservers = []
    }

    @objc private func frame(_ sender: CADisplayLink) {
        let now = CACurrentMediaTime()
        if first == 0 { first = now - start }
        intervals.append(now - previous)
        previous = now
    }

    private func measure(_ name: String, action: () -> Void) async {
        guard let screen = NSScreen.main else { return }
        nominal = 1 / Double(max(1, screen.maximumFramesPerSecond))
        intervals = []
        first = 0
        link = screen.displayLink(target: self, selector: #selector(frame(_:)))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: Float(1 / nominal), maximum: Float(1 / nominal), preferred: Float(1 / nominal))
        start = CACurrentMediaTime()
        previous = start
        link?.add(to: .main, forMode: .common)
        startCommitMeasurement()
        action()
        // Fixed maximum window includes the full spring tail, identically for every run.
        try? await Task.sleep(for: .milliseconds(800))
        stopCommitMeasurement()
        link?.invalidate()
        link = nil
        let late = intervals.filter { $0 > nominal * 1.5 }.count
        let long = intervals.filter { $0 > 0.033 }.count
        let maxMS = (intervals.max() ?? 0) * 1000
        totalFrames += intervals.count; totalLate += late; totalLong += long
        maximum = max(maximum, maxMS)
        print(String(format: "MOTION %@ frames=%d late=%d(>1.5×interval) long=%d(>33ms) max=%.2fms first=%.2fms commitWindowSum=%.2fms commitWindows=%d", name, intervals.count, late, long, maxMS, first * 1000, commitWindowTotal * 1000, commitWindows))
        fflush(stdout)
        try? await Task.sleep(for: .milliseconds(150))
    }

    static func run(model: AppState) {
        model.acceptsPointerHover = false
        model.isReadmeDemo = false
        model.presentation = .collapsed
        model.activeTab = .home
        Task {
            let audit = MotionAudit()
            // Permit attaching a profiler before the first expansion.
            try? await Task.sleep(for: .seconds(3))
            for round in 1...3 {
                await audit.measure("r\(round)-expand-home") { model.setAnimationPreviewExpanded(true) }
                for tab: IslandExpandedTab in [.media, .shelf, .home] {
                    await audit.measure("r\(round)-tab-\(tab)") {
                        withAnimation(IslandDesignTokens.spring) { model.activeTab = tab }
                    }
                }
                await audit.measure("r\(round)-open-files") {
                    withAnimation(IslandDesignTokens.spring) { model.activeTab = .shelf; model.shelfSubMode = .files }
                }
                await audit.measure("r\(round)-files-clips") {
                    withAnimation(IslandDesignTokens.spring) { model.shelfSubMode = .clipboard }
                }
                await audit.measure("r\(round)-clips-files") {
                    withAnimation(IslandDesignTokens.spring) { model.shelfSubMode = .files }
                }
                await audit.measure("r\(round)-open-media") {
                    withAnimation(IslandDesignTokens.spring) { model.activeTab = .media }
                }
                await audit.measure("r\(round)-devices-open") {
                    withAnimation(IslandDesignTokens.spring) { model.hardware.showsAudioDevices = true }
                }
                await audit.measure("r\(round)-devices-close") {
                    withAnimation(IslandDesignTokens.spring) { model.hardware.showsAudioDevices = false }
                }
                await audit.measure("r\(round)-collapse") { model.collapse() }
                model.activeTab = .home
            }
            print(String(format: "MOTION summary frames=%d late=%d long=%d max=%.2fms", audit.totalFrames, audit.totalLate, audit.totalLong, audit.maximum))
            fflush(stdout)
            NSApp.terminate(nil)
        }
    }
}
