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
                    .allowsHitTesting(interactive && visible && !entering)
                    .disabled(!interactive || !visible || entering)
                    .accessibilityHidden(!interactive || !visible || entering)
                    .environment(\.islandTabActive, interactive && visible && !entering)
                    .onAppear {
                        if entering { start(item) }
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
        guard incoming == nil, next != displayed else { return }
        withoutAnimation { incoming = next }
    }

    private func start(_ next: Selection) {
        // onAppear occurs in the mount pass. Yield so this pass commits before motion.
        DispatchQueue.main.async {
            guard incoming == next, !moving else { return }
            if !animate {
                withoutAnimation {
                    displayed = next
                    incoming = nil
                    moving = false
                    didStart(next)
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
