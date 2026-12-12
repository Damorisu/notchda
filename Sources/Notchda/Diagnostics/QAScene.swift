import AppKit
import SwiftUI

nonisolated struct QASceneOptions: Equatable {
    static let scenes = ["collapsed", "home", "media", "shelf-files", "shelf-clips", "devices"]
    static let backdrops = ["none", "light", "dark", "art"]
    let scene: String
    var backdrop = "none"
    var duration: TimeInterval = 60

    static func parse(_ arguments: [String]) -> Self? {
        var result: Self?
        var seen = Set<String>()
        var index = 1
        while index < arguments.count {
            let key = arguments[index]
            guard seen.insert(key).inserted, index + 1 < arguments.count else { return nil }
            let value = arguments[index + 1]
            switch key {
            case "--qa-scene":
                guard scenes.contains(value) else { return nil }
                if result == nil { result = Self(scene: value) }
            case "--glass-backdrop": guard ["glass", "visual"].contains(value) else { return nil }
            case "--glass-material": guard GlassBackdropOptions.materials[value] != nil else { return nil }
            case "--glass-tint":
                guard let tint = Double(value), tint.isFinite, (0...1).contains(tint) else { return nil }
            case "--backdrop": guard backdrops.contains(value) else { return nil }
            case "--duration":
                guard let seconds = Double(value), seconds.isFinite, seconds > 0 else { return nil }
            default: return nil
            }
            index += 2
        }
        guard var options = result else { return nil }
        if let i = arguments.firstIndex(of: "--backdrop") { options.backdrop = arguments[i + 1] }
        if let i = arguments.firstIndex(of: "--duration") { options.duration = Double(arguments[i + 1])! }
        return options
    }
}

enum QAScene {
    static func makeModel(_ options: QASceneOptions) -> AppState {
        let model = ReadmeDemo.makeModel(scene: .controls, qa: true)
        model.isQAScene = true
        if options.scene == "collapsed" { model.isReadmeDemo = false }
        model.acceptsPointerHover = true
        model.activeTab = ["collapsed", "home"].contains(options.scene) ? .home : options.scene.hasPrefix("shelf") ? .shelf : .media
        model.auditHomePalette = .dusk
        model.auditHomeRain = false
        model.shelf.setPreviewItems()
        for index in 4...24 { model.clipboard.ingestClipboardCandidate(rawText: "테스트 클립 \(index)") }
        if options.scene == "shelf-clips" {
            model.shelfSubMode = .clipboard
            model.clipboard.selectedItemID = model.clipboard.visibleItems.first?.id
        }
        model.hardware.showsAudioDevices = options.scene == "devices"
        model.setAnimationPreviewExpanded(options.scene != "collapsed")
        return model
    }

    static func run(_ options: QASceneOptions) {
        runAfter(1) {
            NSApp.windows.forEach { $0.contentView?.layoutSubtreeIfNeeded(); $0.displayIfNeeded() }
            NSApp.updateWindows()
            print("READY")
            fflush(stdout)
        }
        FileHandle.standardInput.readabilityHandler = { handle in
            if handle.availableData.isEmpty {
                handle.readabilityHandler = nil
                Task { @MainActor in NSApp.terminate(nil) }
            }
        }
        runAfter(options.duration) { NSApp.terminate(nil) }
    }

    static func controlLine(id: String, rect: CGRect, desktopTop: CGFloat) -> String {
        String(format: "CONTROL %@ %.2f %.2f %.2f %.2f", id,
               rect.minX, desktopTop - rect.maxY, rect.width, rect.height)
    }
}

private struct QAControlProbe: NSViewRepresentable {
    let id: String
    func makeNSView(context: Context) -> ProbeView { ProbeView(id: id) }
    func updateNSView(_ view: ProbeView, context: Context) {
        view.identifierValue = id
        view.needsLayout = true
    }

    final class ProbeView: NSView {
        var identifierValue: String
        private var windowObservers: [NSObjectProtocol] = []
        private var lastLine: String?
        init(id: String) { identifierValue = id; super.init(frame: .zero) }
        required init?(coder: NSCoder) { nil }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        isolated deinit {
            windowObservers.forEach { NotificationCenter.default.removeObserver($0) }
        }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            windowObservers.forEach { NotificationCenter.default.removeObserver($0) }
            windowObservers.removeAll()
            guard let window else { return }
            for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
                windowObservers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.report() }
                })
            }
            needsLayout = true
        }
        override func layout() { super.layout(); report() }
        override func setFrameOrigin(_ point: NSPoint) { super.setFrameOrigin(point); report() }
        override func setFrameSize(_ size: NSSize) { super.setFrameSize(size); report() }
        private func report() {
            guard let window, window.isVisible, !isHiddenOrHasHiddenAncestor else { return }
            let clipped = bounds.intersection(visibleRect)
            guard !clipped.isNull, clipped.width > 1, clipped.height > 1 else { return }
            let rect = window.convertToScreen(convert(clipped, to: nil))
            let line = QAScene.controlLine(id: identifierValue, rect: rect, desktopTop: NSScreen.screens.first?.frame.maxY ?? 0)
            if line != lastLine { print(line); fflush(stdout); lastLine = line }
        }
    }
}

extension View {
    @ViewBuilder func qaControl(_ id: String) -> some View {
        if CommandLine.arguments.contains("--qa-scene") {
            background(QAControlProbe(id: id))
        } else { self }
    }
}
