import AppKit
import QuartzCore
import SwiftUI

/// Analytical critically-damped spring state for a single 1D axis (`width` or `height`)
/// that preserves position and velocity across mid-flight target reversals.
struct CriticallyDampedAxisSpring: Equatable {
    var value: Double
    var velocity: Double = 0.0
    var target: Double

    init(value: Double, target: Double? = nil, velocity: Double = 0.0) {
        self.value = value
        self.target = target ?? value
        self.velocity = velocity
    }

    var isSettled: Bool {
        abs(target - value) < 0.25 && abs(velocity) < 3.0
    }

    mutating func step(dt: Double, response: Double) -> Double {
        let clampedDt = min(max(dt, 1.0 / 240.0), 0.050)
        let omega = (2.0 * .pi) / max(0.06, response)
        let displacement = value - target
        let expTerm = exp(-omega * clampedDt)
        let nextDisplacement = (displacement + (velocity + omega * displacement) * clampedDt) * expTerm
        let nextVelocity = (velocity - (velocity + omega * displacement) * omega * clampedDt) * expTerm

        value = target + nextDisplacement
        velocity = nextVelocity

        if isSettled {
            value = target
            velocity = 0.0
        }
        return value
    }
}

/// Coordinates top-anchored (`maxY`), horizontally centered (`midX`) panel frame transitions
/// with continuous velocity across hover reversals and tab height changes.
struct PanelFrameSpringAnimator {
    private(set) var widthSpring: CriticallyDampedAxisSpring
    private(set) var heightSpring: CriticallyDampedAxisSpring
    private(set) var targetFrame: NSRect
    private(set) var widthResponse: Double = 0.20
    private(set) var heightResponse: Double = 0.22

    init(initialFrame: NSRect) {
        self.widthSpring = CriticallyDampedAxisSpring(value: initialFrame.width, target: initialFrame.width)
        self.heightSpring = CriticallyDampedAxisSpring(value: initialFrame.height, target: initialFrame.height)
        self.targetFrame = initialFrame
    }

    var isSettled: Bool {
        widthSpring.isSettled && heightSpring.isSettled
    }

    var currentFrame: NSRect {
        let w = max(40.0, widthSpring.value)
        let h = max(20.0, heightSpring.value)
        return NSRect(
            x: targetFrame.midX - w * 0.5,
            y: targetFrame.maxY - h,
            width: w,
            height: h
        )
    }

    mutating func snap(to frame: NSRect) {
        targetFrame = frame
        widthSpring = CriticallyDampedAxisSpring(value: frame.width, target: frame.width, velocity: 0)
        heightSpring = CriticallyDampedAxisSpring(value: frame.height, target: frame.height, velocity: 0)
    }

    mutating func retarget(to frame: NSRect, targetExpanded: Bool) {
        let currentW = widthSpring.value
        let currentH = heightSpring.value
        let dW = abs(frame.width - currentW)
        let dH = abs(frame.height - currentH)

        targetFrame = frame
        widthSpring.target = frame.width
        heightSpring.target = frame.height

        if dW > 2 && dH < 2 {
            // Compact wing expansion/contraction (~200ms)
            widthResponse = 0.19
            heightResponse = 0.19
        } else if targetExpanded && dW < 2 && dH > 2 {
            // Expanded tab switch height change (~200ms)
            widthResponse = 0.18
            heightResponse = 0.19
        } else if targetExpanded {
            // Collapsed -> Expanded (~240ms): width leads slightly out of the notch
            widthResponse = 0.19
            heightResponse = 0.23
        } else {
            // Expanded -> Collapsed (~200ms): height tucks up first into the notch
            widthResponse = 0.20
            heightResponse = 0.17
        }
    }

    mutating func step(dt: Double) -> NSRect {
        _ = widthSpring.step(dt: dt, response: widthResponse)
        _ = heightSpring.step(dt: dt, response: heightResponse)
        if isSettled {
            return targetFrame
        }
        return currentFrame
    }
}

/// Captures frame-to-frame interval telemetry for motion smoothness verification (`mean FPS`, `p95`, `long frames`).
final class FramePacingTelemetry {
    private let lock = NSLock()
    private var lastTimestamp: TimeInterval?
    private var intervalsMs: [Double] = []

