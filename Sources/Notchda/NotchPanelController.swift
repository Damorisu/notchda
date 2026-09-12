import AppKit
import Combine
import QuartzCore
import SwiftUI

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class NotchPanelController {
    private let model: AppState
    private let panel: NotchPanel
    private var cancellables = Set<AnyCancellable>()
    private var screenObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private var screensSleepObserver: NSObjectProtocol?
    private var screensWakeObserver: NSObjectProtocol?
    private var localClickMonitor: Any?
    private var globalClickMonitor: Any?
    private var localKeyMonitor: Any?
    private var globalMouseDownMonitor: Any?
    private var localMouseDownMonitor: Any?
    private var globalDragMonitor: Any?
    private var localDragMonitor: Any?
    private var globalMouseUpMonitor: Any?
    private var localMouseUpMonitor: Any?
    private var dragChangeCountAtMouseDown = NSPasteboard(name: .drag).changeCount
    private var activeDragSessionHasFiles = false
    private var isExpandedForDrag = false
    private var frameAnimationGeneration = 0
    private var frameAnimationTimer: Timer?

    init(model: AppState) {
        self.model = model
        let initialFrame = NotchGeometry.fallback.panelFrame(for: .collapsed)
        panel = NotchPanel(
            contentRect: initialFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        configurePanel()
        observeChanges()
        refreshTargetScreen(animated: false)
    }

    deinit {
        frameAnimationTimer?.invalidate()
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        if let screensSleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(screensSleepObserver) }
        if let screensWakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(screensWakeObserver) }
        if let localClickMonitor { NSEvent.removeMonitor(localClickMonitor) }
        if let globalClickMonitor { NSEvent.removeMonitor(globalClickMonitor) }
        if let localKeyMonitor { NSEvent.removeMonitor(localKeyMonitor) }
        if let globalMouseDownMonitor { NSEvent.removeMonitor(globalMouseDownMonitor) }
        if let localMouseDownMonitor { NSEvent.removeMonitor(localMouseDownMonitor) }
        if let globalDragMonitor { NSEvent.removeMonitor(globalDragMonitor) }
        if let localDragMonitor { NSEvent.removeMonitor(localDragMonitor) }
        if let globalMouseUpMonitor { NSEvent.removeMonitor(globalMouseUpMonitor) }
        if let localMouseUpMonitor { NSEvent.removeMonitor(localMouseUpMonitor) }
    }

    func show() {
        refreshTargetScreen(animated: false)
        panel.orderFrontRegardless()
    }

    private func configurePanel() {
        let hostingView = NSHostingView(rootView: IslandRootView(model: model))
        // NSHostingView must follow the animated panel bounds, never its
        // SwiftUI content's future ideal size. Intrinsic sizing was the cause
        // of the 255 pt media shell appearing to the right before the centered
        // NSPanel animation caught up.
        hostingView.sizingOptions = []
        hostingView.frame = NSRect(origin: .zero, size: panel.contentLayoutRect.size)
        hostingView.autoresizingMask = [.width, .height]
        hostingView.wantsLayer = true
        hostingView.layer?.masksToBounds = true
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
            .ignoresCycle
        ]
        panel.contentView?.layer?.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
        panel.registerForDraggedTypes([.fileURL])
    }

    private func observeChanges() {
        Publishers.CombineLatest3(
            model.$presentation,
            model.$geometry,
            // compactTrack deliberately keeps the current media card alive
            // through the brief paused gap emitted while skipping songs.
            // Driving panel width from it prevents a collapse/reopen flash.
            model.nowPlaying.$compactTrack
                .map { $0 != nil }
                .removeDuplicates()
        )
            .removeDuplicates { lhs, rhs in
                lhs.0 == rhs.0 && lhs.1 == rhs.1 && lhs.2 == rhs.2
            }
            .receive(on: RunLoop.main)
            .sink { [weak self] presentation, geometry, mediaActive in
                self?.setPanelFrame(
                    geometry.panelFrame(for: presentation, mediaActive: mediaActive),
                    animated: true,
                    targetExpanded: presentation.usesExpandedLayout
                )
                self?.updateGlobalClickMonitor()
            }
            .store(in: &cancellables)

        model.settings.$screenPolicy
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.refreshTargetScreen(animated: true)
                self?.updateGlobalClickMonitor()
            }
            .store(in: &cancellables)

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshTargetScreen(animated: false)
            self?.model.nowPlaying.restart()
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.model.nowPlaying.restart()
            self?.refreshTargetScreen(animated: false)
        }

        screensSleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.panel.orderOut(nil)
        }

        screensWakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.panel.orderFrontRegardless()
            self?.refreshTargetScreen(animated: false)
        }

        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
            [weak self] event in
            self?.handleGlobalClick(at: NSEvent.mouseLocation)
            return event
        }

        updateGlobalClickMonitor()

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53, self?.model.presentation == .expanded else { return event }
            self?.model.collapse()
            return nil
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
    }

    private func updateGlobalClickMonitor() {
        let shouldMonitor = model.presentation == .expanded || model.settings.screenPolicy == .activeDisplay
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
        if model.settings.screenPolicy == .activeDisplay,
           model.presentation == .collapsed,
           !panel.frame.contains(point) {
            refreshTargetScreen(animated: true)
        }

        guard model.presentation == .expanded, !panel.frame.contains(point) else { return }
        model.collapse()
    }

    private func handleGlobalMouseDown() {
        dragChangeCountAtMouseDown = NSPasteboard(name: .drag).changeCount
        activeDragSessionHasFiles = false
    }

    private func checkDragHasFiles() -> Bool {
        // If the left mouse button is not currently held down, no drag can be active.
        guard (NSEvent.pressedMouseButtons & 1) != 0 else {
            activeDragSessionHasFiles = false
            return false
        }

        if activeDragSessionHasFiles {
            return true
        }

        let pasteboard = NSPasteboard(name: .drag)
        let currentChangeCount = pasteboard.changeCount

        // Crucial: The drag pasteboard must have been updated AFTER mouse-down.
        // Normal mouse drags (desktop selection boxes, text highlighting, dragging windows or sliders)
        // never touch NSPasteboard(name: .drag), so currentChangeCount == dragChangeCountAtMouseDown.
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

        // Strictly verify that actual file:// URLs exist (filters out web URLs like https://)
        if let urls = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !urls.isEmpty {
            let validFileURLs = urls.filter { $0.isFileURL }
            if !validFileURLs.isEmpty {
                return true
            }
        }

        // Legacy filename property list
        if let filenames = pasteboard.propertyList(
            forType: NSPasteboard.PasteboardType(rawValue: "NSFilenamesPboardType")
        ) as? [String], !filenames.isEmpty {
            return true
        }

        // Promised file URLs from apps like Mail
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
        dragChangeCountAtMouseDown = NSPasteboard(name: .drag).changeCount
        activeDragSessionHasFiles = false

        if isExpandedForDrag {
            isExpandedForDrag = false
            let activeTargetFrame = panel.frame.union(
                model.geometry.panelFrame(for: .expanded, mediaActive: model.nowPlaying.compactTrack != nil)
            )
            if !activeTargetFrame.contains(point) {
                model.collapse()
            }
        }
    }

    private func refreshTargetScreen(animated: Bool) {
        guard let screen = targetScreen() else { return }
        let geometry = NotchGeometry.read(from: screen)
        model.geometry = geometry
        setPanelFrame(
            geometry.panelFrame(
                for: model.presentation,
                mediaActive: model.nowPlaying.compactTrack != nil
            ),
            animated: animated,
            targetExpanded: model.presentation.usesExpandedLayout
        )
        panel.contentView?.layer?.contentsScale = screen.backingScaleFactor
    }

    private func targetScreen() -> NSScreen? {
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
        guard panel.frame != frame else { return }
        frameAnimationGeneration += 1
        let animationGeneration = frameAnimationGeneration
        frameAnimationTimer?.invalidate()
        let reduceMotion = model.settings.reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard animated, !reduceMotion else {
            panel.setFrame(frame, display: true)
            return
        }

        let current = panel.frame
        let isCompactMediaChange = abs(frame.width - current.width) > 2 && abs(frame.height - current.height) < 2
        if isCompactMediaChange {
            let startTime = CACurrentMediaTime()
            let duration = 0.30
            let timer = Timer(timeInterval: animationFrameInterval, repeats: true) { [weak self] timer in
                guard let self, self.frameAnimationGeneration == animationGeneration else {
                    timer.invalidate()
                    return
                }
                let raw = min(1, (CACurrentMediaTime() - startTime) / duration)
                let x = min(max(raw, 0), 1)
                let progress = x * x * x * (x * (x * 6 - 15) + 10)
                let width = current.width + (frame.width - current.width) * progress
                self.panel.setFrame(
                    NSRect(
                        x: frame.midX - width / 2,
                        y: frame.maxY - current.height,
                        width: width,
                        height: current.height
                    ),
                    display: true
                )
                if raw >= 1 {
                    timer.invalidate()
                    self.frameAnimationTimer = nil
                    self.panel.setFrame(frame, display: true)
                }
            }
            timer.tolerance = 0.001
            frameAnimationTimer = timer
            RunLoop.main.add(timer, forMode: .common)
            return
        }

        let startTime = CACurrentMediaTime()
        let duration = 0.46
        let isExpanding = targetExpanded

        // Drive the borderless panel explicitly. NSWindow's animator can
        // collapse width/height into one interpolation; this preserves the
        // reference motion: width blooms from the notch, then the bottom edge
        // follows down.
        let timer = Timer(timeInterval: animationFrameInterval, repeats: true) { [weak self] timer in
            guard let self, self.frameAnimationGeneration == animationGeneration else {
                timer.invalidate()
                return
            }
            let raw = min(1, (CACurrentMediaTime() - startTime) / duration)
            let eased: (Double) -> Double = { value in
                let x = min(max(value, 0), 1)
                // Quintic smootherstep removes acceleration jumps at both
                // ends, which are especially visible against the screen edge.
                return x * x * x * (x * (x * 6 - 15) + 10)
            }
            // Expansion: notch boundary -> sides -> bottom. Collapse is the
            // exact reverse so the two directions feel like one continuous
            // physical morph rather than two unrelated fades.
            let widthProgress: Double
            let heightProgress: Double
            if isExpanding {
                // Exact time-reverse of the collapse path below.
                widthProgress = eased(raw / 0.72)
                heightProgress = eased((raw - 0.12) / 0.88)
            } else {
                heightProgress = eased(raw / 0.88)
                widthProgress = eased((raw - 0.28) / 0.72)
            }
            let width = current.width + (frame.width - current.width) * widthProgress
            let height = current.height + (frame.height - current.height) * heightProgress
            let x = frame.midX - width / 2
            let y = frame.maxY - height
            self.panel.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
            if raw >= 1 {
                timer.invalidate()
                self.frameAnimationTimer = nil
                self.panel.setFrame(frame, display: true)
            }
        }
        timer.tolerance = 0.001
        frameAnimationTimer = timer
        // Hover entry runs the main loop in event-tracking mode. A default-mode
        // timer pauses there and makes opening jump while closing looks fine.
        RunLoop.main.add(timer, forMode: .common)
    }

    private var animationFrameInterval: TimeInterval {
        let framesPerSecond = panel.screen?.maximumFramesPerSecond
            ?? NSScreen.main?.maximumFramesPerSecond
            ?? 60
        return 1.0 / Double(max(60, framesPerSecond))
    }
}
