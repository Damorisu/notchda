import AppKit
import QuartzCore
import SwiftUI

/// Main-run-loop display callbacks measure delivered frames, including main-thread stalls.
/// This is not a substitute for compositor/GPU hitch measurements from an attached trace.
final class MotionAudit: NSObject {
    private let model: AppState

    init(model: AppState) {
        self.model = model
        super.init()
    }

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
    private var prepareMaximum = 0.0

    private var busyObservers: [CFRunLoopObserver] = []
    private var mainBusyStart = 0.0
    private var mainBusyTotal = 0.0
    private var mainBusyCycles = 0
    private var mainBusyMax = 0.0

    // Measure awake main-run-loop wall time, including layout and CA observers.
    // The first partial cycle starts at the actual animation boundary;
    // subsequent cycles span afterWaiting (first) through beforeWaiting (last).
    // This excludes sleeping and GPU execution, but includes synchronous waits.
    private func startBusyMeasurement() {
        mainBusyTotal = 0
        mainBusyCycles = 0
        mainBusyMax = 0
        mainBusyStart = CACurrentMediaTime()
        let begin = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.afterWaiting.rawValue, true, CFIndex.min) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.mainBusyStart = CACurrentMediaTime() }
        }!
        let end = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, CFIndex.max) { [weak self] _, _ in
            MainActor.assumeIsolated {
                guard let self, self.mainBusyStart > 0 else { return }
                let busy = CACurrentMediaTime() - self.mainBusyStart
                self.mainBusyTotal += busy
                self.mainBusyMax = max(self.mainBusyMax, busy)
                self.mainBusyCycles += 1
                self.mainBusyStart = 0
            }
        }!
        busyObservers = [begin, end]
        for observer in busyObservers { CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes) }
    }

    private func stopBusyMeasurement() {
        for observer in busyObservers { CFRunLoopObserverInvalidate(observer) }
        busyObservers = []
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
        start = 0
        let requested = CACurrentMediaTime()
        var prepare = 0.0
        PreparedMotionSignal.animationWillStart = { [weak self] in
            guard let self, self.start == 0 else { return }
            PreparedMotionSignal.animationWillStart = nil
            self.start = CACurrentMediaTime()
            prepare = self.start - requested
            self.previous = self.start
            self.link?.add(to: .main, forMode: .common)
            self.startBusyMeasurement()
        }
        action()
        let deadline = requested + 2
        while start == 0, CACurrentMediaTime() < deadline {
            try? await Task.sleep(for: .milliseconds(1))
        }
        guard start > 0 else {
            PreparedMotionSignal.animationWillStart = nil
            link?.invalidate()
            link = nil
            print("MOTION \(name) ERROR animation-start boundary missing presentation=\(model.presentation) activeTab=\(model.activeTab) presentedTab=\(model.presentedTab) devices=\(model.hardware.showsAudioDevices)")
            fflush(stdout)
            return
        }
        prepareMaximum = max(prepareMaximum, prepare * 1000)
        // Fixed maximum window includes the full spring tail, identically for every run.
        try? await Task.sleep(for: .milliseconds(800))
        stopBusyMeasurement()
        link?.invalidate()
        link = nil
        let late = intervals.filter { $0 > nominal * 1.5 }.count
        let long = intervals.filter { $0 > 0.033 }.count
        let maxMS = (intervals.max() ?? 0) * 1000
        totalFrames += intervals.count; totalLate += late; totalLong += long
        maximum = max(maximum, maxMS)
        print(String(format: "MOTION %@ prepare=%.2fms frames=%d late=%d(>1.5×interval) long=%d(>33ms) max=%.2fms first=%.2fms mainBusyMax=%.2fms mainBusySum=%.2fms mainBusyCycles=%d", name, prepare * 1000, intervals.count, late, long, maxMS, first * 1000, mainBusyMax * 1000, mainBusyTotal * 1000, mainBusyCycles))
        fflush(stdout)
        try? await Task.sleep(for: .milliseconds(150))
    }

    static func run(model: AppState) {
        print("MOTION transitionThrottle=on")
        model.acceptsPointerHover = false
        model.isReadmeDemo = false
        model.presentation = .collapsed
        model.activeTab = .home
        Task {
            let audit = MotionAudit(model: model)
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
            print(String(format: "MOTION summary frames=%d late=%d long=%d max=%.2fms prepareMax=%.2fms", audit.totalFrames, audit.totalLate, audit.totalLong, audit.maximum, audit.prepareMaximum))
            fflush(stdout)
            NSApp.terminate(nil)
        }
    }
}
