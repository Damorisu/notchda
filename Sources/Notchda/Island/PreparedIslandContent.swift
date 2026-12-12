import SwiftUI

/// Mount the next tree without motion, then animate only after its first layout.
/// Keep at most two trees; requests during motion replace the queued destination.
struct PreparedIslandContent<Selection: Hashable, Content: View>: View {
    let selection: Selection
    let animation: Animation
    var rise: CGFloat = 0
    var interactive = true
    var animate = true
    var scale: (Selection) -> CGFloat = { _ in 1 }
    var anchor: UnitPoint = .center
    var didStart: (Selection) -> Void = { _ in }
    @ViewBuilder let content: (Selection) -> Content

    @State private var displayed: Selection
    @State private var incoming: Selection?
    @State private var latest: Selection
    @State private var moving = false
    @State private var preparationRevision = 0

    init(selection: Selection, animation: Animation, rise: CGFloat = 0,
         interactive: Bool = true, animate: Bool = true,
         scale: @escaping (Selection) -> CGFloat = { _ in 1 }, anchor: UnitPoint = .center,
         didStart: @escaping (Selection) -> Void = { _ in },
         @ViewBuilder content: @escaping (Selection) -> Content) {
        self.selection = selection
        self.animation = animation
        self.rise = rise
        self.interactive = interactive
        self.animate = animate
        self.scale = scale
        self.anchor = anchor
        self.didStart = didStart
        self.content = content
        _displayed = State(initialValue: selection)
        _latest = State(initialValue: selection)
    }

    var body: some View {
        ZStack(alignment: .top) {
            ForEach(incoming.map { [displayed, $0] } ?? [displayed], id: \.self) { item in
                let entering = incoming == item
                let visible = incoming == nil || (entering == moving)
                content(item)
                    .opacity(visible ? 1 : 0)
                    .offset(y: entering && !moving ? rise : 0)
                    .scaleEffect(visible ? 1 : scale(item), anchor: anchor)
                    .allowsHitTesting(interactive && visible)
                    .accessibilityHidden(!interactive || !visible)
                    .environment(\.islandTabActive, interactive && visible)
                    .onAppear {
                        if entering { start(item) }
                        else if animate, incoming == nil { didStart(item) }
                    }
                    .background {
                        if !animate {
                            ContentLayoutCommit(selection: item) {
                                if incoming == nil, displayed == item, selection == item { didStart(item) }
                            }
                        }
                    }
            }
        }
        .onChange(of: selection) { _, next in
            latest = next
            prepare(next)
        }
    }

    private func withoutAnimation(_ action: () -> Void) {
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction, action)
    }

    private func prepare(_ next: Selection) {
        if !animate {
            guard next != displayed || incoming != nil else { return }
            // Hidden content needs no crossfade or appearance-driven staging.
            // Its layout probe acknowledges the newly mounted tree before reveal.
            withoutAnimation {
                preparationRevision += 1
                displayed = next
                incoming = nil
                moving = false
            }
            return
        }
        guard incoming == nil, next != displayed else { return }
        withoutAnimation { incoming = next }
    }

    private func start(_ next: Selection) {
        let revision = preparationRevision
        // onAppear occurs in the mount pass. Yield so this pass commits before motion.
        DispatchQueue.main.async {
            guard preparationRevision == revision, incoming == next, !moving else { return }
            if !animate {
                withoutAnimation {
                    displayed = next
                    incoming = nil
                    moving = false
                }
                DispatchQueue.main.async { prepare(latest) }
                return
            }
            TransitionRenderBudget.begin()
            PreparedMotionSignal.animationWillStart?()
            withAnimation(animation, completionCriteria: .removed) {
                moving = true
                didStart(next)
            } completion: {
                guard preparationRevision == revision else { return }
                withoutAnimation {
                    displayed = next
                    incoming = nil
                    moving = false
                }
                DispatchQueue.main.async { prepare(latest) }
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
