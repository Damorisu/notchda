import AppKit
import SwiftUI

enum ControlSliderAxis {
    case horizontal
    case vertical

    func fraction(at point: CGPoint, in size: CGSize) -> Double? {
        guard size.width > 0, size.height > 0,
              point.x.isFinite, point.y.isFinite else { return nil }
        let fraction = self == .vertical
            ? 1 - point.y / size.height
            : point.x / size.width
        return Double(min(max(fraction, 0), 1))
    }
}

/// A filled surface: the whole control is the drag target, rather than a tiny thumb.
struct ControlCenterSlider: View {
    @Environment(\.islandReduceTransparency) private var reduceTransparency
    @Environment(\.islandContrast) private var contrast
    @Environment(\.islandKeyboardNavigation) private var keyboardNavigation
    @Environment(\.auditImageRendering) private var auditImageRendering
    @Environment(\.islandSystemReduceMotion) private var systemReduceMotion
    let title: String
    let symbol: String
    let state: HardwareSliderState
    var axis: ControlSliderAxis = .vertical
    var reduceMotion = false
    let onChange: (Double) -> Void
    let onStep: (Int) -> Void
    let onOpenSettings: () -> Void
    var onToggleMute: (() -> Void)?
    var onInteractionChanged: (Bool) -> Void = { _ in }

    @State private var dragFraction: Double?
    @State private var hardwareInput = ContinuousControlInput()
    @State private var isHovered = false
    @FocusState private var isKeyboardFocused: Bool

    private var isVertical: Bool { axis == .vertical }
    private var isDragging: Bool { dragFraction != nil }
    private var shownFraction: Double {
        dragFraction ?? (state.isMuted ? 0 : state.level)
    }
    private var accessibilityValueText: String {
        guard state.isSupported else { return "—" }
        if let dragFraction {
            return HardwareLevelPolicy.formatPercentage(dragFraction)
        }
        return state.isMuted ? "음소거" : state.formattedPercent
    }
    private var motion: Animation? {
        reduceMotion || systemReduceMotion ? nil : .easeOut(duration: 0.12)
    }

    var body: some View {
        surface
        .contextMenu {
            if let onToggleMute {
                Button(state.isMuted ? "음소거 해제" : "음소거", action: onToggleMute)
                    .disabled(!state.isSupported)
                Divider()
            }
            Button("\(title) 설정…", action: onOpenSettings)
        }
        .onDisappear(perform: finishInteraction)
    }

