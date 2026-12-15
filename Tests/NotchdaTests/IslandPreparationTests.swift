import AppKit
import SwiftUI
import Testing
@testable import Notchda

@Suite struct IslandPreparationTests {
    private func hoveringModel() -> AppState {
        let model = ReadmeDemo.makeModel(scene: .media)
        model.isReadmeDemo = false
        model.acceptsPointerHover = true
        model.contentPreparationAvailable = true
        model.activeTab = .home
        model.presentedTab = .home
        return model
    }

    @Test func leavingAfterHiddenMountCannotExpand() async throws {
        let model = hoveringModel()
        model.hoverChanged(true)
        #expect(model.contentTab == .media)
        #expect(model.activeTab == .home)
        #expect(!model.isHovering)
        model.contentPrepared(for: .media)
        #expect(model.presentedTab == .home)
        model.hoverChanged(false)
        #expect(model.contentTab == model.activeTab)
        try await Task.sleep(for: .milliseconds(200))
        #expect(model.presentation == .collapsed)
        #expect(model.presentedTab == .home)
        #expect(!model.isHovering)
    }

    @Test func readyHoverChangesHeaderOneTurnBeforeExpansion() async {
        let model = hoveringModel()
        model.hoverChanged(true)
        model.contentPrepared(for: .media)
        #expect(model.presentedTab == .home)
        #expect(model.presentation == .collapsed)
        // Observe the first queue turn after the header change, before the
        // expansion scheduled by contentPrepared can run.
        withObservationTracking {
            _ = model.presentedTab
        } onChange: {
            DispatchQueue.main.async {
                #expect(model.presentedTab == .media)
                #expect(model.presentation == .collapsed)
                #expect(model.isHovering)
            }
        }
        #expect(await eventually { model.presentation == .expanded })
        #expect(model.presentedTab == .media)
    }

    @Test func lateHoverLayoutCannotReplaceTheCurrentTab() {
        let model = hoveringModel()
        model.hoverChanged(true)
        model.hoverChanged(false)
        model.contentPrepared(for: .media)
        #expect(model.presentedTab == .home)
        #expect(model.contentTab == .home)
    }

    @Test func interruptedHoverMountWaitsForRestoredLayout() async {
        let model = hoveringModel()
        model.hoverChanged(true)
        model.collapsedContentWillChange()
        model.hoverChanged(false)
        model.openTimerControls()
        model.contentPrepared(for: .media)
        #expect(model.presentation == .collapsed)
        #expect(model.presentedTab == .home)
        model.contentPrepared(for: .home)
        #expect(await eventually { model.presentation == .expanded })
    }

    @Test func hoverChecksTimerAgainBeforeExpanding() async {
        let model = hoveringModel()
        model.hoverChanged(true)
        model.contentPrepared(for: .media)
        model.timer.start(duration: 60)
        #expect(await eventually { model.isHovering })
        #expect(model.contentTab == .home)
        #expect(model.presentation == .collapsed)
        model.contentPrepared(for: .home)
        #expect(await eventually { model.presentation == .expanded })
        #expect(model.activeTab == .home)
        model.timer.cancel()
    }

    @Test func pressAndCancelLeaveSelectionsUntouched() {
        let model = hoveringModel()
        let intent = model.preparation
        for target: IslandPreparation.Destination in [.tab(.shelf), .shelf(.clipboard), .devices(true)] {
            intent.press(target, down: true)
            #expect(intent.pressed == target)
            intent.press(target, down: false)
            #expect(intent.pressed == nil)
            #expect(model.activeTab == .home)
            #expect(model.shelfSubMode == .files)
            #expect(!model.hardware.showsAudioDevices)
        }
    }

