import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum IslandDesignTokens {
    /// Content inset from the panel edge. The expanded shell body starts
    /// `IslandShape.expandedShoulderInset` inside the panel, so the visible
    /// margin is the remainder.
    static let horizontalInset: CGFloat = IslandShape.expandedShoulderInset + 14
    static let headerBarHeight: CGFloat = 26
    static let circularDialSize: CGFloat = 88

    static let cardCornerRadius: CGFloat = 14
    static let subcardCornerRadius: CGFloat = 10

    static let cardFillOpacity: Double = 0.055
    static let cardStrokeOpacity: Double = 0.085
}

struct IslandRootView: View {
    @ObservedObject var model: AppState

    var body: some View {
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
                Color.black

                if model.activeTab == .media,
                   model.presentation.usesExpandedLayout || expansion > 0.001 {
                    IslandMediaShaderLayer(
                        media: model.nowPlaying,
                        settings: model.settings,
                        notchHeight: model.geometry.physicalNotchHeight,
                        isExpanded: model.presentation == .expanded && model.activeTab == .media,
                        revealProgress: contentProgress
                    )
                    .opacity(Double(contentProgress))
                }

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

                if model.presentation.usesExpandedLayout || expansion > 0.001 {
                    ExpandedIslandView(
                        model: model,
                        contentRevealProgress: contentProgress
                    )
                    .frame(
                        width: proxy.size.width,
                        height: NotchGeometry.contentHeight(for: model.activeTab),
                        alignment: .top
                    )
                    .padding(.top, model.geometry.physicalNotchHeight)
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                    .offset(y: -6 * (1 - contentProgress))
                    .opacity(contentProgress)
                    .allowsHitTesting(contentProgress > 0.92)
                    .accessibilityHidden(contentProgress < 0.92)
                }

                if let notice = model.notice, expansion > 0.5 {
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        NoticeView(message: notice)
                            .padding(.bottom, 12)
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                IslandShape(
                    hasPhysicalNotch: model.geometry.hasPhysicalNotch,
                    expansion: expansion
                )
                .stroke(
                    Color.white.opacity(0.02 + 0.035 * expansion),
                    lineWidth: 0.65
                )
                .allowsHitTesting(false)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
            .clipShape(IslandShape(
                hasPhysicalNotch: model.geometry.hasPhysicalNotch,
                expansion: expansion
            ))
            .shadow(
                color: .black.opacity(shadowOpacity),
                radius: 8 + 6 * expansion,
                y: 3 + 4 * expansion
            )
            // The camera cutout belongs to the display, not to a Space's window snapshot.
            // Keep that footprint transparent, including shadows, and paint nothing at idle.
            .mask {
                HardwareNotchExclusionMask(geometry: model.geometry)
                    .fill(style: FillStyle(eoFill: true))
            }
            .opacity(isHardwareOnly ? 0 : 1)
        }
        .contentShape(Rectangle())
        .onHover(perform: model.hoverChanged)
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
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Notchda 다이나믹 아일랜드")
        .animation(.easeOut(duration: 0.2), value: model.notice)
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

            var collectedURLs: [URL] = []
            let group = DispatchGroup()

            for provider in providers {
                group.enter()
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    if let url {
                        DispatchQueue.main.async {
                            collectedURLs.append(url)
                        }
                    }
                    group.leave()
                }
            }

            group.notify(queue: .main) {
                if !collectedURLs.isEmpty {
                    model.handleDroppedURLs(collectedURLs)
                }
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
        // Normalize shell expansion against the minimum expanded tab height (.media)
        // so switching between expanded tabs (.media, .shelf, .home) never drops
        // expansion or contentProgress below 1.0 or snaps the top notch shoulders.
        let fullShellExpandedHeight = geometry.size(
            for: .expanded,
            activity: collapsedActivity,
            activeTab: .media
        ).height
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

struct IslandMediaShaderLayer: View {
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @ObservedObject var media: NowPlayingService
    @ObservedObject var settings: AppSettings
    let notchHeight: CGFloat
    let isExpanded: Bool
    let revealProgress: CGFloat

    var body: some View {
        let track = media.track
        let accent = track?.accent ?? .fallback(for: "")
        let cacheKey = track?.artworkIdentifier ?? track?.logicalIdentifier ?? "idle"
        NotchShaderBackgroundView(
            accent: accent,
            artwork: track?.artwork,
            cacheKey: cacheKey,
            notchHeight: notchHeight,
            isPlaying: track?.isPlaying ?? false,
            isVisible: isExpanded && revealProgress > 0.35,
            reduceMotion: settings.reduceMotion || systemReduceMotion
        )
        .opacity(track == nil ? 0.22 : 1.0)
    }
}

struct HardwareNotchExclusionMask: Shape {
    let geometry: NotchGeometry

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        if let hardwareRect = geometry.hardwareCutoutRect(in: rect) {
            path.addPath(IslandShape(hasPhysicalNotch: true, expansion: 0).path(in: hardwareRect))
        }
        return path
    }
}

struct IslandShape: InsettableShape {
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
        let bottomRadius = collapsedRadius + (28 - collapsedRadius) * expansion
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

struct IslandTabSwitcher: View {
    @Binding var selectedTab: IslandExpandedTab
    var namespace: Namespace.ID