    func reset() {
        lock.lock()
        defer { lock.unlock() }
        lastTimestamp = nil
        intervalsMs.removeAll(keepingCapacity: true)
    }

    func recordFrame(timestamp: TimeInterval = CACurrentMediaTime()) {
        lock.lock()
        defer { lock.unlock() }
        if let last = lastTimestamp {
            let deltaMs = (timestamp - last) * 1000.0
            if deltaMs >= 1.0 && deltaMs <= 250.0 {
                intervalsMs.append(deltaMs)
                if intervalsMs.count > 2_000 {
                    intervalsMs.removeFirst(intervalsMs.count - 2_000)
                }
            }
        }
        lastTimestamp = timestamp
    }

    struct Summary: Equatable {
        let sampleCount: Int
        let meanIntervalMs: Double
        let meanFPS: Double
        let p95IntervalMs: Double
        let longFrameCount: Int
    }

    func summary() -> Summary {
        lock.lock()
        let samples = intervalsMs
        lock.unlock()

        guard !samples.isEmpty else {
            return Summary(sampleCount: 0, meanIntervalMs: 16.67, meanFPS: 60.0, p95IntervalMs: 16.67, longFrameCount: 0)
        }
        let sum = samples.reduce(0.0, +)
        let meanMs = sum / Double(samples.count)
        let sorted = samples.sorted()
        let p95Index = min(sorted.count - 1, max(0, Int((Double(sorted.count - 1) * 0.95).rounded())))
        let p95Ms = sorted[p95Index]
        let longFrames = samples.filter { $0 > 24.0 }.count
        return Summary(
            sampleCount: samples.count,
            meanIntervalMs: meanMs,
            meanFPS: meanMs > 0 ? 1000.0 / meanMs : 60.0,
            p95IntervalMs: p95Ms,
            longFrameCount: longFrames
        )
    }
}

/// Turns a two-finger trackpad gesture into at most one adjacent-tab switch.
/// Pure so the threshold and axis rules are testable without events.
struct TabSwipeTracker {
    enum Axis: Equatable {
        case undecided
        case horizontal
        case vertical
    }

    /// Horizontal finger travel needed to switch tabs.
    static let threshold: CGFloat = 40
    /// Travel after which the gesture commits to one axis.
    static let axisLockDistance: CGFloat = 8

    private(set) var axis: Axis = .undecided
    private var travelX: CGFloat = 0
    private var travelY: CGFloat = 0
    private var hasSwitched = false

    /// `fingerDeltaX` is finger travel (positive is rightward). Returns +1
    /// (next tab, fingers moving left) or -1 once per gesture. Momentum,
    /// mouse wheels and vertical-dominant gestures never switch.
    mutating func consume(
        phase: NSEvent.Phase,
        momentumPhase: NSEvent.Phase,
        fingerDeltaX: CGFloat,
        deltaY: CGFloat
    ) -> Int? {
        guard momentumPhase.isEmpty, !phase.isEmpty else { return nil }
        if phase.contains(.began) || phase.contains(.mayBegin) { reset() }
        if phase.contains(.ended) || phase.contains(.cancelled) {
            reset()
            return nil
        }
        guard fingerDeltaX.isFinite, deltaY.isFinite else { return nil }

        travelX += fingerDeltaX
        travelY += deltaY
        if axis == .undecided, hypot(travelX, travelY) >= Self.axisLockDistance {
            axis = abs(travelX) > abs(travelY) ? .horizontal : .vertical
        }
        guard axis == .horizontal, !hasSwitched, abs(travelX) >= Self.threshold else { return nil }
        hasSwitched = true
        return travelX < 0 ? 1 : -1
    }

    mutating func reset() {
        axis = .undecided
        travelX = 0
        travelY = 0
        hasSwitched = false
    }
}

final class NotchPanel: NSPanel {
    var keyInputAllowed = false
    override var canBecomeKey: Bool { keyInputAllowed }
    override var canBecomeMain: Bool { false }
}

private struct PanelLayoutInput: Equatable {
    let presentation: IslandPresentation
    let geometry: NotchGeometry
    let activity: CollapsedNotchActivity
    let activeTab: IslandExpandedTab
}

