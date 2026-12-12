import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Values from docs/DESIGN.md. Views use these rather than literal sizes,
/// radii and opacities.
nonisolated enum IslandDesignTokens {
    // Layout
    /// Content inset from the shell body edge. Equal to the shell radius minus
    /// the card radius, so corner cards stay concentric with the shell.
    static let contentInset: CGFloat = shellBottomRadius - cardRadius
    /// Content inset from the panel edge. The expanded shell body starts
    /// `IslandShape.expandedShoulderInset` inside the panel.
    static let horizontalInset: CGFloat = IslandShape.expandedShoulderInset + contentInset
    static let bodyTopInset: CGFloat = 6
    static let spacing: CGFloat = 8
    static let earControlHeight: CGFloat = 28

    // Radii
    static let shellBottomRadius: CGFloat = 28
    static let cardRadius: CGFloat = 14
    static let innerRadius: CGFloat = 10

    // Hairline
    static let hairlineWidth: CGFloat = 0.5
    static let hairline = Color.white.opacity(0.09)

    // Text
    static let primaryText = Color.white.opacity(0.95)
    static let secondaryText = Color.white.opacity(0.60)
    static let tertiaryText = Color.white.opacity(0.55)

    // Fill
    static let cardFill = Color.white.opacity(0.06)
    static let controlFill = Color.white.opacity(0.10)
    static let selectedFill = Color.white.opacity(0.18)

    static let emphasizedBorder = Color.white.opacity(0.38)
    static let subtleBorder = Color.white.opacity(0.18)
    static let inactiveTrack = Color.white.opacity(0.18)

    // State
    /// A timer in its final ten seconds.
    static let urgentTint = Color(red: 1.0, green: 0.62, blue: 0.22)

    // Type
    static let titleSize: CGFloat = 16
    static let bodySize: CGFloat = 12
    static let labelSize: CGFloat = 11
    static let captionSize: CGFloat = 10

    // Motion
    static let spring = Animation.spring(response: 0.26, dampingFraction: 0.86)
    static let shellExpandSpring = Animation.spring(response: 0.36, dampingFraction: 0.82, blendDuration: 0.08)
    static let shellCollapseSpring = Animation.spring(response: 0.32, dampingFraction: 0.94, blendDuration: 0.06)
    static let tabHeightSpring = Animation.spring(response: 0.30, dampingFraction: 0.88, blendDuration: 0.06)
    static let wingSpring = Animation.spring(response: 0.30, dampingFraction: 0.86, blendDuration: 0.06)
    static let tabCapsuleSpring = Animation.spring(response: 0.30, dampingFraction: 0.78, blendDuration: 0.05)
    static let controlPressSpring = Animation.spring(response: 0.20, dampingFraction: 0.72)
    static let reduceMotionAnimation = Animation.easeOut(duration: 0.14)
    static let contentRise: CGFloat = 4
    /// Content crossfade with a short rise.
    @MainActor static var contentTransition: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .offset(y: contentRise)),
            removal: .opacity
        )
    }
}

extension View {
    /// Card surface: white 6% with a hairline, continuous corners.
    func islandCard(
        radius: CGFloat = IslandDesignTokens.cardRadius,
        fill: Color = IslandDesignTokens.cardFill,
        stroke: Color = IslandDesignTokens.hairline
    ) -> some View {
        modifier(IslandCardSurface(radius: radius, fill: fill, stroke: stroke))
    }
}

private struct IslandCardSurface: ViewModifier {
    let radius: CGFloat
    let fill: Color
    let stroke: Color
    @Environment(\.outputDeviceSurface) private var outputDeviceSurface
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if outputDeviceSurface {
            content.background(shape.fill(reduceTransparency ? Color(red: 24 / 255, green: 26 / 255, blue: 31 / 255) : contrast == .increased ? .black.opacity(0.60) : fill))
                .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.30), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom), lineWidth: 0.5))
                .overlay(shape.strokeBorder(reduceTransparency ? .white.opacity(0.18) : contrast == .increased ? .white.opacity(0.42) : stroke,
                    lineWidth: reduceTransparency || contrast == .increased ? 1 : 0.5))
        } else {
            content.background(shape.fill(fill))
                .overlay(shape.strokeBorder(stroke, lineWidth: IslandDesignTokens.hairlineWidth))
        }
    }
}

