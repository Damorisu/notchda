import SwiftUI

/// The layout callback and release may arrive in either order. A callback
/// from a discarded tree cannot authorize even a later press of the same tab.
nonisolated struct ContentStage<Selection: Hashable> {
    private(set) var incoming: Selection?
    private(set) var revision = 0
    private(set) var remaining = 0
    private var committed = false

    mutating func replace(with next: Selection?, steps: Int = 0) {
        guard incoming != next else { return }
        revision += 1
        incoming = next
        remaining = steps
        committed = false
    }

    mutating func advance(revision: Int, finish: Bool = false) {
        guard self.revision == revision, remaining > 0 else { return }
        remaining = finish ? 0 : remaining - 1
    }

    mutating func didMount(_ item: Selection, revision: Int) {
        guard self.revision == revision, incoming == item, remaining == 0 else { return }
        committed = true
    }

    func canStart(_ selection: Selection) -> Bool {
        committed && incoming == selection
    }
}

private struct ContentRequest<Selection: Hashable>: Equatable {
    let selection: Selection
    let pressed: Selection?
    let blocked: Bool
}

/// Mount the next tree without motion, then animate only after its first layout.
/// Keep at most two trees; requests during motion replace the queued destination.
struct PreparedIslandContent<Selection: Hashable, Content: View>: View {
    let selection: Selection
    let preparation: IslandPreparation
    let pressed: Selection?
    let steps: (Selection) -> Int
    let animation: Animation
    var rise: CGFloat = 0
    var interactive = true
    var animate = true
    var scale: (Selection) -> CGFloat = { _ in 1 }
    var anchor: UnitPoint = .center
    let collapsedContentWillChange: (() -> Void)?
    let didStart: ((Selection) -> Void)?
    @ViewBuilder let content: (Selection, Int) -> Content

    @State private var displayed: Selection
    @State private var owner = UUID()
    @Environment(\.islandTabActive) private var parentActive
    @State private var stage = ContentStage<Selection>()
    private var incoming: Selection? { stage.incoming }
    @State private var latest: Selection
    @State private var moving = false

    init(selection: Selection, preparation: IslandPreparation, pressed: Selection?,
         steps: @escaping (Selection) -> Int = { _ in 0 },
         animation: Animation, rise: CGFloat = 0,
         interactive: Bool = true, animate: Bool = true,
         scale: @escaping (Selection) -> CGFloat = { _ in 1 }, anchor: UnitPoint = .center,
         collapsedContentWillChange: (() -> Void)? = nil,
         didStart: ((Selection) -> Void)? = nil,
         @ViewBuilder content: @escaping (Selection, Int) -> Content) {
        self.selection = selection
        self.preparation = preparation
        self.pressed = pressed
        self.steps = steps
        self.animation = animation
        self.rise = rise
        self.interactive = interactive
        self.animate = animate
        self.scale = scale
        self.anchor = anchor
        self.collapsedContentWillChange = collapsedContentWillChange
        self.didStart = didStart
        self.content = content
        _displayed = State(initialValue: selection)
        _latest = State(initialValue: selection)
    }

    var body: some View {
        let blocked = animate && parentActive && incoming == nil
            && (selection != displayed || pressed != nil) && preparation.incomingOwner != nil
        ZStack(alignment: .top) {
            ForEach(incoming.map { [displayed, $0] } ?? [displayed], id: \.self) { item in
                let entering = incoming == item
                let visible = incoming == nil || (entering == moving)
                let active = parentActive && interactive && visible
                let revision = stage.revision
                let remaining = entering ? stage.remaining : 0
                content(item, remaining)
                    .opacity(visible ? 1 : 0)
                    .offset(y: entering && !moving ? rise : 0)
                    .scaleEffect(visible ? 1 : scale(item), anchor: anchor)
                    .allowsHitTesting(active)
                    .accessibilityHidden(!active)
                    .environment(\.islandTabActive, active)
                    .onChange(of: remaining, initial: true) { _, count in
                        if entering { mounted(item, revision: revision, remaining: count) }
                        else if animate, incoming == nil { didStart?(item) }
                    }
                    .background {
                        if !animate, let didStart {
                            ContentLayoutCommit(selection: item) {
                                if incoming == nil, displayed == item, selection == item { didStart(item) }
                            }
                        }
                    }
            }
        }
        .onChange(of: ContentRequest(selection: selection, pressed: pressed, blocked: blocked)) { _, request in
            if latest != request.selection { latest = request.selection }
            guard !request.blocked else { return }
            prepare(request.selection, pressed: request.pressed)
        }
        // Release only after SwiftUI has removed the old candidate. A waiting
        // switch then re-evaluates its latest request in the following pass.
        .onChange(of: stage.revision) {
            if incoming == nil { preparation.release(owner) }
        }
        .onDisappear { preparation.release(owner) }
    }