    var body: some View {
        HStack(spacing: 2) {
            ForEach(IslandExpandedTab.allCases) { tab in
                let isSelected = selectedTab == tab
                Button {
                    guard selectedTab != tab else { return }
                    withAnimation(.interactiveSpring(response: 0.22, dampingFraction: 0.84)) {
                        selectedTab = tab
                    }
                } label: {
                    Text(tab.rawValue)
                        .font(.system(size: 10.2, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.56))
                        .padding(.horizontal, 8)
                        .frame(height: 20)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(Color.white.opacity(0.20))
                                    .matchedGeometryEffect(id: "activeTabCapsule", in: namespace)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .frame(height: 24)
        .background(
            Capsule().fill(Color.white.opacity(0.075))
        )
        .overlay(
            Capsule().stroke(Color.white.opacity(0.11), lineWidth: 0.6)
        )
    }
}

/// Unified top bar below the physical notch safe zone so tab controls and contextual header actions never overlap.
struct IslandExpandedHeaderBar: View {
    @ObservedObject var model: AppState
    @ObservedObject var weather: WeatherService
    @ObservedObject var timer: TimerService
    @ObservedObject var nowPlaying: NowPlayingService
    @ObservedObject var hardware: HardwareControlService
    @ObservedObject var shelf: ShelfService
    @ObservedObject var clipboard: ClipboardService
    @ObservedObject var settings: AppSettings
    var tabNamespace: Namespace.ID

    var body: some View {
        HStack(spacing: 8) {
            contextualLeadingAccessory

            Spacer(minLength: 6)

            IslandTabSwitcher(
                selectedTab: $model.activeTab,
                namespace: tabNamespace
            )
        }
        .frame(height: IslandDesignTokens.headerBarHeight)
        .padding(.horizontal, IslandDesignTokens.horizontalInset)
    }

    @ViewBuilder
    private var contextualLeadingAccessory: some View {
        switch model.activeTab {
        case .home:
            HStack(spacing: 6) {
                if settings.weatherEnabled {
                    WeatherHeaderPillView(
                        weather: weather,
                        onOpen: model.openWeatherApp
                    )
                }

                if timer.isActive {
                    Button {
                        timer.beginTimeTextEditing()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: timer.phase == .completed ? "bell.badge.fill" : "timer")
                                .font(.system(size: 9.8, weight: .semibold))
                                .foregroundStyle(Color(red: 0.45, green: 0.84, blue: 1.0))
                            Text(timer.compactBadgeText)
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(Color.white.opacity(0.92))
                        }
                        .padding(.horizontal, 7)
                        .frame(height: 22)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                }
            }

        case .media:
            HStack(spacing: 6) {
                if let track = nowPlaying.track {
                    Button {
                        model.openSourceApp()
                    } label: {
                        HStack(spacing: 5.5) {
                            if let sourceIcon = MediaSourceIconResolver.icon(for: track) {
                                Image(nsImage: sourceIcon)
                                    .resizable()
                                    .interpolation(.high)
                                    .aspectRatio(contentMode: .fit)
                                    .frame(width: 13, height: 13)
                                    .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
                            } else {
                                Image(systemName: "play.circle.fill")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(track.accent.color)
                            }

                            Text(track.sourceName)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Color.white.opacity(0.92))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)

                            AudioWaveformView(
                                isPlaying: track.isPlaying,
                                isVisible: true,
                                barCount: 4,
                                tint: track.accent.color,
                                glowRadius: 1.8,
                                reduceMotion: model.settings.reduceMotion
                            )
                            .frame(width: 16, height: 10)

                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 7.8, weight: .bold))
                                .foregroundStyle(Color.white.opacity(0.54))
                        }
                        .padding(.horizontal, 8.5)
                        .frame(height: 22)
                        .background(
                            Capsule()
                                .fill(Color.white.opacity(0.09))
                                .overlay(
                                    Capsule()
                                        .strokeBorder(Color.white.opacity(0.11), lineWidth: 0.5)
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .fixedSize(horizontal: true, vertical: false)
                    .help("\(track.sourceName) 열기")
                }

                MediaHeaderVolumePillView(
                    hardware: hardware,
                    tint: nowPlaying.track?.accent.color ?? Color.white.opacity(0.90),
                    onInteractionChanged: model.setHardwareInteractionActive
                )
                .fixedSize(horizontal: true, vertical: false)
            }

        case .shelf:
            HStack(spacing: 6) {
                HStack(spacing: 2) {
                    ForEach(ShelfSubMode.allCases) { mode in
                        let isSelected = model.shelfSubMode == mode
                        Button {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                model.shelfSubMode = mode
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: mode == .files ? "tray.fill" : "doc.on.clipboard")
                                    .font(.system(size: 9.5, weight: .semibold))
                                Text(mode.rawValue)
                                    .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                            }
                            .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.55))
                            .padding(.horizontal, 8)
                            .frame(height: 20)
                            .background(
                                Capsule().fill(isSelected ? Color.white.opacity(0.18) : Color.clear)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .frame(height: 24)
                .background(Capsule().fill(Color.white.opacity(0.07)))
                .overlay(Capsule().stroke(Color.white.opacity(0.09), lineWidth: 0.5))

                if model.shelfSubMode == .files {
                    if !shelf.items.isEmpty {
                        Text("\(shelf.items.count)")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Color.white.opacity(0.88))
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Color.white.opacity(0.12)))

                        Button("비우기") {
                            withAnimation(.easeOut(duration: 0.16)) {
                                shelf.clearAll()
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 9.8, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.55))
                    }
                } else if settings.clipboardHistoryEnabled && !clipboard.isScreenLocked {
                    Text("\(clipboard.items.count)")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color.white.opacity(0.88))
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(Color.white.opacity(0.12)))