struct IslandRootView: View {
    let model: AppState
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shellSize = model.geometry.size(for: model.presentation, activity: model.collapsedActivity, activeTab: model.activeTab)
        GeometryReader { proxy in
            let expansion = shellExpansion(for: proxy.size)
            let ornamentReveal = compactOrnamentReveal(for: proxy.size)
            let compactOpacity = 1 - smootherStep(unitClamp(expansion / 0.22))
            let contentProgress = smootherStep(unitClamp((expansion - 0.06) / 0.78))
            let compactShadowOpacity = 0.05 + 0.11 * ornamentReveal
            let shadowOpacity = compactShadowOpacity + (0.24 - compactShadowOpacity) * expansion
            let isHardwareOnly = model.geometry.hasPhysicalNotch
                && model.collapsedActivity == .none
                && !model.presentation.usesExpandedLayout
                && expansion <= 0.001

            ZStack(alignment: .top) {
                // The NSPanel bounds are the only source of shell size. This
                // surface never adopts a future intrinsic width or height.
                IslandBodyBackdrop(headerHeight: model.geometry.headerHeight, expansion: expansion, continuous: model.activeTab != .media)

                Group {
                    MediaAmbientBackground(
                        incoming: model.nowPlaying.track,
                        playing: model.nowPlaying.isPlaying,
                        enabled: !model.settings.reduceMotion,
                        visible: model.presentation.usesExpandedLayout && model.activeTab == .media,
                        headerHeight: model.geometry.headerHeight
                    )
                    .mask {
                        VStack(spacing: 0) {
                            Color.clear.frame(height: model.geometry.headerHeight)
                            Image(decorative: VerticalGradientTexture.ambientMask, scale: 1).resizable().interpolation(.high)
                        }
                    }
                    .opacity(model.activeTab == .media ? contentProgress : 0)
                }

                if compactOpacity > 0 {
                    CollapsedView(
                        geometry: model.geometry,
                        media: model.nowPlaying,
                        timer: model.timer,
                        activity: model.collapsedActivity,
                        mediaRevealProgress: ornamentReveal,
                        shellExpansion: expansion,
                        settings: model.settings
                    )
                    .opacity(compactOpacity)
                    .allowsHitTesting(false)
                }

                if !model.auditBackgroundOnly {
                    ExpandedIslandView(model: model)
                    .equatable()
                    .frame(width: NotchGeometry.expandedWidth, height: model.geometry.headerHeight + NotchGeometry.contentHeight(for: model.activeTab), alignment: .top)
                    .scaleEffect(x: reducedMotion ? 1 : 0.92 + 0.08 * contentProgress,
                                 y: reducedMotion ? 1 : 0.88 + 0.12 * contentProgress, anchor: .top)
                    .offset(y: reducedMotion ? 0 : IslandDesignTokens.contentRise * (1 - contentProgress))
                    .opacity(contentProgress)
                    .allowsHitTesting(contentProgress > 0.92)
                    .accessibilityHidden(contentProgress < 0.92)
                }

                Image(decorative: VerticalGradientTexture.rim, scale: 1)
                    .resizable().interpolation(.high)
                    .opacity((contrast == .increased ? 0.30 : 0.12) * expansion)
                    .mask {
                        IslandShape(hasPhysicalNotch: model.geometry.hasPhysicalNotch, expansion: expansion)
                            .stroke(.white, lineWidth: contrast == .increased ? 1 : 0.5)
                    }
                .allowsHitTesting(false)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
            .clipShape(IslandShape(
                hasPhysicalNotch: model.geometry.hasPhysicalNotch,
                expansion: expansion
            ))
            .background {
                let silhouette = IslandShape(hasPhysicalNotch: model.geometry.hasPhysicalNotch, expansion: expansion)
                silhouette.fill(.black)
                    .shadow(color: .black.opacity(shadowOpacity), radius: 8 + 6 * expansion, y: 3 + 4 * expansion)
                    .overlay { silhouette.fill(.black).blendMode(.destinationOut) }
                    .compositingGroup()
                    .allowsHitTesting(false)
            }
            // The camera cutout belongs to the display, not to a Space's window snapshot.
            // Keep that footprint transparent, including shadows, and paint nothing at idle.
            .clipShape(HardwareNotchExclusionMask(geometry: model.geometry), style: FillStyle(eoFill: true))
            .opacity(isHardwareOnly ? 0 : 1)
        }
        .frame(width: shellSize.width, height: shellSize.height, alignment: .top)
        .animation(reducedMotion ? IslandDesignTokens.reduceMotionAnimation : IslandDesignTokens.wingSpring, value: model.collapsedActivity)
        .animation(reducedMotion ? IslandDesignTokens.reduceMotionAnimation : IslandDesignTokens.tabHeightSpring, value: model.activeTab)
        .animation(reducedMotion ? IslandDesignTokens.reduceMotionAnimation : model.presentation.usesExpandedLayout ? IslandDesignTokens.shellExpandSpring : IslandDesignTokens.shellCollapseSpring, value: model.presentation)
        .contentShape(IslandShape(hasPhysicalNotch: model.geometry.hasPhysicalNotch, expansion: model.presentation.usesExpandedLayout ? 1 : 0))
        .allowsHitTesting(!model.isReadmeDemo || model.isQAScene)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.interactionPreview, model.interactionPreview)
        .environment(\.keyboardNavigation, model.keyboardNavigation)
        .environment(\.islandReduceMotion, reducedMotion)
        .onChange(of: model.presentation) { _, _ in TransitionRenderBudget.begin() }
        .onChange(of: model.activeTab) { _, _ in TransitionRenderBudget.begin() }
        .onReceive(NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)) { _ in model.setMenuInteractionActive(true) }
        .onReceive(NotificationCenter.default.publisher(for: NSMenu.didEndTrackingNotification)) { _ in model.setMenuInteractionActive(false) }
        .simultaneousGesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in model.setButtonInteractionActive(true) }
            .onEnded { _ in model.setButtonInteractionActive(false) })
        .modifier(IslandNativeInteractions(model: model))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Notchda 다이나믹 아일랜드")
        .focusEffectDisabled()
        // Keep SwiftUI glass controls in the same active, non-key appearance.
        .environment(\.controlActiveState, .active)
        .environment(\.colorScheme, .dark)
    }

    private var reducedMotion: Bool {
        model.settings.reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private struct IslandNativeInteractions: ViewModifier {
        @Environment(\.auditImageRendering) private var auditImageRendering
        let model: AppState

        func body(content: Content) -> some View {
            if auditImageRendering || (model.isReadmeDemo && !model.isQAScene) {
                content
            } else {
                content
                    .onDisappear { model.resetTransientInteractions() }
                    .onDrop(of: [.fileURL], delegate: IslandDropDelegate(model: model))
                    .contextMenu {
                        Button(model.presentation == .expanded ? "아일랜드 닫기" : "아일랜드 열기") {
                            model.toggleExpanded()
                        }
                        Divider()
                        Button("설정…") {
                            model.openSettings()
            }
        }
            }
        }
    }

    private struct IslandDropDelegate: DropDelegate {
        let model: AppState

        func dropEntered(info: DropInfo) {
            model.expandForDrop()
        }

        func dropUpdated(info: DropInfo) -> DropProposal? {
            DropProposal(operation: .copy)
        }

        func performDrop(info: DropInfo) -> Bool {
            let providers = info.itemProviders(for: [.fileURL])
            guard !providers.isEmpty else { return false }

            Task {
                let urls = await providers.loadFileURLs()
                if !urls.isEmpty { model.handleDroppedURLs(urls) }
            }
            return true
        }
    }

    static func shellExpansion(
        for size: CGSize,
        geometry: NotchGeometry,
        collapsedActivity: CollapsedNotchActivity
    ) -> CGFloat {
        let collapsedHeight = geometry.size(for: .collapsed, activity: collapsedActivity).height
        // Normalize shell expansion against the shortest expanded tab so
        // switching between tabs never drops expansion or contentProgress
        // below 1.0 or snaps the top notch shoulders.
        let fullShellExpandedHeight = IslandExpandedTab.allCases.map {
            geometry.size(for: .expanded, activity: collapsedActivity, activeTab: $0).height
        }.min() ?? collapsedHeight
        return min(max((size.height - collapsedHeight) / max(1, fullShellExpandedHeight - collapsedHeight), 0), 1)
    }

    private func shellExpansion(for size: CGSize) -> CGFloat {
        Self.shellExpansion(
            for: size,
            geometry: model.geometry,
            collapsedActivity: model.collapsedActivity
        )
    }

    private func compactOrnamentReveal(for size: CGSize) -> CGFloat {
        let idleWidth = model.geometry.size(for: .collapsed, activity: .none).width
        let activeTargetActivity: CollapsedNotchActivity = model.collapsedActivity == .none ? .music : model.collapsedActivity
        let activeWidth = model.geometry.size(for: .collapsed, activity: activeTargetActivity).width
        return unitClamp((size.width - idleWidth) / max(1, activeWidth - idleWidth))
    }

    private func unitClamp(_ value: CGFloat) -> CGFloat {
        min(max(value, 0), 1)
    }

    private func smootherStep(_ value: CGFloat) -> CGFloat {
        let x = unitClamp(value)
        return x * x * x * (x * (x * 6 - 15) + 10)
    }
}