    @Test func latestPressWinsAndMotionBlocksSpeculation() {
        let intent = IslandPreparation()
        intent.press(.tab(.home), down: true)
        intent.press(.devices(false), down: true)
        intent.press(.tab(.home), down: false)
        #expect(intent.tab == nil)
        #expect(intent.devices == false)
        intent.beginMotion()
        intent.beginMotion()
        intent.endMotion()
        intent.press(.shelf(.files), down: true)
        #expect(intent.pressed == nil)
        intent.endMotion()
        intent.press(.shelf(.clipboard), down: true)
        #expect(intent.shelf == .clipboard)
    }

    @Test func selectionChangesCancelOnlyConflictingPresses() {
        let model = hoveringModel()
        model.presentation = .expanded
        let intent = model.preparation
        intent.press(.tab(.media), down: true)
        model.shelfSubMode = .clipboard
        #expect(intent.pressed == nil)
        intent.press(.shelf(.files), down: true)
        model.hardware.showsAudioDevices = true
        #expect(intent.pressed == nil)
        intent.press(.devices(false), down: true)
        model.openMedia()
        #expect(intent.pressed == nil)
        intent.press(.tab(.home), down: true)
        model.openTimerControls()
        #expect(intent.pressed == .tab(.home))
    }

    @Test func staleLayoutAndDelayedStepsCannotCommitNewPress() {
        var stage = ContentStage<IslandExpandedTab>()
        stage.replace(with: .home, steps: 3)
        let old = stage.revision
        stage.replace(with: nil)
        stage.replace(with: .home, steps: 3)
        stage.advance(revision: old)
        #expect(stage.remaining == 3)
        let current = stage.revision
        stage.didMount(.home, revision: current)
        #expect(!stage.canStart(.home))
        stage.advance(revision: current, finish: true)
        stage.didMount(.home, revision: old)
        #expect(!stage.canStart(.home))
        stage.didMount(.home, revision: current)
        #expect(!stage.canStart(.shelf))
        #expect(stage.canStart(.home))
        stage.replace(with: nil)
        #expect(!stage.canStart(.home))
    }
}

private struct MountedProbe: View {
    let tab: IslandExpandedTab
    let remaining: Int
    let update: (IslandExpandedTab, Int?, Bool) -> Void
    @Environment(\.islandTabActive) private var active

    var body: some View {
        Color.clear
            .onChange(of: remaining, initial: true) { _, count in update(tab, count, active) }
            .onChange(of: active) { _, next in update(tab, remaining, next) }
            .onDisappear { update(tab, nil, false) }
    }
}