                    Button(settings.clipboardHistoryPaused ? "재개" : "일시중지") {
                        clipboard.togglePause()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 9.8, weight: .medium))
                    .foregroundStyle(
                        settings.clipboardHistoryPaused
                            ? Color.orange
                            : Color.white.opacity(0.62)
                    )

                    if !clipboard.items.isEmpty {
                        Button("비우기") {
                            clipboard.clearAll(includePinned: false)
                        }
                        .buttonStyle(.plain)
                        .help("고정한 항목은 남깁니다")
                        .font(.system(size: 9.8, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.52))
                    }
                }
            }
        }
    }
}

struct ExpandedIslandView: View {
    @ObservedObject var model: AppState
    let contentRevealProgress: CGFloat
    @Namespace private var tabPillNamespace

    private func tabBodyHeight(for tab: IslandExpandedTab) -> CGFloat {
        max(120, NotchGeometry.contentHeight(for: tab) - 38)
    }

    var body: some View {
        VStack(spacing: 6) {
            IslandExpandedHeaderBar(
                model: model,
                weather: model.weather,
                timer: model.timer,
                nowPlaying: model.nowPlaying,
                hardware: model.hardware,
                shelf: model.shelf,
                clipboard: model.clipboard,
                settings: model.settings,
                tabNamespace: tabPillNamespace
            )
            .opacity(contentRevealProgress)
            .padding(.top, 6)

            ZStack(alignment: .top) {
                switch model.activeTab {
                case .home:
                    HomeTabCardView(
                        model: model,
                        contentRevealProgress: contentRevealProgress
                    )
                    .frame(height: tabBodyHeight(for: .home), alignment: .top)
                    .transition(.opacity)
                case .media:
                    MediaView(
                        model: model,
                        contentRevealProgress: contentRevealProgress
                    )
                    .frame(height: tabBodyHeight(for: .media), alignment: .top)
                    .transition(.opacity)
                case .shelf:
                    ShelfTabView(
                        model: model,
                        shelf: model.shelf,
                        clipboard: model.clipboard,
                        settings: model.settings,
                        contentRevealProgress: contentRevealProgress,
                        onDropURLs: model.handleDroppedURLs
                    )
                    .frame(height: tabBodyHeight(for: .shelf), alignment: .top)
                    .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }
}

struct NoticeView: View {
    let message: String

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .lineLimit(2)
        }
        .font(.system(size: 10.5, weight: .medium))
        .padding(.horizontal, 12)
        .frame(minHeight: 30)
        .background(Capsule().fill(Color(nsColor: .windowBackgroundColor).opacity(0.96)))
        .overlay(Capsule().stroke(.white.opacity(0.1), lineWidth: 0.5))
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

/// Shows the pointing-hand cursor while hovered and always balances the
/// cursor stack, including when the view disappears mid-hover.
struct PointingHandCursorModifier: ViewModifier {
    @State private var isPushed = false

    func body(content: Content) -> some View {
        content
            .onHover { hovering in
                if hovering, !isPushed {
                    NSCursor.pointingHand.push()
                    isPushed = true
                } else if !hovering {
                    popIfNeeded()
                }
            }
            .onDisappear(perform: popIfNeeded)
    }

    private func popIfNeeded() {
        guard isPushed else { return }
        NSCursor.pop()
        isPushed = false
    }
}

extension View {
    func pointingHandCursor() -> some View {
        modifier(PointingHandCursorModifier())
    }
}