nonisolated struct HardwareNotchExclusionMask: Shape {
    let geometry: NotchGeometry

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        if let hardwareRect = geometry.hardwareCutoutRect(in: rect) {
            path.addPath(IslandShape(hasPhysicalNotch: true, expansion: 0).path(in: hardwareRect))
        }
        return path
    }
}

nonisolated struct IslandShape: InsettableShape {
    static let expandedShoulderInset: CGFloat = 16

    let hasPhysicalNotch: Bool
    /// Continuous value so the silhouette itself morphs with the panel frame.
    /// A Bool here causes SwiftUI to snap the corner radius on hover.
    var expansion: CGFloat
    var insetAmount: CGFloat = 0

    var animatableData: CGFloat {
        get { expansion }
        set { expansion = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let rect = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let compactShoulderInset: CGFloat = hasPhysicalNotch ? 8 : 12
        let expandedShoulderInset = Self.expandedShoulderInset
        let shoulderInset = compactShoulderInset
            + (expandedShoulderInset - compactShoulderInset) * expansion
        let compactShoulderDepth: CGFloat = hasPhysicalNotch ? 10 : 14
        let expandedShoulderDepth: CGFloat = 20
        let shoulderDepth = compactShoulderDepth
            + (expandedShoulderDepth - compactShoulderDepth) * expansion
        let collapsedRadius: CGFloat = hasPhysicalNotch ? 12 : 19
        let bottomRadius = collapsedRadius
            + (IslandDesignTokens.shellBottomRadius - collapsedRadius) * expansion
        let curve: CGFloat = 0.552_284_75
        let bodyMinX = rect.minX + shoulderInset
        let bodyMaxX = rect.maxX - shoulderInset
        var path = Path()

        // The top span is wider than the body. Each shoulder then folds
        // inward through a quintic Bezier whose first two and last two control
        // vectors are collinear. That gives the straight top edge and the
        // vertical side a visually G2-continuous, subtle concave fillet.
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        for step in 1...28 {
            let point = shoulderPoint(
                t: CGFloat(step) / 28,
                inset: shoulderInset,
                depth: shoulderDepth
            )
            path.addLine(to: CGPoint(
                x: rect.maxX - point.x,
                y: rect.minY + point.y
            ))
        }

        path.addLine(to: CGPoint(x: bodyMaxX, y: rect.maxY - bottomRadius))
        path.addCurve(
            to: CGPoint(x: bodyMaxX - bottomRadius, y: rect.maxY),
            control1: CGPoint(x: bodyMaxX, y: rect.maxY - bottomRadius + bottomRadius * curve),
            control2: CGPoint(x: bodyMaxX - bottomRadius + bottomRadius * curve, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: bodyMinX + bottomRadius, y: rect.maxY))
        path.addCurve(
            to: CGPoint(x: bodyMinX, y: rect.maxY - bottomRadius),
            control1: CGPoint(x: bodyMinX + bottomRadius - bottomRadius * curve, y: rect.maxY),
            control2: CGPoint(x: bodyMinX, y: rect.maxY - bottomRadius + bottomRadius * curve)
        )
        path.addLine(to: CGPoint(x: bodyMinX, y: rect.minY + shoulderDepth))
        for step in stride(from: 27, through: 0, by: -1) {
            let point = shoulderPoint(
                t: CGFloat(step) / 28,
                inset: shoulderInset,
                depth: shoulderDepth
            )
            path.addLine(to: CGPoint(
                x: rect.minX + point.x,
                y: rect.minY + point.y
            ))
        }
        path.closeSubpath()
        return path
    }

    /// Quintic Bezier with horizontal P0-P1-P2 and vertical P3-P4-P5.
    /// This makes curvature approach zero where the shoulder meets either
    /// straight edge instead of producing a generic rounded-rectangle corner.
    private func shoulderPoint(t: CGFloat, inset: CGFloat, depth: CGFloat) -> CGPoint {
        let t2 = t * t
        let t3 = t2 * t
        let t4 = t3 * t
        let t5 = t4 * t
        let u = 1 - t
        let u2 = u * u
        let u3 = u2 * u
        let u4 = u3 * u
        let u5 = u4 * u
        let weights = (
            u5,
            5 * u4 * t,
            10 * u3 * t2,
            10 * u2 * t3,
            5 * u * t4,
            t5
        )

        let x = inset * (
            0.30 * weights.1
                + 0.68 * weights.2
                + weights.3
                + weights.4
                + weights.5
        )
        let y = depth * (
            0.32 * weights.3
                + 0.70 * weights.4
                + weights.5
        )
        return CGPoint(x: x, y: y)
    }

    func inset(by amount: CGFloat) -> IslandShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }
}