    private var surface: some View {
        GeometryReader { proxy in
            visualSurface(in: proxy.size)
                .contentShape(Capsule())
                .gesture(dragGesture(in: proxy.size), including: state.isSupported ? .all : .none)
                .background {
                    if !auditImageRendering {
                        ScrollWheelStepView { steps in
                            guard state.isSupported else { return }
                            onStep(steps)
                        }
                    }
                }
                .onTapGesture {
                    if !state.isSupported { onOpenSettings() }
                }
        }
        .scaleEffect(isDragging ? 0.96 : 1)
        .pointingHandCursor()
        .animation(motion, value: isDragging)
        .onHover { isHovered = $0 }
        .help(state.isSupported
            ? "\(state.statusText) · 드래그로 연속 조절 · 스크롤과 방향키로 미세 조절"
            : "\(state.statusText) · 클릭하여 시스템 설정 열기")
        .focusable(state.isSupported)
        .focused($isKeyboardFocused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.upArrow, .rightArrow, .downArrow, .leftArrow], action: adjustFromKeyboard)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(state.isSupported ? accessibilityValueText : "조절 지원 안 됨")
        .accessibilityHint(state.isSupported ? "위아래로 조절" : "시스템 설정에서 확인")
        .accessibilityAdjustableAction { direction in
            guard state.isSupported else { return }
            switch direction {
            case .increment: onStep(1)
            case .decrement: onStep(-1)
            @unknown default: break
            }
        }
    }

    private func visualSurface(in size: CGSize) -> some View {
        let fillSize = CGSize(
            width: isVertical ? size.width : size.width * shownFraction,
            height: isVertical ? size.height * shownFraction : size.height
        )
        let fillAlignment: Alignment = isVertical ? .bottom : .leading
        let shape = Capsule()

        return ZStack {
            // Native glass can composite above the masked fill and symbols.
            // Keep this masked control on its original opaque rendering path.
            shape.fill(reduceTransparency ? Color(white: 0.16) : .black.opacity(isHovered || isDragging ? 0.24 : 0.34))
                .overlay(shape.fill(.white.opacity(reduceTransparency ? 0 : 0.06)))

            surfaceContent(tint: state.isSupported ? IslandDesignTokens.primaryText : IslandDesignTokens.tertiaryText)

            // 마스크로 아이콘 색을 채움 경계에서 반전한다. 오프스크린 `cacheDisplay` 캡처는 마스크를 그리지 않는다.
            ZStack {
                LinearGradient(colors: [.white.opacity(0.95), .white.opacity(0.86)], startPoint: .top, endPoint: .bottom)
                surfaceContent(tint: Color.black.opacity(0.84))
            }
            .frame(width: size.width, height: size.height)
            .mask(alignment: fillAlignment) {
                Rectangle()
                    .fill(Color.white)
                    .frame(width: fillSize.width, height: fillSize.height)
            }
            .opacity(state.isSupported ? 1 : 0)
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(.black.opacity(0.18), lineWidth: 0.5)
                .overlay(shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.22), .clear], startPoint: .top, endPoint: .bottom), lineWidth: 0.5))
                .allowsHitTesting(false)
        }
        .overlay {
            if isKeyboardFocused && keyboardNavigation {
                shape.strokeBorder(.black.opacity(0.45), lineWidth: 3.5)
                    .overlay(shape.strokeBorder(.white.opacity(0.85), lineWidth: 2))
                    .padding(-2)
                    .allowsHitTesting(false)
            } else if contrast == .increased {
                shape.strokeBorder(.white.opacity(0.50), lineWidth: 1).allowsHitTesting(false)
            }
        }
        .overlay(alignment: isVertical ? .top : .trailing) {
            if state.lastWriteFailed {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.system(size: IslandDesignTokens.captionSize))
                    .foregroundStyle(Color.orange)
                    .padding(isVertical ? 10 : 8)
            }
        }
        .animation(isDragging ? nil : motion, value: shownFraction)
        .animation(motion, value: isHovered)
        .animation(motion, value: isKeyboardFocused)
    }

    private func dragGesture(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { gesture in
                guard state.isSupported,
                      let fraction = axis.fraction(at: gesture.location, in: size) else { return }
                if !isDragging { onInteractionChanged(true) }
                dragFraction = fraction
                hardwareInput.submit(fraction, write: onChange)
            }
            .onEnded { _ in finishInteraction() }
    }

    private func surfaceContent(tint: Color) -> some View {
        Image(systemName: symbol)
            .font(.system(size: isVertical ? 20 : 13, weight: .medium))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(tint)
            .padding(isVertical ? .bottom : .leading, isVertical ? 16 : 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isVertical ? .bottom : .leading)
    }

    private func adjustFromKeyboard(_ press: KeyPress) -> KeyPress.Result {
        guard state.isSupported, press.modifiers.isEmpty else { return .ignored }
        switch press.key {
        case .upArrow, .rightArrow: onStep(1)
        case .downArrow, .leftArrow: onStep(-1)
        default: return .ignored
        }
        return .handled
    }

    private func finishInteraction() {
        let wasDragging = isDragging
        hardwareInput.finish()
        dragFraction = nil
        if wasDragging { onInteractionChanged(false) }
    }
}

/// Horizontal desktop swipes and inertial tails must never adjust hardware or the timer.
struct ControlScrollAccumulator {
    private var accumulatedDelta: CGFloat = 0

    mutating func reset() { accumulatedDelta = 0 }

    mutating func consume(
        deltaX: CGFloat,
        deltaY: CGFloat,
        isPrecise: Bool,
        isMomentum: Bool
    ) -> Int? {
        guard !isMomentum, deltaX.isFinite, deltaY.isFinite,
              abs(deltaY) > abs(deltaX) else {
            reset()
            return nil
        }
        if accumulatedDelta * deltaY < 0 { reset() }
        accumulatedDelta += deltaY
        let threshold: CGFloat = isPrecise ? 12 : 0.8
        guard abs(accumulatedDelta) >= threshold else { return nil }
        let direction = accumulatedDelta > 0 ? 1 : -1
        reset()
        return direction
    }
}

struct ScrollWheelStepView: NSViewRepresentable {
    let onStep: (Int) -> Void

    func makeNSView(context: Context) -> ScrollWheelCatcherView {
        let view = ScrollWheelCatcherView()
        view.onStep = onStep
        return view
    }

    func updateNSView(_ nsView: ScrollWheelCatcherView, context: Context) {
        nsView.onStep = onStep
    }

    final class ScrollWheelCatcherView: NSView {
        var onStep: ((Int) -> Void)?
        private var accumulator = ControlScrollAccumulator()

        override func scrollWheel(with event: NSEvent) {
            if event.phase.contains(.began) { accumulator.reset() }
            if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
                accumulator.reset()
                return
            }
            if let step = accumulator.consume(
                deltaX: event.scrollingDeltaX,
                deltaY: event.scrollingDeltaY,
                isPrecise: event.hasPreciseScrollingDeltas,
                isMomentum: !event.momentumPhase.isEmpty
            ) {
                onStep?(step)
            } else if abs(event.scrollingDeltaX) >= abs(event.scrollingDeltaY) {
                super.scrollWheel(with: event)
            }
        }
    }
}