final class NotchPanelController: NSObject {
    private let model: AppState
    private let panel: NotchPanel
    private let stationarySpace = StationaryPanelSpace()
    private var panelObservations: [ObservationLoop] = []
    private var observers: [Task<Void, Never>] = []
    private var localClickMonitor: Any?
    private var globalClickMonitor: Any?
    private var localKeyMonitor: Any?
    private var globalKeyMonitor: Any?
    private var globalMouseDownMonitor: Any?
    private var localMouseDownMonitor: Any?
    private var globalDragMonitor: Any?
    private var localDragMonitor: Any?
    private var globalMouseUpMonitor: Any?
    private var localMouseUpMonitor: Any?
    private var localScrollMonitor: Any?
    private var tabSwipe = TabSwipeTracker()
    private var volumeScroll = ControlScrollAccumulator()
    private var scrollOwnership = PanelScrollOwnership()
    private var dragChangeCountAtMouseDown = NSPasteboard(name: .drag).changeCount
    private var activeDragSessionHasFiles = false
    private var isExpandedForDrag = false

    private var springAnimator: PanelFrameSpringAnimator
    private var displayLink: CADisplayLink?
    private var fallbackAnimationTimer: Timer?
    private var lastAnimationTickTime: TimeInterval?

    init(model: AppState) {
        self.model = model
        let initialFrame = NotchGeometry.fallback.panelFrame(for: .collapsed)
        self.springAnimator = PanelFrameSpringAnimator(initialFrame: initialFrame)
        self.panel = NotchPanel(
            contentRect: initialFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        super.init()

        configurePanel()
        observeChanges()
        refreshTargetScreen(animated: false)
    }

    func show() {
        refreshTargetScreen(animated: false)
        panel.orderFrontRegardless()
        stationarySpace.attach(windowNumber: panel.windowNumber)
    }

    /// Explicit teardown; the controller otherwise lives for the whole process.
    func shutdown() {
        stopFrameAnimationDrivers()
        panel.orderOut(nil)
        panel.close()
        stationarySpace.stop()
        observers.forEach { $0.cancel() }
        observers.removeAll()
        panelObservations.removeAll()
        if let localClickMonitor { NSEvent.removeMonitor(localClickMonitor) }
        if let globalClickMonitor { NSEvent.removeMonitor(globalClickMonitor) }
        if let localKeyMonitor { NSEvent.removeMonitor(localKeyMonitor) }
        if let globalKeyMonitor { NSEvent.removeMonitor(globalKeyMonitor) }
        if let globalMouseDownMonitor { NSEvent.removeMonitor(globalMouseDownMonitor) }
        if let localMouseDownMonitor { NSEvent.removeMonitor(localMouseDownMonitor) }
        if let globalDragMonitor { NSEvent.removeMonitor(globalDragMonitor) }
        if let localDragMonitor { NSEvent.removeMonitor(localDragMonitor) }
        if let globalMouseUpMonitor { NSEvent.removeMonitor(globalMouseUpMonitor) }
        if let localMouseUpMonitor { NSEvent.removeMonitor(localMouseUpMonitor) }
        if let localScrollMonitor { NSEvent.removeMonitor(localScrollMonitor) }
    }

    private func configurePanel() {
        let hostingView = FirstMouseHostingView(rootView: IslandRootView(model: model))
        hostingView.sizingOptions = []
        hostingView.frame = NSRect(origin: .zero, size: panel.contentLayoutRect.size)
        hostingView.autoresizingMask = [.width, .height]
        hostingView.wantsLayer = true
        hostingView.layer?.masksToBounds = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hostingView
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovable = false
        panel.isMovableByWindowBackground = false
        panel.acceptsMouseMovedEvents = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.isFloatingPanel = true
        panel.animationBehavior = .none
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .canJoinAllApplications,
            .ignoresCycle
        ]
        panel.contentView?.layer?.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
        panel.registerForDraggedTypes([.fileURL])
    }