struct ExpandedIslandView: View, Equatable {
    let model: AppState

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.model === rhs.model }

    @Environment(\.islandReduceMotion) private var reduceMotion
    var body: some View {
        let _ = reportBodyChanges()
        VStack(spacing: 0) {
            IslandHeaderView(model: model)
            ZStack(alignment: .top) {
                ForEach(IslandExpandedTab.allCases, id: \.self) { tab in
                    StableTabContent(model: model, tab: tab)
                        .equatable()
                        .frame(height: NotchGeometry.contentHeight(for: tab), alignment: .top)
                        .modifier(RetainedIslandContent(visible: tab == model.activeTab,
                            interactive: tab == model.activeTab && model.presentation.usesExpandedLayout,
                            animation: reduceMotion ? IslandDesignTokens.reduceMotionAnimation : IslandDesignTokens.tabHeightSpring,
                            rise: reduceMotion ? 0 : IslandDesignTokens.contentRise))
                }
            }
            .frame(maxWidth: .infinity, alignment: .top)
            .frame(height: NotchGeometry.contentHeight(for: model.activeTab), alignment: .top)
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .animation(reduceMotion ? IslandDesignTokens.reduceMotionAnimation : IslandDesignTokens.tabHeightSpring, value: model.activeTab)
    }
    private func reportBodyChanges() {
        if CommandLine.arguments.contains("--motion-body-changes") { Self._printChanges() }
    }

}