extension IslandPreparationTests {
    private func hostingWindow() -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 120),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        return window
    }

    @Test func pickerRequiresBothRequestAndActiveTabAndSurvivesExit() async throws {
        let window = hostingWindow()
        defer { window.close() }
        var creations = 0
        weak var picker: NSView?
        func tree(requested: Bool, active: Bool) -> some View {
            AudioRoutePicker(requested: requested) { frame in
                creations += 1
                let stub = NSView(frame: frame)
                picker = stub
                return stub
            }
            .environment(\.islandTabActive, active)
        }
        let host = NSHostingView(rootView: tree(requested: true, active: false))
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        #expect(creations == 0)
        host.rootView = tree(requested: false, active: true)
        host.layoutSubtreeIfNeeded()
        #expect(creations == 0)
        host.rootView = tree(requested: true, active: true)
        try #require(await eventually {
            host.layoutSubtreeIfNeeded()
            return picker?.window === window
        })
        host.rootView = tree(requested: false, active: false)
        host.layoutSubtreeIfNeeded()
        #expect(creations == 1)
        #expect(picker?.window === window)
    }

    @Test func tabSwitchRemovesNestedPressBeforeMountingNextTab() async throws {
        let window = hostingWindow()
        defer { window.close() }
        let model = hoveringModel()
        model.presentation = .expanded
        model.activeTab = .shelf
        let intent = model.preparation
        var mounted: Set<String> = []
        var peak = 0
        func leaf(_ name: String) -> some View {
            Color.clear.onAppear {
                mounted.insert(name)
                peak = max(peak, mounted.count)
            }.onDisappear { mounted.remove(name) }
        }
        func tree() -> some View {
            PreparedIslandContent(selection: model.activeTab, preparation: intent,
                                  pressed: intent.tab, animation: .linear(duration: 0)) { tab, _ in
                if tab == .shelf {
                    PreparedIslandContent(selection: model.shelfSubMode, preparation: intent,
                                          pressed: intent.shelf, animation: .linear(duration: 0)) { mode, _ in
                        leaf(mode.rawValue)
                    }
                } else {
                    leaf(tab.rawValue)
                }
            }
        }
        let host = NSHostingView(rootView: tree())
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        intent.press(.shelf(.clipboard), down: true)
        host.rootView = tree()
        try #require(await eventually {
            host.layoutSubtreeIfNeeded()
            return mounted == [ShelfSubMode.files.rawValue, ShelfSubMode.clipboard.rawValue]
        })
        model.activeTab = try #require(model.activeTab.adjacent(-1))
        #expect(intent.pressed == nil)
        host.rootView = tree()
        try #require(await eventually {
            host.layoutSubtreeIfNeeded()
            return mounted == [IslandExpandedTab.media.rawValue] && intent.incomingOwner == nil
        })
        #expect(model.shelfSubMode == .files)
        // A shortcut can also replace a held tab with a different tab and
        // submode in one turn.
        intent.press(.tab(.home), down: true)
        host.rootView = tree()
        try #require(await eventually {
            host.layoutSubtreeIfNeeded()
            return mounted.contains(IslandExpandedTab.home.rawValue)
        })
        model.openClipboardHistory()
        #expect(intent.pressed == nil)
        host.rootView = tree()
        #expect(await eventually {
            host.layoutSubtreeIfNeeded()
            return mounted == [ShelfSubMode.clipboard.rawValue] && intent.incomingOwner == nil
        })
        #expect(peak == 2)
    }

    @Test func hostingTreeKeepsCurrentTabActiveUntilRelease() async throws {
        let window = hostingWindow()
        defer { window.close() }
        let intent = IslandPreparation()
        var mounted: [IslandExpandedTab: Int] = [:]
        var active: Set<IslandExpandedTab> = []
        var starts: [IslandExpandedTab] = []
        func tree(_ selection: IslandExpandedTab) -> some View {
            PreparedIslandContent(selection: selection, preparation: intent, pressed: intent.tab,
                steps: { _ in 2 }, animation: .linear(duration: 0),
                didStart: { starts.append($0) }) { tab, remaining in
                MountedProbe(tab: tab, remaining: remaining) { item, count, enabled in
                    mounted[item] = count
                    if enabled { active.insert(item) } else { active.remove(item) }
                }
            }
        }
        let host = NSHostingView(rootView: tree(.media))
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        intent.press(.tab(.home), down: true)
        host.rootView = tree(.media)
        try #require(await eventually {
            host.layoutSubtreeIfNeeded()
            return mounted[.home] == 0
        })
        #expect(active == [.media])
        #expect(!starts.contains(.home))
        intent.press(.tab(.home), down: false)
        host.rootView = tree(.media)
        try #require(await eventually {
            host.layoutSubtreeIfNeeded()
            return mounted[.home] == nil
        })
        #expect(active == [.media])
        #expect(!starts.contains(.home))
        intent.press(.tab(.home), down: true)
        host.rootView = tree(.media)
        try #require(await eventually {
            host.layoutSubtreeIfNeeded()
            return mounted[.home] == 0
        })
        intent.press(.tab(.home), down: false)
        host.rootView = tree(.home)
        #expect(await eventually {
            host.layoutSubtreeIfNeeded()
            return active == [.home] && mounted[.media] == nil
        })
        #expect(starts.filter { $0 == .home }.count == 1)
    }
}