    private func observeChanges() {
        panelObservations.append(Notchda.observe({ [model] in
            PanelLayoutInput(
                presentation: model.presentation,
                geometry: model.geometry,
                activity: model.collapsedActivity,
                activeTab: model.activeTab
            )
        }) { [weak self] input in
            guard let self else { return }
            let presentation = input.presentation
            self.panel.keyInputAllowed = PanelKeyPolicy.allows(textInput: self.panel.firstResponder is NSTextView, timerEditing: self.model.timer.isEditingTimeText, keyboardNavigation: self.model.keyboardNavigation)
            if presentation == .collapsed, self.panel.isKeyWindow {
                self.panel.makeFirstResponder(nil)
                self.panel.resignKey()
            }
            self.setPanelFrame(
                input.geometry.panelFrame(for: presentation, activity: input.activity, activeTab: input.activeTab),
                animated: true,
                targetExpanded: presentation.usesExpandedLayout
            )
            self.updateGlobalClickMonitor(presentation: presentation)
        })

        panelObservations.append(Notchda.observe({ [settings = model.settings] in settings.screenPolicy }, initial: false) { [weak self] _ in
            self?.refreshTargetScreen(animated: true)
            self?.updateGlobalClickMonitor()
        })

        observers.append(observeNotifications(NSApplication.didChangeScreenParametersNotification) { [weak self] in
            self?.refreshTargetScreen(animated: false)
            if let self { self.stationarySpace.attach(windowNumber: self.panel.windowNumber) }
            self?.model.nowPlaying.restart()
        })

        observers.append(observeNotifications(NSWorkspace.didWakeNotification, on: NSWorkspace.shared.notificationCenter) { [weak self] in
            self?.model.nowPlaying.restart()
            self?.refreshTargetScreen(animated: false)
            if let self { self.stationarySpace.attach(windowNumber: self.panel.windowNumber) }
        })

        observers.append(observeNotifications(NSWorkspace.activeSpaceDidChangeNotification, on: NSWorkspace.shared.notificationCenter) { [weak self] in
            guard let self else { return }
            // The destination Space should inherit hardware geometry, not a stale
            // expanded panel or a half-finished frame spring from the previous one.
            self.model.resetTransientInteractions()
            self.volumeScroll.reset()
            self.panel.makeFirstResponder(nil)
            self.refreshTargetScreen(animated: false)
            self.stationarySpace.attach(windowNumber: self.panel.windowNumber)
        })

        observers.append(observeNotifications(Notification.Name("com.apple.screenIsLocked"), on: DistributedNotificationCenter.default()) { [weak self] in
            self?.model.resetTransientInteractions()
            self?.volumeScroll.reset()
            self?.panel.makeFirstResponder(nil)
        })

        observers.append(observeNotifications(NSWorkspace.screensDidSleepNotification, on: NSWorkspace.shared.notificationCenter) { [weak self] in
            self?.stopFrameAnimationDrivers()
            self?.panel.orderOut(nil)
        })

        observers.append(observeNotifications(NSWorkspace.screensDidWakeNotification, on: NSWorkspace.shared.notificationCenter) { [weak self] in
            self?.show()
        })

        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
            [weak self] event in
            if let self, event.window === self.panel {
                let point = self.panel.contentView?.convert(event.locationInWindow, from: nil) ?? .zero
                var hit = self.panel.contentView?.hitTest(point)
                var textInput = false
                while let view = hit {
                    if view is NSTextField || view is NSTextView { textInput = true; break }
                    hit = view.superview
                }
                self.panel.keyInputAllowed = PanelKeyPolicy.allows(textInput: textInput, timerEditing: self.model.timer.isEditingTimeText, keyboardNavigation: false)
                if textInput { self.panel.makeKey() }
            }
            self?.model.keyboardNavigation = false
            self?.handleGlobalClick(at: NSEvent.mouseLocation)
            return event
        }

        updateGlobalClickMonitor()