/// Retain layout and local state while matching asymmetric insertion/removal motion.
struct RetainedIslandContent: ViewModifier {
    let visible: Bool
    let interactive: Bool
    let animation: Animation
    var rise: CGFloat = 0
    @State private var opacity: Double
    @State private var offset: CGFloat
    @State private var generation = 0

    init(visible: Bool, interactive: Bool, animation: Animation, rise: CGFloat = 0) {
        self.visible = visible
        self.interactive = interactive
        self.animation = animation
        self.rise = rise
        _opacity = State(initialValue: visible ? 1 : 0)
        _offset = State(initialValue: visible ? 0 : rise)
    }

    func body(content: Content) -> some View {
        content
            .opacity(opacity)
            .offset(y: offset)
            .allowsHitTesting(interactive)
            .disabled(!interactive)
            .accessibilityHidden(!interactive)
            .environment(\.islandTabActive, interactive)
            .onChange(of: visible) { _, shown in
                generation += 1
                let currentGeneration = generation
                withAnimation(animation, completionCriteria: .removed) {
                    opacity = shown ? 1 : 0
                    if shown { offset = 0 }
                } completion: {
                    guard !shown, generation == currentGeneration else { return }
                    var transaction = Transaction(animation: nil)
                    transaction.disablesAnimations = true
                    withTransaction(transaction) { offset = rise }
                }
            }
    }
}