    private func withoutAnimation(_ action: () -> Void) {
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction, action)
    }

    private func prepare(_ next: Selection, pressed: Selection? = nil) {
        if !animate || !parentActive {
            guard next != displayed || incoming != nil else { return }
            if !animate { collapsedContentWillChange?() }
            // A hidden parent's submode can change with a shortcut. Bring its
            // single child up to date before the parent becomes visible.
            withoutAnimation {
                displayed = next
                stage.replace(with: nil)
                moving = false
            }
            return
        }
        guard !moving else { return }
        let candidate = next != displayed ? next : pressed
        let target = candidate == displayed ? nil : candidate
        if incoming != target {
            // Even a replacement at the same level waits for removal.
            if incoming != nil {
                withoutAnimation { stage.replace(with: nil) }
                return
            }
            guard let target, preparation.reserve(owner) else { return }
            let count = next == displayed ? steps(target) : 0
            withoutAnimation { stage.replace(with: target, steps: count) }
        } else if next == incoming, stage.remaining > 0 {
            // Early release: mount all remaining sections now, before the fence.
            withoutAnimation { stage.advance(revision: stage.revision, finish: true) }
        }
        if stage.canStart(next) { start(next) }
    }

    private func mounted(_ item: Selection, revision: Int, remaining: Int) {
        if remaining > 0 {
            // Space heavy sections across display intervals only while held.
            // This gives the visible waveform and press feedback time to draw.
            runAfter(1.0 / 120) {
                guard stage.revision == revision, stage.remaining == remaining else { return }
                withoutAnimation { stage.advance(revision: revision) }
            }
            return
        }
        // Never start motion in the mount pass. A long press pays this cost
        // before release, while a shortcut or quick click still waits for layout.
        DispatchQueue.main.async {
            guard stage.revision == revision, incoming == item, !moving else { return }
            if latest == item {
                start(item)
            } else {
                stage.didMount(item, revision: revision)
            }
        }
    }

    private func start(_ next: Selection) {
        let revision = stage.revision
        preparation.beginMotion()
        TransitionRenderBudget.begin()
        PreparedMotionSignal.animationWillStart?()
        withAnimation(animation, completionCriteria: .removed) {
            moving = true
            didStart?(next)
        } completion: {
            preparation.endMotion()
            guard stage.revision == revision else { return }
            withoutAnimation {
                displayed = next
                stage.replace(with: nil)
                moving = false
            }
        }
    }
}

/// The audit installs a one-shot observer at the actual animation boundary.
enum PreparedMotionSignal {
    static var animationWillStart: (() -> Void)?
}

/// A one-shot fence for each mounted selection, including content clipped while collapsed.
/// Force the hosting tree's layout before reporting readiness; opacity/onAppear alone
/// do not guarantee that AppKit-backed controls have finished their layout pass.
private struct ContentLayoutCommit<Selection: Hashable>: NSViewRepresentable {
    let selection: Selection
    let ready: () -> Void
    final class Coordinator {
        var selection: Selection?
        var revision = 0
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Marker: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> NSView { Marker() }
    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) { coordinator.revision += 1 }
    func updateNSView(_ view: NSView, context: Context) {
        let coordinator = context.coordinator
        guard coordinator.selection != selection else { return }
        coordinator.selection = selection
        coordinator.revision += 1
        let revision = coordinator.revision
        DispatchQueue.main.async { [weak view] in
            guard let view, coordinator.revision == revision else { return }
            var root = view
            while let parent = root.superview { root = parent }
            root.layoutSubtreeIfNeeded()
            guard coordinator.revision == revision else { return }
            ready()
        }
    }
}