        panelObservations.append(Notchda.observe({ [model] in model.timer.isEditingTimeText }) { [weak self] editing in
            guard let self, editing else { return }
            self.panel.keyInputAllowed = true
            self.panel.makeKey()
        })
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.model.presentation == .expanded,
                  [48, 125, 126, 36, 76].contains(event.keyCode) else { return }
            self.model.keyboardNavigation = true
            self.panel.keyInputAllowed = true
            self.panel.makeKey()
            NSApp.postEvent(event, atStart: false)
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.model.presentation == .expanded else { return event }
            if event.keyCode == 48 { self.model.keyboardNavigation = true; self.panel.keyInputAllowed = true; self.panel.makeKey() }
            if event.keyCode == 53 {
                if self.model.timer.isEditingTimeText {
                    self.model.timer.cancelTimeTextEditing()
                    return nil
                }
                self.model.collapse()
                return nil
            }
            if self.model.timer.isEditingTimeText && (event.keyCode == 36 || event.keyCode == 76) {
                _ = self.model.timer.commitTimeTextEditing(startImmediately: false)
                return nil
            }
            if self.model.activeTab == .shelf && self.model.shelfSubMode == .clipboard {
                switch event.keyCode {
                case 125: // Down arrow
                    self.model.clipboard.selectNextItem()
                    return nil
                case 126: // Up arrow
                    self.model.clipboard.selectPreviousItem()
                    return nil
                case 36, 76: // Return / Enter
                    if let item = self.model.clipboard.selectedItem {
                        if event.modifierFlags.contains(.option) || event.modifierFlags.contains(.command) {
                            self.model.clipboard.pasteItem(
                                item,
                                targetApplication: self.model.previousFrontmostApp,
                                collapseIslandHandler: { [weak self] in self?.model.collapse() }
                            )
                        } else {
                            self.model.clipboard.copyItemToClipboard(item)
                        }
                        return nil
                    }
                default:
                    break
                }
            }
            return event
        }

        globalMouseDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] _ in
            self?.handleGlobalMouseDown()
        }

        localMouseDownMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
            self?.handleGlobalMouseDown()
            return event
        }

        globalDragMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged]) { [weak self] _ in
            DispatchQueue.main.async {
                self?.handleGlobalDrag(at: NSEvent.mouseLocation)
            }
        }

        localDragMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDragged]) { [weak self] event in
            self?.handleGlobalDrag(at: NSEvent.mouseLocation)
            return event
        }

        globalMouseUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] _ in
            DispatchQueue.main.async {
                self?.handleGlobalMouseUp(at: NSEvent.mouseLocation)
            }
        }

        localMouseUpMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] event in
            self?.handleGlobalMouseUp(at: NSEvent.mouseLocation)
            return event
        }

        localScrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            self?.handleScrollWheel(event)
            return event
        }
    }

    /// Horizontal two-finger swipes move between tabs; on the media tab a
    /// vertical scroll changes the volume. Sliders keep their own scrolling.
    private func handleScrollWheel(_ event: NSEvent) {
        guard event.window === panel, model.presentation == .expanded else { return }
        let phase = event.phase
        let momentumPhase = event.momentumPhase
        let startsGesture = phase.contains(.began) || phase.contains(.mayBegin)
        let isWheel = phase.isEmpty && momentumPhase.isEmpty
        let yieldsToContent = scrollOwnership.yieldsToContent(
            phase: phase, momentumPhase: momentumPhase,
            pointerInScrollableContent: pointerOwnsScrolling(event),
            modalContentOpen: model.blocksGlobalScroll || panel.attachedSheet != nil
        )
        if startsGesture { volumeScroll.reset() }
        guard !yieldsToContent else {
            volumeScroll.reset()
            return
        }

        // Finger travel: with natural scrolling the deltas already follow the fingers.
        let fingerDeltaX = event.isDirectionInvertedFromDevice ? event.scrollingDeltaX : -event.scrollingDeltaX
        if let tab = tabSwipe.consume(
            phase: phase,
            momentumPhase: momentumPhase,
            fingerDeltaX: fingerDeltaX,
            deltaY: event.scrollingDeltaY
        ).flatMap(model.activeTab.adjacent) {
            withAnimation(IslandDesignTokens.spring) { model.activeTab = tab }
            return
        }

        guard model.activeTab == .media, isWheel || tabSwipe.axis != .horizontal else { return }
        if phase.contains(.ended) || phase.contains(.cancelled) {
            volumeScroll.reset()
        } else if let step = volumeScroll.consume(
            deltaX: event.scrollingDeltaX,
            deltaY: event.scrollingDeltaY,
            isPrecise: event.hasPreciseScrollingDeltas,
            isMomentum: !momentumPhase.isEmpty
        ) {
            model.stepVolumeFromScroll(by: step)
        }
    }

    /// Scrollable descendants own both axes, even at their document edges.
    private func pointerOwnsScrolling(_ event: NSEvent) -> Bool {
        guard let contentView = panel.contentView else { return false }
        let point = contentView.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow
        return PanelScrollOwnership.ownsScrolling(contentView.hitTest(point))
    }

    private func updateGlobalClickMonitor(presentation: IslandPresentation? = nil) {
        let activePresentation = presentation ?? model.presentation
        let shouldMonitor = activePresentation == .expanded || model.settings.screenPolicy == .activeDisplay
        if shouldMonitor, globalClickMonitor == nil {
            globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
                [weak self] _ in
                DispatchQueue.main.async {
                    self?.handleGlobalClick(at: NSEvent.mouseLocation)
                }
            }
        } else if !shouldMonitor, let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
    }

    private func handleGlobalClick(at point: NSPoint) {
        if model.presentation == .collapsed,
           panel.frame.contains(point),
           model.timer.isActive {
            model.openTimerControls()
            return
        }

        if model.settings.screenPolicy == .activeDisplay,
           model.presentation == .collapsed,
           !panel.frame.contains(point) {
            refreshTargetScreen(animated: true)
        }

        guard model.presentation == .expanded, !panel.frame.contains(point) else { return }
        model.keyboardNavigation = false
        if model.timer.isEditingTimeText {
            model.timer.cancelTimeTextEditing()
            panel.makeFirstResponder(nil)
        }
        model.collapse()
    }

    private func handleGlobalMouseDown() {
        dragChangeCountAtMouseDown = NSPasteboard(name: .drag).changeCount
        activeDragSessionHasFiles = false
    }

    private func checkDragHasFiles() -> Bool {
        guard (NSEvent.pressedMouseButtons & 1) != 0 else {
            activeDragSessionHasFiles = false
            return false
        }

        if activeDragSessionHasFiles {
            return true
        }

        let pasteboard = NSPasteboard(name: .drag)
        let currentChangeCount = pasteboard.changeCount
        guard currentChangeCount != dragChangeCountAtMouseDown else {
            return false
        }

        if verifyPasteboardContainsFilesOrFolders(pasteboard) {
            activeDragSessionHasFiles = true
            return true
        }

        return false
    }

    private func verifyPasteboardContainsFilesOrFolders(_ pasteboard: NSPasteboard) -> Bool {
        let types = pasteboard.types ?? []
        let hasFileTypes = types.contains(.fileURL)
            || types.contains(NSPasteboard.PasteboardType(rawValue: "NSFilenamesPboardType"))
            || types.contains(NSPasteboard.PasteboardType(rawValue: "com.apple.cocoa.pasteboard.promised-file-url"))
            || types.contains(NSPasteboard.PasteboardType(rawValue: "com.apple.pasteboard.promised-file-url"))

        guard hasFileTypes else { return false }

        if let urls = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !urls.isEmpty {
            let validFileURLs = urls.filter { $0.isFileURL }
            if !validFileURLs.isEmpty {
                return true
            }
        }

        if let filenames = pasteboard.propertyList(
            forType: NSPasteboard.PasteboardType(rawValue: "NSFilenamesPboardType")
        ) as? [String], !filenames.isEmpty {
            return true
        }

        if types.contains(NSPasteboard.PasteboardType(rawValue: "com.apple.cocoa.pasteboard.promised-file-url"))
            || types.contains(NSPasteboard.PasteboardType(rawValue: "com.apple.pasteboard.promised-file-url")) {
            return true
        }

        return false
    }

    private func handleGlobalDrag(at point: NSPoint) {
        guard checkDragHasFiles() else { return }

        if model.presentation == .collapsed {
            isExpandedForDrag = true
            model.expandForDrop()
        } else if model.activeTab != .shelf && panel.frame.insetBy(dx: -50, dy: -50).contains(point) {
            model.expandForDrop()
        }
    }

    private func handleGlobalMouseUp(at point: NSPoint) {
        model.scheduleDesktopContextRefresh()
        dragChangeCountAtMouseDown = NSPasteboard(name: .drag).changeCount
        activeDragSessionHasFiles = false

        if isExpandedForDrag {
            isExpandedForDrag = false
            let activeTargetFrame = panel.frame.union(
                model.geometry.panelFrame(
                    for: .expanded,
                    activity: model.collapsedActivity,
                    activeTab: model.activeTab
                )
            )
            if !activeTargetFrame.contains(point) {
                model.collapse()
            }
        }
    }

    private func refreshTargetScreen(animated: Bool) {
        guard let screen = targetScreen() else { return }
        let geometry = NotchGeometry.read(from: screen)
        if model.geometry != geometry { model.geometry = geometry }
        model.scheduleDesktopContextRefresh()
        model.hardware.updatePreferredScreen(screen)
        setPanelFrame(
            geometry.panelFrame(
                for: model.presentation,
                activity: model.collapsedActivity,
                activeTab: model.activeTab
            ),
            animated: animated,
            targetExpanded: model.presentation.usesExpandedLayout
        )
        panel.contentView?.layer?.contentsScale = screen.backingScaleFactor
    }

    private func targetScreen() -> NSScreen? {
        if model.isReadmeDemo {
            return NSScreen.screens.first { NotchGeometry.read(from: $0).hasPhysicalNotch }
                ?? NSScreen.screens.first
        }
        switch model.settings.screenPolicy {
        case .notchedDisplay:
            return NSScreen.screens.first { NotchGeometry.read(from: $0).hasPhysicalNotch }
                ?? NSScreen.main
                ?? NSScreen.screens.first
        case .activeDisplay:
            let mouse = NSEvent.mouseLocation
            return NSScreen.screens.first { $0.frame.contains(mouse) }
                ?? NSScreen.main
                ?? NSScreen.screens.first
        }
    }

    private func setPanelFrame(_ frame: NSRect, animated: Bool, targetExpanded: Bool) {
        let reduceMotion = model.settings.reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard animated, !reduceMotion else {
            stopFrameAnimationDrivers()
            springAnimator.snap(to: frame)
            if panel.frame != frame {
                panel.setFrame(frame, display: true)
            }
            return
        }

        // Preserve any in-flight position & velocity when retargeting mid-animation
        if displayLink == nil && fallbackAnimationTimer == nil {
            springAnimator.snap(to: panel.frame)
        }
        springAnimator.retarget(to: frame, targetExpanded: targetExpanded)
        if springAnimator.isSettled {
            stopFrameAnimationDrivers()
            if panel.frame != frame {
                panel.setFrame(frame, display: true)
            }
            return
        }
        startFrameAnimationDriversIfNeeded()
    }

    private func startFrameAnimationDriversIfNeeded() {
        guard displayLink == nil && fallbackAnimationTimer == nil else { return }
        lastAnimationTickTime = CACurrentMediaTime()

        if let screen = panel.screen ?? NSScreen.main {
            let link = screen.displayLink(target: self, selector: #selector(handleDisplayLinkTick(_:)))
            link.add(to: .main, forMode: .common)
            displayLink = link
            return
        }

        let timer = Timer(timeInterval: animationFrameInterval, repeats: true) { [weak self] _ in
            // Added to the main run loop below.
            MainActor.assumeIsolated { self?.stepSpringAnimation(now: CACurrentMediaTime()) }
        }
        timer.tolerance = 0.001
        RunLoop.main.add(timer, forMode: .common)
        fallbackAnimationTimer = timer
    }

    private func stopFrameAnimationDrivers() {
        displayLink?.invalidate()
        displayLink = nil
        fallbackAnimationTimer?.invalidate()
        fallbackAnimationTimer = nil
        lastAnimationTickTime = nil
    }

    @objc private func handleDisplayLinkTick(_ link: CADisplayLink) {
        stepSpringAnimation(now: CACurrentMediaTime())
    }

    private func stepSpringAnimation(now: TimeInterval) {
        let dt: Double
        if let last = lastAnimationTickTime {
            dt = min(max(now - last, 1.0 / 240.0), 0.050)
        } else {
            dt = animationFrameInterval
        }
        lastAnimationTickTime = now

        let nextFrame = springAnimator.step(dt: dt)
        panel.setFrame(nextFrame, display: true)

        if springAnimator.isSettled {
            let finalFrame = springAnimator.targetFrame
            stopFrameAnimationDrivers()
            if panel.frame != finalFrame {
                panel.setFrame(finalFrame, display: true)
            }
        }
    }

    private var animationFrameInterval: TimeInterval {
        let framesPerSecond = panel.screen?.maximumFramesPerSecond
            ?? NSScreen.main?.maximumFramesPerSecond
            ?? 60
        return 1.0 / Double(max(60, framesPerSecond))
    }
}

final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

nonisolated enum PanelKeyPolicy {
    static func allows(textInput: Bool, timerEditing: Bool, keyboardNavigation: Bool) -> Bool {
        textInput || timerEditing || keyboardNavigation
    }
}