private struct StableTabContent: View, Equatable {
    let model: AppState
    let tab: IslandExpandedTab
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.model === rhs.model && lhs.tab == rhs.tab }
    var body: some View {
        let _ = reportChanges()
        content
    }
    private func reportChanges() {
        if CommandLine.arguments.contains("--motion-body-changes") { Self._printChanges() }
    }
    @ViewBuilder private var content: some View {
        switch tab {
        case .home: HomeTabCardView(model: model)
        case .media: MediaView(model: model)
        case .shelf: ShelfTabView(model: model, shelf: model.shelf, clipboard: model.clipboard,
            settings: model.settings, onDropURLs: model.handleDroppedURLs)
        }
    }
}

private struct IslandReduceMotionKey: EnvironmentKey { static let defaultValue = false }
private struct IslandTabActiveKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    var islandReduceMotion: Bool {
        get { self[IslandReduceMotionKey.self] }
        set { self[IslandReduceMotionKey.self] = newValue }
    }
    var islandTabActive: Bool {
        get { self[IslandTabActiveKey.self] }
        set { self[IslandTabActiveKey.self] = newValue }
    }
}

extension Int {
    var clockText: String {
        let safe = Swift.max(0, self)
        let hours = safe / 3600
        let minutes = (safe % 3600) / 60
        let seconds = safe % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }
}

/// Shows the requested cursor while hovered and always balances the
/// cursor stack, including when the view disappears mid-hover.
enum IslandCursor {
    case link, grab

    var native: NSCursor { self == .link ? .pointingHand : .openHand }
}

private struct IslandCursorModifier: ViewModifier {
    let cursor: IslandCursor
    @State private var isPushed = false

    func body(content: Content) -> some View {
        if #available(macOS 15, *) {
            content.pointerStyle(cursor == .link ? .link : .grabIdle)
        } else {
            content
                .onHover { hovering in
                    if hovering, !isPushed {
                        cursor.native.push()
                        isPushed = true
                    } else if !hovering {
                        popIfNeeded()
                    }
                }
                .onDisappear(perform: popIfNeeded)
        }
    }

    private func popIfNeeded() {
        guard isPushed else { return }
        NSCursor.pop()
        isPushed = false
    }
}

extension View {
    func islandCursor(_ cursor: IslandCursor) -> some View {
        modifier(IslandCursorModifier(cursor: cursor))
    }

    func pointingHandCursor() -> some View {
        islandCursor(.link)
    }
}

struct IslandCapsuleButton: View {
    let title: String
    let prominent: Bool
    let height: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: IslandDesignTokens.labelSize, weight: .semibold))
                .foregroundStyle(controlForeground(prominent: prominent))
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .islandControlGlass(Capsule(), fill: prominent ? IslandDesignTokens.primaryText : IslandDesignTokens.controlFill)
                .contentShape(Capsule())
        }
        .buttonStyle(IslandInteractionButtonStyle())
    }
}
