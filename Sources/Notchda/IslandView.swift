import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

enum IslandDesignTokens {
    static let spacingXS: CGFloat = 4
    static let spacingSM: CGFloat = 6
    static let spacingMD: CGFloat = 8
    static let spacingLG: CGFloat = 12
    static let spacingXL: CGFloat = 16

    static let horizontalInset: CGFloat = 18
    static let topHeaderInset: CGFloat = 6
    static let bottomContentInset: CGFloat = 10
    static let headerHeight: CGFloat = 26
    static let headerBarHeight: CGFloat = 26
    static let circularDialSize: CGFloat = 88

    static let radiusSmall: CGFloat = 7
    static let radiusMedium: CGFloat = 11
    static let radiusLarge: CGFloat = 14
    static let radiusAlbum: CGFloat = 16
    static let cardCornerRadius: CGFloat = 14
    static let subcardCornerRadius: CGFloat = 10

    static let cardFillOpacity: Double = 0.055
    static let cardStrokeOpacity: Double = 0.085
    static let surfaceFill = Color.white.opacity(0.055)
    static let surfaceElevatedFill = Color.white.opacity(0.085)
    static let surfaceStroke = Color.white.opacity(0.085)

    static let titleFont = Font.system(size: 15.5, weight: .bold, design: .rounded)
    static let sectionHeaderFont = Font.system(size: 11.5, weight: .semibold, design: .rounded)
    static let bodyStrongFont = Font.system(size: 11.0, weight: .semibold)
    static let bodyFont = Font.system(size: 10.5, weight: .medium)
    static let captionFont = Font.system(size: 9.8, weight: .medium)
    static let monoValueFont = Font.system(size: 10.5, weight: .semibold, design: .rounded)
}

struct IslandRootView: View {
    @ObservedObject var model: AppState
    @State private var isDropTargeted = false

    var body: some View {
        GeometryReader { proxy in
            let expansion = shellExpansion(for: proxy.size)
            let ornamentReveal = compactOrnamentReveal(for: proxy.size)
            let compactOpacity = 1 - smootherStep(unitClamp(expansion / 0.22))
            let contentProgress = smootherStep(unitClamp((expansion - 0.06) / 0.78))
            let compactShadowOpacity = 0.05 + 0.11 * ornamentReveal
            let shadowOpacity = compactShadowOpacity + (0.24 - compactShadowOpacity) * expansion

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
        }
        .contentShape(Rectangle())
        .onHover(perform: model.hoverChanged)
        .onDrop(of: [.fileURL], delegate: IslandDropDelegate(model: model, isTargeted: $isDropTargeted))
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
        @Binding var isTargeted: Bool

        func dropEntered(info: DropInfo) {
            isTargeted = true
            model.expandForDrop()
        }

        func dropUpdated(info: DropInfo) -> DropProposal? {
            DropProposal(operation: .copy)
        }

        func dropExited(info: DropInfo) {
            isTargeted = false
        }

        func performDrop(info: DropInfo) -> Bool {
            isTargeted = false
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

private struct IslandMediaShaderLayer: View {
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

private struct IslandShape: InsettableShape {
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
        let expandedShoulderInset: CGFloat = 16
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

private struct CollapsedView: View {
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    let geometry: NotchGeometry
    @ObservedObject var media: NowPlayingService
    @ObservedObject var timer: TimerService
    let activity: CollapsedNotchActivity
    let mediaRevealProgress: CGFloat
    let shellExpansion: CGFloat
    @ObservedObject var settings: AppSettings
    @StateObject private var trackTransition = TrackVisualTransitionState()
    @StateObject private var artworkTransition = TrackVisualTransitionState(mode: .artwork)

    private var showsMusicOrnaments: Bool {
        activity.wingMode == .music || activity.wingMode == .musicAndTimer
    }

    private var showsTimerOrnaments: Bool {
        switch activity.wingMode {
        case .timerNormal, .musicAndTimer, .timerUrgent:
            return timer.isVisibleInCollapsedNotch
        case .none, .music:
            return false
        }
    }

    var body: some View {
        if geometry.hasPhysicalNotch {
            GeometryReader { proxy in
                let progress = min(max(mediaRevealProgress, 0), 1)
                let transitionAllowed = !settings.reduceMotion
                    && !systemReduceMotion
                    && shellExpansion < 0.015
                    && progress > 0.985
                let transitionProgress = trackTransition.progress
                let artworkProgress = artworkTransition.progress
                let currentSourceTrack = trackTransition.displayedTrack ?? media.compactTrack
                let waveformTint = compactArtworkAccent(
                    fallback: currentSourceTrack
                ).color

                ZStack {
                    if showsMusicOrnaments {
                        if let outgoingArtwork = artworkTransition.outgoingTrack {
                            compactAlbumLayer(
                                track: outgoingArtwork,
                                sourceTrack: outgoingArtwork,
                                proxySize: proxy.size,
                                revealProgress: progress,
                                appearance: compactOutgoingAppearance(artworkProgress)
                            )
                        }

                        if let displayedArtwork = artworkTransition.displayedTrack
                            ?? trackTransition.displayedTrack
                            ?? media.compactTrack {
                            compactAlbumLayer(
                                track: displayedArtwork,
                                sourceTrack: currentSourceTrack ?? displayedArtwork,
                                proxySize: proxy.size,
                                revealProgress: progress,
                                appearance: compactIncomingAppearance(artworkProgress)
                            )
                        }
                    }

                    if activity == .music {
                        if let outgoingTrack = trackTransition.outgoingTrack {
                            compactWaveformLayer(
                                track: outgoingTrack,
                                tint: waveformTint,
                                proxySize: proxy.size,
                                revealProgress: progress,
                                appearance: compactOutgoingAppearance(transitionProgress)
                            )
                        }

                        if let displayedTrack = trackTransition.displayedTrack ?? media.compactTrack {
                            compactWaveformLayer(
                                track: displayedTrack,
                                tint: waveformTint,
                                proxySize: proxy.size,
                                revealProgress: progress,
                                appearance: compactIncomingAppearance(transitionProgress)
                            )
                        }
                    }

                    if showsTimerOrnaments {
                        if activity != .musicAndTimer {
                            compactTimerIconLayer(
                                proxySize: proxy.size,
                                revealProgress: progress
                            )
                        }
                        compactTimerCountdownLayer(
                            proxySize: proxy.size,
                            revealProgress: progress
                        )
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .onReceive(media.$compactTrack) { track in
                    trackTransition.receive(
                        track,
                        animated: transitionAllowed,
                        duration: 0.18
                    )
                    artworkTransition.receive(
                        track,
                        animated: transitionAllowed,
                        duration: 0.21
                    )
                }
                .onChange(of: transitionAllowed) { _, isAllowed in
                    guard !isAllowed else { return }
                    trackTransition.receive(
                        media.compactTrack,
                        animated: false,
                        duration: 0.18
                    )
                    artworkTransition.receive(
                        media.compactTrack,
                        animated: false,
                        duration: 0.21
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(collapsedAccessibilityLabel)
        } else {
            nonNotchCollapsedContent
        }
    }

    @ViewBuilder
    private var nonNotchCollapsedContent: some View {
        if showsTimerOrnaments {
            let isUrgent = timer.isInFinalTenSeconds || timer.phase == .completed
            HStack(spacing: 8) {
                if let track = media.compactTrack, showsMusicOrnaments {
                    AlbumArtworkView(track: track, size: 22, cornerRadius: 5)
                } else {
                    Image(systemName: timer.phase == .completed ? "bell.badge.fill" : "timer")
                        .font(.system(size: isUrgent ? 13 : 11.5, weight: .semibold))
                        .foregroundStyle(timerTint(isUrgent: isUrgent))
                }
                Text(timer.phase == .completed ? "타이머 완료" : timer.title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text(timer.formattedRemaining)
                    .font(.system(size: isUrgent ? 12 : 11, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(timerTint(isUrgent: isUrgent))
            }
            .padding(.horizontal, 10)
        } else if let track = media.compactTrack, track.isPlaying {
            HStack(spacing: 8) {
                AlbumArtworkView(track: track, size: 28, cornerRadius: 7)
                VStack(alignment: .leading, spacing: 1) {
                    Text(track.title)
                        .font(.system(size: 10.5, weight: .semibold))
                    Text(track.artist)
                        .font(.system(size: 8.5))
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 2)
                AudioWaveformView(
                    isPlaying: true,
                    isVisible: shellExpansion < 0.20,
                    barCount: 6,
                    tint: track.accent.color,
                    glowRadius: 2.6
                )
                    .frame(width: 30, height: 17)
            }
            .padding(.horizontal, 7)
        } else {
            HStack(spacing: 8) {
                Image(systemName: "capsule.fill")
                Text("Notchda")
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                Spacer(minLength: 2)
                Image(systemName: "cursorarrow.rays")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 13)
        }
    }

    private var collapsedAccessibilityLabel: String {
        if showsTimerOrnaments {
            return "타이머 남은 시간 \(timer.formattedRemaining)"
        }
        if let track = media.compactTrack {
            return "\(track.title), \(track.artist), 재생 중"
        }
        return "Notchda 노치"
    }

    private func wingCenterOffset(for wingWidth: CGFloat) -> CGFloat {
        let clampedWing = max(wingWidth, 35)
        return geometry.physicalNotchWidth / 2 + (clampedWing - 8) / 2
    }

    private func timerTint(isUrgent: Bool) -> Color {
        if timer.phase == .completed {
            return Color(red: 1.0, green: 0.45, blue: 0.28)
        }
        if isUrgent {
            return Color(red: 1.0, green: 0.62, blue: 0.22)
        }
        if timer.phase == .paused {
            return Color.white.opacity(0.62)
        }
        return Color(red: 0.45, green: 0.84, blue: 1.0)
    }

    private func compactTimerIconLayer(
        proxySize: CGSize,
        revealProgress: CGFloat
    ) -> some View {
        let centerX = proxySize.width / 2
        let offset = wingCenterOffset(for: activity.wingWidthPerSide)
        let inwardOffset = 10 * (1 - revealProgress)
        let isUrgent = activity == .timerUrgent
        let pulseAllowed = isUrgent
            && timer.phase == .running
            && !settings.reduceMotion
            && !systemReduceMotion
            && shellExpansion < 0.05

        return TimelineView(.animation(minimumInterval: 1.0 / 16.0, paused: !pulseAllowed)) { timeline in
            let phase = timeline.date.timeIntervalSinceReferenceDate
            let pulse = pulseAllowed ? CGFloat(0.5 + 0.5 * sin(phase * 6.2)) : 1.0
            let scale = (0.90 + 0.10 * revealProgress) * (isUrgent ? (1.02 + 0.07 * pulse) : 1.0)
            let tint = timerTint(isUrgent: isUrgent)

            Image(systemName: timer.phase == .completed ? "bell.badge.fill" : "timer")
                .font(.system(size: isUrgent ? 13.5 : 11.5, weight: .bold))
                .foregroundStyle(tint.opacity(isUrgent ? (0.86 + 0.14 * Double(pulse)) : 0.92))
                .shadow(
                    color: tint.opacity(isUrgent ? 0.42 * Double(pulse) : 0.18),
                    radius: isUrgent ? 4 : 2
                )
                .scaleEffect(scale)
                .position(
                    x: centerX - offset + inwardOffset,
                    y: geometry.physicalNotchHeight / 2
                )
                .frame(width: proxySize.width, height: proxySize.height)
                .blur(radius: 1.6 * (1 - revealProgress))
                .opacity(revealProgress)
        }
    }

    private func compactTimerCountdownLayer(
        proxySize: CGSize,
        revealProgress: CGFloat
    ) -> some View {
        let centerX = proxySize.width / 2
        let offset = wingCenterOffset(for: activity.wingWidthPerSide)
        let inwardOffset = 10 * (1 - revealProgress)
        let isUrgent = activity == .timerUrgent
        let pulseAllowed = isUrgent
            && timer.phase == .running
            && !settings.reduceMotion
            && !systemReduceMotion
            && shellExpansion < 0.05

        return TimelineView(.animation(minimumInterval: 1.0 / 16.0, paused: !pulseAllowed)) { timeline in
            let phase = timeline.date.timeIntervalSinceReferenceDate
            let pulse = pulseAllowed ? CGFloat(0.5 + 0.5 * sin(phase * 6.2)) : 1.0
            let scale = (0.90 + 0.10 * revealProgress) * (isUrgent ? (1.02 + 0.05 * pulse) : 1.0)
            let tint = timerTint(isUrgent: isUrgent)
            let wholeSeconds = timer.displayCeilingSeconds
            let displayString = isUrgent && wholeSeconds > 0 && wholeSeconds <= 10
                ? String(format: ":%02d", wholeSeconds)
                : timer.formattedRemaining

            Text(displayString)
                .font(.system(size: isUrgent ? 11.5 : 9.2, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint.opacity(isUrgent ? (0.88 + 0.12 * Double(pulse)) : 0.95))
                .shadow(
                    color: tint.opacity(isUrgent ? 0.38 * Double(pulse) : 0.14),
                    radius: isUrgent ? 3.5 : 1.5
                )
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(width: max(24, activity.wingWidthPerSide - 10))
                .scaleEffect(scale)
                .position(
                    x: centerX + offset - inwardOffset,
                    y: geometry.physicalNotchHeight / 2
                )
                .frame(width: proxySize.width, height: proxySize.height)
                .blur(radius: 1.6 * (1 - revealProgress))
                .opacity(revealProgress)
        }
    }

    private func compactAlbumLayer(
        track: NowPlayingTrack,
        sourceTrack: NowPlayingTrack,
        proxySize: CGSize,
        revealProgress: CGFloat,
        appearance: TrackTransitionAppearance
    ) -> some View {
        let centerX = proxySize.width / 2
        // The concave shoulder consumes 8 pt of each wing. Both layers
        // use the exact same positions so a track change cannot read as a
        // left-to-right slide.
        let wingCenterOffset = wingCenterOffset(for: activity.wingWidthPerSide)
        let inwardOffset = 10 * (1 - revealProgress)
        let revealScale = 0.90 + 0.10 * revealProgress

        return AlbumArtworkView(
            track: track,
            sourceTrack: sourceTrack,
            size: 20,
            cornerRadius: 4.5
        )
            .shadow(
                color: track.accent.color.opacity(0.24 * revealProgress),
                radius: 4,
                y: 1
            )
            .shadow(
                color: .black.opacity(0.42 * revealProgress),
                radius: 3,
                y: 2
            )
            .scaleEffect(revealScale * appearance.scale)
            .position(
                x: centerX - wingCenterOffset + inwardOffset,
                y: geometry.physicalNotchHeight / 2
            )
            .frame(width: proxySize.width, height: proxySize.height)
            .blur(radius: 1.6 * (1 - revealProgress) + appearance.blurRadius)
            .opacity(revealProgress * appearance.opacity)
    }

    private func compactWaveformLayer(
        track: NowPlayingTrack,
        tint: Color,
        proxySize: CGSize,
        revealProgress: CGFloat,
        appearance: TrackTransitionAppearance
    ) -> some View {
        let centerX = proxySize.width / 2
        let wingCenterOffset = wingCenterOffset(for: activity.wingWidthPerSide)
        let inwardOffset = 10 * (1 - revealProgress)
        let revealScale = 0.90 + 0.10 * revealProgress
        let isVisible = revealProgress > 0.05 && shellExpansion < 0.20 && appearance.opacity > 0.05

        return AudioWaveformView(
            isPlaying: track.isPlaying,
            isVisible: isVisible,
            barCount: 5,
            tint: tint,
            glowRadius: 2.4
        )
        .frame(width: 19, height: 14)
        .scaleEffect(revealScale * appearance.scale)
        .position(
            x: centerX + wingCenterOffset - inwardOffset,
            y: geometry.physicalNotchHeight / 2
        )
        .frame(width: proxySize.width, height: proxySize.height)
        .blur(radius: 1.6 * (1 - revealProgress) + appearance.blurRadius)
        .opacity(revealProgress * appearance.opacity)
    }

    private func compactArtworkAccent(fallback: NowPlayingTrack?) -> MediaAccent {
        let incoming = artworkTransition.displayedTrack ?? fallback
        guard let incoming else { return .fallback(for: "") }
        guard let outgoing = artworkTransition.outgoingTrack else { return incoming.accent }
        let phase = trackTransitionSmoothStep(trackTransitionClamp(artworkTransition.progress))
        return outgoing.accent.mixed(with: incoming.accent, otherFraction: Double(phase))
    }

    private func compactOutgoingAppearance(_ progress: CGFloat) -> TrackTransitionAppearance {
        let opacityPhase = trackTransitionSmoothStep(trackTransitionClamp(progress))
        let detailPhase = trackTransitionSmoothStep(trackTransitionClamp(progress / 0.60))
        return TrackTransitionAppearance(
            opacity: 1 - opacityPhase,
            blurRadius: 2.5 * detailPhase,
            scale: 1 + 0.020 * detailPhase
        )
    }

    private func compactIncomingAppearance(_ progress: CGFloat) -> TrackTransitionAppearance {
        let opacityPhase = trackTransitionSmoothStep(trackTransitionClamp(progress))
        let detailPhase = trackTransitionSmoothStep(trackTransitionClamp((progress - 0.07) / 0.93))
        return TrackTransitionAppearance(
            opacity: opacityPhase,
            blurRadius: 3.8 * (1 - detailPhase),
            scale: 0.94 + 0.06 * detailPhase
        )
    }
}

private struct AlbumArtworkView: View {
    let track: NowPlayingTrack
    var sourceTrack: NowPlayingTrack? = nil
    var showsSourceIcon = false
    let size: CGFloat
    let cornerRadius: CGFloat

    private var placeholderSymbol: String {
        switch (sourceTrack ?? track).contentKind {
        case .music:
            return "music.note"
        case .video:
            return "play.rectangle.fill"
        case .spokenAudio:
            return "waveform"
        case .unknown:
            return "music.note"
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Group {
            if let artwork = track.artwork {
                Image(nsImage: artwork)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
            } else {
                let palette = NotchOklabPalette.from(accent: track.accent)
                let primaryRGB = palette.primary.toSRGB()
                let secondaryRGB = palette.secondary.toSRGB()
                shape
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: primaryRGB.red, green: primaryRGB.green, blue: primaryRGB.blue),
                                Color(red: secondaryRGB.red, green: secondaryRGB.green, blue: secondaryRGB.blue)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay {
                        Image(systemName: placeholderSymbol)
                            .font(.system(size: size * 0.34, weight: .semibold))
                            .foregroundStyle(track.accent.color.opacity(0.88))
                            .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
                    }
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay {
            // Dual-layer rim: inner dark hairline prevents bright white covers from bleeding,
            // while directional specular stroke defines dark covers against pure black.
            shape
                .strokeBorder(Color.black.opacity(0.28), lineWidth: 0.5)
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(size >= 80 ? 0.22 : 0.16),
                                Color.white.opacity(size >= 80 ? 0.08 : 0.10),
                                Color.white.opacity(size >= 80 ? 0.04 : 0.06)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: size >= 80 ? 0.75 : 0.55
                    )
                )
        }
        .overlay(alignment: .bottomTrailing) {
            if showsSourceIcon,
               let sourceIcon = MediaSourceIconResolver.icon(for: sourceTrack ?? track) {
                let badgeSize: CGFloat = size >= 80 ? 25 : 7.5
                let badgeRadius = badgeSize * 0.28
                let badgeShape = RoundedRectangle(cornerRadius: badgeRadius, style: .continuous)

                Image(nsImage: sourceIcon)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .padding(size >= 80 ? 1.7 : 0.7)
                    .frame(width: badgeSize, height: badgeSize)
                    .background(
                        badgeShape
                            .fill(Color.black.opacity(0.96))
                    )
                    .clipShape(badgeShape)
                    .overlay {
                        badgeShape
                            .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.65)
                    }
                    .shadow(color: .black.opacity(0.58), radius: size >= 80 ? 4 : 1.5, y: 1.5)
                    .offset(x: size >= 80 ? 5 : 1.5, y: size >= 80 ? 5 : 1.5)
                    .accessibilityHidden(true)
            }
        }
    }
}

private struct TrackTransitionAppearance {
    let opacity: CGFloat
    let blurRadius: CGFloat
    let scale: CGFloat
}

private enum TrackTransitionMode {
    case media
    case artwork
}

enum ArtworkPresentationPolicy {
    static func shouldReplace(
        current: NowPlayingTrack?,
        with incoming: NowPlayingTrack
    ) -> Bool {
        guard current?.artwork != nil else { return true }
        return incoming.artwork != nil && !incoming.artworkIsInherited
    }
}

/// Keeps track replacement animation local to the media pixels. It never
/// publishes a size or position, so it cannot interfere with the NSPanel's
/// centered notch/hover animation.
private final class TrackVisualTransitionState: ObservableObject {
    @Published private(set) var displayedTrack: NowPlayingTrack?
    @Published private(set) var outgoingTrack: NowPlayingTrack?
    @Published private(set) var progress: CGFloat = 1

    private var pendingTrack: NowPlayingTrack?
    private var isTransitioning = false
    private var completionGeneration = 0
    private let mode: TrackTransitionMode

    init(mode: TrackTransitionMode = .media) {
        self.mode = mode
    }

    func receive(
        _ incomingTrack: NowPlayingTrack?,
        animated: Bool,
        duration: TimeInterval
    ) {
        guard let incomingTrack else {
            snap(to: nil)
            return
        }

        // Artwork is delivered independently from title/playback by browser
        // media sessions. Once a real cover is visible, an inherited or empty
        // snapshot must never replace it with a placeholder. The next complete
        // cover will cross-fade from this stable image instead.
        if mode == .artwork,
           !ArtworkPresentationPolicy.shouldReplace(
               current: displayedTrack,
               with: incomingTrack
           ) {
            // A later incomplete song invalidates any complete intermediate
            // cover queued during rapid skipping. Otherwise that queued cover
            // could appear after the metadata has already advanced again.
            pendingTrack = nil
            return
        }

        guard let displayedTrack else {
            snap(to: incomingTrack)
            return
        }

        // A shell reveal/collapse or Reduce Motion change must cancel even an
        // in-flight transition whose incoming identity already matches.
        guard animated, duration > 0 else {
            snap(to: incomingTrack)
            return
        }

        if representsSamePixels(displayedTrack, incomingTrack) {
            setWithoutAnimation {
                self.displayedTrack = incomingTrack
                self.pendingTrack = nil
            }
            return
        }

        guard !isTransitioning else {
            // Retarget the active blend immediately. Waiting for the previous
            // animation to finish makes rapid next/previous input feel queued.
            retargetTransition(to: incomingTrack, duration: duration)
            return
        }

        beginTransition(to: incomingTrack, duration: duration)
    }

    private func beginTransition(to incomingTrack: NowPlayingTrack, duration: TimeInterval) {
        completionGeneration += 1
        let generation = completionGeneration
        isTransitioning = true
        setWithoutAnimation {
            outgoingTrack = displayedTrack
            displayedTrack = incomingTrack
            progress = 0
        }

        animateProgress(to: 1, duration: duration, generation: generation)
    }

    private func retargetTransition(
        to incomingTrack: NowPlayingTrack,
        duration: TimeInterval
    ) {
        completionGeneration += 1
        let generation = completionGeneration
        let existingProgress = trackTransitionClamp(progress)
        let restartFromCurrent = existingProgress > 0.72
        let startProgress = restartFromCurrent ? CGFloat.zero : existingProgress
        setWithoutAnimation {
            if restartFromCurrent {
                outgoingTrack = displayedTrack
            }
            displayedTrack = incomingTrack
            pendingTrack = nil
            progress = startProgress
        }
        let remainingDuration = max(
            0.09,
            duration * Double(1 - startProgress)
        )
        animateProgress(
            to: 1,
            duration: remainingDuration,
            generation: generation
        )
    }

    private func animateProgress(
        to target: CGFloat,
        duration: TimeInterval,
        generation: Int
    ) {
        // Start on the following run-loop pass so SwiftUI commits the current
        // blend before following the fast, soft focus-pull curve.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.completionGeneration == generation else { return }
            withAnimation(.timingCurve(0.20, 0.72, 0.20, 1, duration: duration)) {
                self.progress = target
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in
                guard let self, self.completionGeneration == generation else { return }
                self.finishTransition(duration: duration)
            }
        }
    }

    private func finishTransition(duration: TimeInterval) {
        let queuedTrack = pendingTrack
        setWithoutAnimation {
            outgoingTrack = nil
            pendingTrack = nil
            progress = 1
            isTransitioning = false
        }

        guard let queuedTrack else { return }
        guard !representsSamePixels(queuedTrack, displayedTrack) else {
            setWithoutAnimation { displayedTrack = queuedTrack }
            return
        }
        beginTransition(to: queuedTrack, duration: duration)
    }

    private func representsSamePixels(
        _ lhs: NowPlayingTrack?,
        _ rhs: NowPlayingTrack?
    ) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil):
            return true
        case let (lhs?, rhs?):
            switch mode {
            case .media:
                return lhs.logicalIdentifier == rhs.logicalIdentifier
                    && lhs.artworkIdentifier == rhs.artworkIdentifier
            case .artwork:
                return lhs.artworkIdentifier == rhs.artworkIdentifier
                    && (lhs.artwork != nil) == (rhs.artwork != nil)
            }
        default:
            return false
        }
    }

    private func snap(to track: NowPlayingTrack?) {
        completionGeneration += 1
        setWithoutAnimation {
            displayedTrack = track
            outgoingTrack = nil
            pendingTrack = nil
            progress = 1
            isTransitioning = false
        }
    }

    private func setWithoutAnimation(_ changes: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, changes)
    }
}

private func trackTransitionClamp(_ value: CGFloat) -> CGFloat {
    min(max(value, 0), 1)
}

private func trackTransitionSmoothStep(_ value: CGFloat) -> CGFloat {
    let x = trackTransitionClamp(value)
    return x * x * (3 - 2 * x)
}

private struct AudioWaveformView: View {
    let isPlaying: Bool
    var isVisible: Bool = true
    var barCount = 7
    var tint: Color = .white
    var glowRadius: CGFloat = 1.8

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !isPlaying || !isVisible)) { timeline in
            Canvas { context, size in
                let count = min(max(barCount, 1), 8)
                let insetX: CGFloat = 2
                let insetY: CGFloat = 1.5
                let spacing: CGFloat = size.width <= 20 ? 1.5 : 2
                let usableWidth = max(1, size.width - insetX * 2)
                let usableHeight = max(1, size.height - insetY * 2)
                let barWidth = max(
                    1.4,
                    (usableWidth - spacing * CGFloat(count - 1)) / CGFloat(count)
                )
                let phase = timeline.date.timeIntervalSinceReferenceDate
                let resting: [CGFloat] = [0.28, 0.43, 0.34, 0.48, 0.30]
                let middle = Double(max(count - 1, 1)) / 2
                var bars = Path()

                for index in 0..<count {
                    let offset = Double(index)
                    let raw = 0.68 * sin(phase * 5.2 + offset * 1.03)
                        + 0.32 * sin(phase * 2.9 - offset * 0.71 + 0.8)
                    let unit = min(max((raw + 1) * 0.5, 0), 1)
                    let smooth = unit * unit * (3 - 2 * unit)
                    let centerDistance = abs(offset - middle) / max(middle, 1)
                    let envelope = 1 - centerDistance * 0.10
                    let amplitude = isPlaying
                        ? CGFloat((0.26 + 0.70 * smooth) * envelope)
                        : resting[index % resting.count]
                    let height = max(2.5, usableHeight * amplitude)
                    let x = insetX + CGFloat(index) * (barWidth + spacing)
                    let rect = CGRect(x: x, y: (size.height - height) / 2, width: barWidth, height: height)
                    bars.addPath(Path(roundedRect: rect, cornerRadius: barWidth / 2))
                }

                context.addFilter(.shadow(
                    color: tint.opacity(isPlaying ? 0.34 : 0.12),
                    radius: glowRadius
                ))
                context.fill(bars, with: .color(tint.opacity(isPlaying ? 0.96 : 0.58)))
            }
        }
        .accessibilityHidden(true)
    }
}

private struct IslandTabSwitcher: View {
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
private struct IslandExpandedHeaderBar: View {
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
                WeatherHeaderPillView(
                    weather: weather,
                    onOpen: model.openWeatherApp
                )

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
                                glowRadius: 1.8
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
                } else {
                    HStack(spacing: 5) {
                        Image(systemName: "waveform")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.62))
                        Text("지금 재생 중")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.84))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .padding(.horizontal, 8.5)
                    .frame(height: 22)
                    .fixedSize(horizontal: true, vertical: false)
                    .background(
                        Capsule()
                            .fill(Color.white.opacity(0.07))
                            .overlay(
                                Capsule()
                                    .strokeBorder(Color.white.opacity(0.09), lineWidth: 0.5)
                            )
                    )
                }

                MediaHeaderVolumePillView(
                    hardware: hardware,
                    tint: nowPlaying.track?.accent.color ?? Color.white.opacity(0.90)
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
                        Button("전체 삭제") {
                            clipboard.clearAll(includePinned: true)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 9.8, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.52))
                    }
                }
            }
        }
    }
}

private struct WeatherHeaderPillView: View {
    @ObservedObject var weather: WeatherService
    let onOpen: () -> Void

    var body: some View {
        let snapshot = weather.snapshot
        Button(action: onOpen) {
            HStack(spacing: 5) {
                Image(systemName: snapshot.conditionSymbol)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(snapshot.conditionTint)

                Text(snapshot.isAvailable ? "\(snapshot.temperature)°" : "--°")
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.white)

                Text(snapshot.conditionText)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.86))
                    .lineLimit(1)

                Text("· \(snapshot.locationName)")
                    .font(.system(size: 9.8, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.58))
                    .lineLimit(1)

                if snapshot.isAvailable {
                    Text("↑\(snapshot.highTemperature)° ↓\(snapshot.lowTemperature)°")
                        .font(.system(size: 9.5, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color.white.opacity(0.48))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(
                Capsule()
                    .fill(Color.white.opacity(0.06))
                    .overlay(
                        Capsule().stroke(Color.white.opacity(0.09), lineWidth: 0.6)
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered in
            if isHovered {
                NSCursor.pointingHand.push()
            } else {
                NSCursor.pop()
            }
        }
        .help("날씨 앱 열기")
        .accessibilityLabel("\(snapshot.locationName) 날씨 \(snapshot.temperature)도 \(snapshot.conditionText)")
    }
}

private struct CalendarSpotlightView: View {
    @ObservedObject var calendar: CalendarService
    let onOpen: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // 1. Header with week range & prev / today / next navigation (full width inside card)
            HStack(spacing: 4) {
                Button(action: onOpen) {
                    HStack(spacing: 4) {
                        Image(systemName: "calendar")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color(red: 1.0, green: 0.36, blue: 0.36))
                        Text(calendar.weekHeaderTitle)
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.white.opacity(0.94))
                            .lineLimit(1)
                    }
                }
                .buttonStyle(.plain)
                .help("캘린더 앱 열기")

                Spacer(minLength: 4)

                HStack(spacing: 3) {
                    Button {
                        calendar.navigateWeek(by: -1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(Color.white.opacity(0.78))
                            .frame(width: 18, height: 17)
                            .background(Capsule().fill(Color.white.opacity(0.09)))
                    }
                    .buttonStyle(.plain)
                    .help("이전 주")

                    Button {
                        calendar.selectToday()
                    } label: {
                        Text("오늘")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(
                                calendar.isCurrentWeekDisplayed
                                    ? Color.white.opacity(0.75)
                                    : Color.black
                            )
                            .padding(.horizontal, 6)
                            .frame(height: 17)
                            .background(
                                Capsule().fill(
                                    calendar.isCurrentWeekDisplayed
                                        ? Color.white.opacity(0.09)
                                        : Color.white.opacity(0.92)
                                )
                            )
                    }
                    .buttonStyle(.plain)
                    .help("오늘로 이동")

                    Button {
                        calendar.navigateWeek(by: 1)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(Color.white.opacity(0.78))
                            .frame(width: 18, height: 17)
                            .background(Capsule().fill(Color.white.opacity(0.09)))
                    }
                    .buttonStyle(.plain)
                    .help("다음 주")
                }
            }
            .frame(height: 18)

            // 2. 7-day horizontal weekly strip (always visible even if Calendar permission is denied)
            HStack(spacing: 3) {
                ForEach(calendar.weekDays) { day in
                    Button {
                        withAnimation(.easeOut(duration: 0.14)) {
                            calendar.selectDate(day.date)
                        }
                    } label: {
                        VStack(spacing: 1.5) {
                            Text(day.weekdaySymbol)
                                .font(.system(size: 8.5, weight: day.isToday || day.isSelected ? .bold : .medium))
                                .foregroundStyle(weekdayColor(for: day))

                            Text("\(day.dayNumber)")
                                .font(.system(size: 10.5, weight: day.isSelected || day.isToday ? .bold : .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(dayNumberColor(for: day))

                            Circle()
                                .fill(eventDotColor(for: day))
                                .frame(width: 3.8, height: 3.8)
                                .opacity(day.hasEvents ? 1.0 : 0.0)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(dayBackgroundColor(for: day))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(dayBorderColor(for: day), lineWidth: 0.7)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(height: 38)

            // 3. Selected date events or permission prompt
            if calendar.authorizationDenied {
                Button(action: onOpen) {
                    HStack(spacing: 6) {
                        Image(systemName: "lock.circle")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.white.opacity(0.58))
                        Text("캘린더 권한 필요 · 설정 열기")
                            .font(.system(size: 9.8, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.80))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                            .fill(Color.white.opacity(0.05))
                    )
                }
                .buttonStyle(.plain)
            } else if calendar.selectedDayEvents.isEmpty {
                Button(action: onOpen) {
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark.circle")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.white.opacity(0.42))
                        Text("선택한 날짜에 예정된 일정 없음")
                            .font(.system(size: 9.8, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.65))
                            .lineLimit(1)
                        Spacer(minLength: 2)
                    }
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                            .fill(Color.white.opacity(0.04))
                    )
                }
                .buttonStyle(.plain)
            } else {
                let dayEvents = calendar.selectedDayEvents
                ScrollView(.vertical, showsIndicators: dayEvents.count >= 3) {
                    VStack(alignment: .leading, spacing: 2.5) {
                        ForEach(dayEvents) { event in
                            eventRowView(event: event, totalCount: dayEvents.count)
                        }
                    }
                    .padding(.trailing, dayEvents.count >= 3 ? 4 : 0)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .overlay(alignment: .trailing) {
                    if dayEvents.count >= 3 {
                        Capsule()
                            .fill(Color.white.opacity(0.24))
                            .frame(width: 2.2, height: 22)
                            .padding(.top, 2)
                            .frame(maxHeight: .infinity, alignment: .top)
                            .allowsHitTesting(false)
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6.5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: IslandDesignTokens.cardCornerRadius, style: .continuous)
                .fill(Color.white.opacity(IslandDesignTokens.cardFillOpacity))
                .overlay(
                    RoundedRectangle(cornerRadius: IslandDesignTokens.cardCornerRadius, style: .continuous)
                        .stroke(Color.white.opacity(IslandDesignTokens.cardStrokeOpacity), lineWidth: 0.6)
                )
        )
    }

    private func eventRowView(event: CalendarEventItem, totalCount: Int) -> some View {
        let rowHeight: CGFloat = {
            if totalCount == 1 { return 42 }
            if totalCount == 2 { return 23 }
            return 19.5
        }()
        return Button(action: onOpen) {
            HStack(spacing: 5) {
                Capsule()
                    .fill(Color(nsColor: event.calendarColor))
                    .frame(width: 2.8, height: 12)

                if event.isAllDay {
                    Text("종일")
                        .font(.system(size: 8.2, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.88))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 0.5)
                        .background(Capsule().fill(Color.white.opacity(0.14)))
                }

                Text(event.title)
                    .font(.system(size: 9.8, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.94))
                    .lineLimit(1)

                Spacer(minLength: 3)

                Text(calendar.formattedTimeRange(for: event, on: calendar.selectedDate))
                    .font(.system(size: 8.8, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.white.opacity(0.58))
                    .lineLimit(1)
            }
            .padding(.horizontal, 6.5)
            .frame(height: rowHeight)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                    .fill(Color.white.opacity(0.05))
            )
        }
        .buttonStyle(.plain)
    }

    private func weekdayColor(for day: CalendarWeekDay) -> Color {
        if day.isSelected && day.isToday {
            return Color.white.opacity(0.96)
        }
        if day.isSelected {
            return Color.white.opacity(0.94)
        }
        if day.isToday {
            return Color(red: 1.0, green: 0.44, blue: 0.44)
        }
        return Color.white.opacity(0.50)
    }

    private func dayNumberColor(for day: CalendarWeekDay) -> Color {
        if day.isSelected {
            return Color.white
        }
        if day.isToday {
            return Color(red: 1.0, green: 0.44, blue: 0.44)
        }
        return Color.white.opacity(0.86)
    }

    private func dayBackgroundColor(for day: CalendarWeekDay) -> Color {
        if day.isSelected && day.isToday {
            return Color(red: 0.92, green: 0.26, blue: 0.26).opacity(0.85)
        }
        if day.isSelected {
            return Color.white.opacity(0.20)
        }
        if day.isToday {
            return Color(red: 1.0, green: 0.32, blue: 0.32).opacity(0.12)
        }
        return Color.white.opacity(0.04)
    }

    private func dayBorderColor(for day: CalendarWeekDay) -> Color {
        if day.isSelected {
            return Color.white.opacity(0.35)
        }
        if day.isToday {
            return Color(red: 1.0, green: 0.38, blue: 0.38).opacity(0.52)
        }
        return Color.white.opacity(0.06)
    }

    private func eventDotColor(for day: CalendarWeekDay) -> Color {
        if day.isSelected && day.isToday {
            return Color.white
        }
        if let firstColor = day.eventColors.first {
            return Color(nsColor: firstColor)
        }
        return Color(red: 0.45, green: 0.84, blue: 1.0)
    }
}

private struct HomeTabCardView: View {
    @ObservedObject var model: AppState
    let contentRevealProgress: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: IslandDesignTokens.spacingSM) {
            HStack(spacing: IslandDesignTokens.spacingMD) {
                CalendarSpotlightView(
                    calendar: model.calendar,
                    onOpen: model.openCalendarApp
                )
                .frame(maxWidth: .infinity)

                HomeTimerBarView(timer: model.timer)
                    .frame(width: 184)
            }
            .frame(height: 124)

            HomeQuickSettingsView(hardware: model.hardware)
                .frame(height: 100)
        }
        .padding(.horizontal, IslandDesignTokens.horizontalInset)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct HomeTimerBarView: View {
    @ObservedObject var timer: TimerService
    @FocusState private var isTimeFieldFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            // 1. 88x88pt Interactive Circular Timer Dial with center mm:ss readout & inline TextField
            CircularTimerDialView(
                timer: timer,
                tint: statusColor,
                isTimeFieldFocused: $isTimeFieldFocused,
                onCenterTap: {
                    timer.beginTimeTextEditing()
                    isTimeFieldFocused = true
                }
            )
            .frame(
                width: IslandDesignTokens.circularDialSize,
                height: IslandDesignTokens.circularDialSize
            )

            // 2. Right-side compact controls (Presets / Step / Start / Inline Edit Commit)
            VStack(alignment: .leading, spacing: 5) {
                if timer.isEditingTimeText {
                    inlineTimeEditorControls
                } else {
                    standardTimerSideControls
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(timerBarBackground)
    }

    private var timerBarBackground: some View {
        let borderColor: Color = timer.isInFinalTenSeconds
            ? Color(red: 1.0, green: 0.62, blue: 0.22).opacity(0.48)
            : Color.white.opacity(IslandDesignTokens.cardStrokeOpacity)
        return RoundedRectangle(cornerRadius: IslandDesignTokens.cardCornerRadius, style: .continuous)
            .fill(Color.white.opacity(IslandDesignTokens.cardFillOpacity))
            .overlay(
                RoundedRectangle(cornerRadius: IslandDesignTokens.cardCornerRadius, style: .continuous)
                    .stroke(borderColor, lineWidth: 0.6)
            )
    }

    private var inlineTimeEditorControls: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("시간 직접 입력")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.75))

            Button {
                if timer.commitTimeTextEditing() {
                    isTimeFieldFocused = false
                }
            } label: {
                Text("적용")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: 24)
                    .background(Capsule().fill(Color.white.opacity(0.94)))
            }
            .buttonStyle(.plain)

            Button {
                timer.cancelTimeTextEditing()
                isTimeFieldFocused = false
            } label: {
                Text("취소")
                    .font(.system(size: 9.8, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.82))
                    .frame(maxWidth: .infinity)
                    .frame(height: 22)
                    .background(Capsule().fill(Color.white.opacity(0.11)))
            }
            .buttonStyle(.plain)

            if let error = timer.timeInputError {
                Text(error)
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundStyle(Color.orange)
                    .lineLimit(2)
            }
        }
        .onAppear {
            isTimeFieldFocused = true
        }
    }

    @ViewBuilder
    private var standardTimerSideControls: some View {
        switch timer.phase {
        case .idle:
            // Primary Start + +/- step row
            HStack(spacing: 4) {
                Button {
                    timer.start()
                } label: {
                    Text("시작")
                        .font(.system(size: 10.2, weight: .semibold))
                        .foregroundStyle(Color.black)
                        .frame(maxWidth: .infinity)
                        .frame(height: 24)
                        .background(Capsule().fill(Color.white.opacity(0.94)))
                }
                .buttonStyle(.plain)

                stepAdjustPair
            }

            // 2x2 Preset grid
            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    presetChipButton(for: .oneMin)
                    presetChipButton(for: .fiveMin)
                }
                HStack(spacing: 4) {
                    presetChipButton(for: .tenMin)
                    presetChipButton(for: .twentyFiveMin)
                }
            }

        case .running:
            timerActionButton("일시정지", prominent: true) {
                timer.pause()
            }
            HStack(spacing: 4) {
                timerActionButton("재시작", prominent: false) {
                    timer.restart()
                }
                timerActionButton("취소", prominent: false) {
                    timer.cancel()
                }
            }
            HStack(spacing: 4) {
                Text("1분 조절")
                    .font(.system(size: 8.8, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.52))
                Spacer(minLength: 0)
                stepAdjustPair
            }

        case .paused:
            timerActionButton("재개", prominent: true) {
                timer.resume()
            }
            HStack(spacing: 4) {
                timerActionButton("재시작", prominent: false) {
                    timer.restart()
                }
                timerActionButton("취소", prominent: false) {
                    timer.cancel()
                }
            }
            HStack(spacing: 4) {
                Text("일시정지됨")
                    .font(.system(size: 8.8, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.52))
                Spacer(minLength: 0)
                stepAdjustPair
            }

        case .completed:
            timerActionButton("확인", prominent: true) {
                timer.dismissCompleted()
            }
            timerActionButton("다시 시작", prominent: false) {
                timer.restart()
            }
        }
    }

    private var stepAdjustPair: some View {
        HStack(spacing: 2) {
            Button {
                timer.stepDuration(by: -1)
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.82))
                    .frame(width: 18, height: 22)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.white.opacity(0.10))
                    )
            }
            .buttonStyle(.plain)
            .help("시간 감소")

            Button {
                timer.stepDuration(by: 1)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.82))
                    .frame(width: 18, height: 22)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.white.opacity(0.10))
                    )
            }
            .buttonStyle(.plain)
            .help("시간 증가")
        }
    }

    private func presetChipButton(for preset: TimerService.Preset) -> some View {
        let isCurrentPreset = abs(timer.configuredDuration - preset.seconds) < 0.5
        let weight: Font.Weight = isCurrentPreset ? .semibold : .medium
        let textColor: Color = isCurrentPreset ? Color.white : Color.white.opacity(0.78)
        let fillOpacity: Double = isCurrentPreset ? 0.18 : 0.08
        return Button {
            timer.applyConfiguredDuration(preset.seconds, startIfIdle: true)
        } label: {
            Text(preset.title)
                .font(.system(size: 9.5, weight: weight, design: .rounded))
                .foregroundStyle(textColor)
                .frame(maxWidth: .infinity)
                .frame(height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        .fill(Color.white.opacity(fillOpacity))
                )
        }
        .buttonStyle(.plain)
    }

    private var statusColor: Color {
        if timer.phase == .completed {
            return Color(red: 1.0, green: 0.45, blue: 0.28)
        }
        if timer.isInFinalTenSeconds {
            return Color(red: 1.0, green: 0.62, blue: 0.22)
        }
        if timer.phase == .paused {
            return Color.white.opacity(0.65)
        }
        return Color(red: 0.45, green: 0.84, blue: 1.0)
    }

    private func timerActionButton(
        _ title: String,
        prominent: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 9.8, weight: .semibold))
                .foregroundStyle(prominent ? Color.black : Color.white.opacity(0.88))
                .frame(maxWidth: .infinity)
                .frame(height: prominent ? 24 : 22)
                .background(
                    Capsule().fill(prominent ? Color.white.opacity(0.94) : Color.white.opacity(0.11))
                )
        }
        .buttonStyle(.plain)
    }
}

/// Interactive 88x88pt 60-minute circular timer dial with continuous signed-angle delta tracking
/// (no 0°/360° wrap-around jump) and center `mm:ss` countdown / inline `TextField` editing.
private struct CircularTimerDialView: View {
    @ObservedObject var timer: TimerService
    let tint: Color
    var isTimeFieldFocused: FocusState<Bool>.Binding
    let onCenterTap: () -> Void

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let center = CGPoint(x: size / 2, y: size / 2)
            let radius = (size - 10) / 2
            let fraction = timer.dialNormalizedFraction
            let angleRadians = (-Double.pi / 2.0) + (2.0 * Double.pi * fraction)
            let thumbX = center.x + radius * CGFloat(cos(angleRadians))
            let thumbY = center.y + radius * CGFloat(sin(angleRadians))

            ZStack {
                // 12 5-minute tick marks around the inner bezel
                ForEach(0..<12, id: \.self) { index in
                    let tickAngle = Double(index) * (Double.pi / 6.0)
                    let isMajor = index % 3 == 0
                    let innerR = radius - (isMajor ? 6.5 : 5.0)
                    let outerR = radius - 2.5
                    Path { path in
                        path.move(
                            to: CGPoint(
                                x: center.x + innerR * CGFloat(cos(tickAngle)),
                                y: center.y + innerR * CGFloat(sin(tickAngle))
                            )
                        )
                        path.addLine(
                            to: CGPoint(
                                x: center.x + outerR * CGFloat(cos(tickAngle)),
                                y: center.y + outerR * CGFloat(sin(tickAngle))
                            )
                        )
                    }
                    .stroke(Color.white.opacity(isMajor ? 0.34 : 0.16), lineWidth: isMajor ? 1.1 : 0.8)
                }

                // Track ring
                Circle()
                    .stroke(Color.white.opacity(0.13), lineWidth: 4.5)
                    .frame(width: radius * 2, height: radius * 2)

                // Active clockwise arc (0...60 min = 0...1 turn)
                Circle()
                    .trim(from: 0, to: max(0.015, CGFloat(fraction)))
                    .stroke(
                        tint,
                        style: StrokeStyle(lineWidth: 4.5, lineCap: .round)
                    )
                    .frame(width: radius * 2, height: radius * 2)
                    .rotationEffect(.degrees(-90))

                // Draggable thumb on circumference
                Circle()
                    .fill(Color.white)
                    .frame(width: timer.isDraggingDial ? 10 : 8.5, height: timer.isDraggingDial ? 10 : 8.5)
                    .shadow(color: tint.opacity(0.75), radius: 3.5)
                    .position(x: thumbX, y: thumbY)

                // Center mm:ss readout or inline TextField inside the ring
                if timer.isEditingTimeText {
                    VStack(spacing: 1) {
                        TextField("05:00", text: $timer.timeInputText)
                            .textFieldStyle(.plain)
                            .multilineTextAlignment(.center)
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Color.white)
                            .frame(width: 54)
                            .padding(.vertical, 2)
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(Color.white.opacity(0.14))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                                            .strokeBorder(tint.opacity(0.85), lineWidth: 1.0)
                                    )
                            )
                            .focused(isTimeFieldFocused)
                            .onSubmit {
                                if timer.commitTimeTextEditing() {
                                    isTimeFieldFocused.wrappedValue = false
                                }
                            }
                            .onExitCommand {
                                timer.cancelTimeTextEditing()
                                isTimeFieldFocused.wrappedValue = false
                            }

                        Text("mm:ss")
                            .font(.system(size: 7.8, weight: .medium, design: .rounded))
                            .foregroundStyle(tint.opacity(0.90))
                    }
                } else {
                    Button(action: onCenterTap) {
                        VStack(spacing: 1) {
                            Text(timer.phase == .completed ? "완료" : timer.formattedDialReadout)
                                .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(timer.isDraggingDial ? tint : Color.white.opacity(0.96))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)

                            Text(centerSubtitle)
                                .font(.system(size: 8.2, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.48))
                                .lineLimit(1)
                        }
                        .frame(width: radius * 1.45, height: radius * 1.45)
                        .background(
                            Circle()
                                .fill(Color.white.opacity(timer.isDraggingDial ? 0.08 : 0.035))
                        )
                    }
                    .buttonStyle(.plain)
                    .help("클릭하여 시간(mm:ss) 직접 입력 · 원형 테두리를 드래그해 시간 조절")
                }
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { gesture in
                        guard !timer.isEditingTimeText else { return }
                        let dx = Double(gesture.location.x - center.x)
                        let dy = Double(gesture.location.y - center.y)
                        // Ignore clicks near the center button so center tap opens inline mm:ss editing cleanly
                        guard hypot(dx, dy) >= Double(radius * 0.55) else { return }
                        let angle = atan2(dy, dx)
                        if !timer.isDraggingDial {
                            timer.beginDialInteraction(atAngleRadians: angle)
                        } else {
                            timer.updateDialInteraction(toAngleRadians: angle)
                        }
                    }
                    .onEnded { _ in
                        if timer.isDraggingDial {
                            timer.endDialInteraction(commit: true)
                        }
                    }
            )
            .background(
                ScrollWheelStepView { deltaSteps in
                    timer.stepDuration(by: deltaSteps)
                }
            )
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("원형 타이머 다이얼 \(timer.formattedDialReadout)")
    }

    private var centerSubtitle: String {
        if timer.isDraggingDial {
            return "다이얼 조절"
        }
        switch timer.phase {
        case .idle:
            return "탭해 입력"
        case .running:
            return "진행 중"
        case .paused:
            return "일시정지"
        case .completed:
            return "종료됨"
        }
    }
}

private struct HomeQuickSettingsView: View {
    @ObservedObject var hardware: HardwareControlService

    private let iconColumnWidth: CGFloat = 16
    private let labelColumnWidth: CGFloat = 58
    private let valueColumnWidth: CGFloat = 44

    var body: some View {
        VStack(spacing: 5) {
            audioControlRow
                .frame(height: 30)

            sliderControlRow(
                symbol: "sun.max.fill",
                title: "화면 밝기",
                state: hardware.displayBrightness,
                onChange: hardware.setDisplayBrightness,
                onStep: hardware.stepDisplayBrightness,
                onOpenSettings: hardware.openDisplaySettings
            )
            .frame(height: 30)

            sliderControlRow(
                symbol: "light.max",
                title: "키보드 밝기",
                state: hardware.keyboardBacklight,
                onChange: hardware.setKeyboardBacklight,
                onStep: hardware.stepKeyboardBrightness,
                onOpenSettings: hardware.openKeyboardSettings
            )
            .frame(height: 30)
        }
    }

    private var audioControlRow: some View {
        let state = hardware.audioOutput
        return HStack(spacing: 8) {
            Button {
                hardware.toggleAudioMute()
            } label: {
                Image(systemName: audioSymbol(for: state))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(state.isSupported ? 0.90 : 0.42))
                    .frame(width: iconColumnWidth, alignment: .center)
            }
            .buttonStyle(.plain)
            .disabled(!state.isSupported)
            .help("음소거 전환 (\(state.statusText))")

            Text("음량")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.white.opacity(state.isSupported ? 0.88 : 0.52))
                .lineLimit(1)
                .frame(width: labelColumnWidth, alignment: .leading)
                .help("출력 장치: \(state.statusText)")

            if state.isSupported {
                CompactBarSlider(
                    value: state.isMuted ? 0 : state.level,
                    onChange: hardware.setAudioVolume,
                    onStep: hardware.stepAudioVolume
                )

                Button {
                    hardware.stepAudioVolume(by: 1)
                } label: {
                    Text(state.isMuted ? "음소거" : state.formattedPercent)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(
                            state.lastWriteFailed
                                ? Color.orange
                                : (state.isMuted ? Color.white.opacity(0.56) : Color.white.opacity(0.88))
                        )
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                        .frame(width: valueColumnWidth, alignment: .trailing)
                }
                .buttonStyle(.plain)
                .help("\(state.statusText) · 클릭 시 5%p 증가, 스크롤/드래그 지원")
            } else {
                Text(state.statusText)
                    .font(.system(size: 9.2, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.50))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Button("설정", action: hardware.openSoundSettings)
                    .buttonStyle(.plain)
                    .font(.system(size: 9.2, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.82))
                    .frame(width: valueColumnWidth, alignment: .trailing)
            }
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(tileBackground)
    }

    private func sliderControlRow(
        symbol: String,
        title: String,
        state: HardwareSliderState,
        onChange: @escaping (Double) -> Void,
        onStep: @escaping (Int) -> Void,
        onOpenSettings: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 8) {
            Button {
                onStep(-1)
            } label: {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(state.isSupported ? 0.90 : 0.42))
                    .frame(width: iconColumnWidth, alignment: .center)
            }
            .buttonStyle(.plain)
            .disabled(!state.isSupported)
            .help("\(title) 5%p 감소 (클릭) / 스크롤 또는 드래그로 5%p 단위 조절")

            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.white.opacity(state.isSupported ? 0.88 : 0.52))
                .lineLimit(1)
                .frame(width: labelColumnWidth, alignment: .leading)
                .help(state.statusText)

            if state.isSupported {
                CompactBarSlider(
                    value: state.level,
                    onChange: onChange,
                    onStep: onStep
                )

                Button {
                    onStep(1)
                } label: {
                    Text(state.formattedPercent)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(
                            state.lastWriteFailed
                                ? Color.orange
                                : Color.white.opacity(0.88)
                        )
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                        .frame(width: valueColumnWidth, alignment: .trailing)
                }
                .buttonStyle(.plain)
                .help("\(state.statusText) · 클릭 시 5%p 증가")
            } else {
                Text(state.statusText)
                    .font(.system(size: 9.2, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.48))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Button("설정", action: onOpenSettings)
                    .buttonStyle(.plain)
                    .font(.system(size: 9.2, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.82))
                    .frame(width: valueColumnWidth, alignment: .trailing)
            }
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(tileBackground)
    }

    private var tileBackground: some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(Color.white.opacity(0.05))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(Color.white.opacity(0.08), lineWidth: 0.6)
            )
    }

    private func audioSymbol(for state: HardwareSliderState) -> String {
        if state.isMuted || state.level <= 0.001 {
            return "speaker.slash.fill"
        }
        if state.level < 0.35 {
            return "speaker.wave.1.fill"
        }
        if state.level < 0.70 {
            return "speaker.wave.2.fill"
        }
        return "speaker.wave.3.fill"
    }
}

/// 5%p step-unified bar slider supporting drag and scroll wheel with duplicate-step suppression.
private struct CompactBarSlider: View {
    let value: Double
    let onChange: (Double) -> Void
    var onStep: ((Int) -> Void)? = nil
    @State private var lastSentQuantized: Double?

    var body: some View {
        GeometryReader { proxy in
            let clamped = min(max(value, 0), 1)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.12))
                    .frame(height: 5)

                Capsule()
                    .fill(Color.white.opacity(0.88))
                    .frame(width: max(4, proxy.size.width * clamped), height: 5)
            }
            .frame(maxHeight: .infinity, alignment: .center)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        guard proxy.size.width > 0 else { return }
                        let rawFraction = Double(min(max(gesture.location.x / proxy.size.width, 0), 1))
                        let quantized = HardwareControlService.quantizeToFivePercentStep(rawFraction)
                        if let last = lastSentQuantized, abs(last - quantized) < 0.0005 {
                            return
                        }
                        lastSentQuantized = quantized
                        onChange(quantized)
                    }
                    .onEnded { _ in
                        lastSentQuantized = nil
                    }
            )
            .background(
                ScrollWheelStepView { deltaSteps in
                    if let onStep {
                        onStep(deltaSteps)
                    } else {
                        let next = HardwareControlService.nextFivePercentStep(from: value, direction: deltaSteps)
                        onChange(next)
                    }
                }
            )
        }
        .frame(height: 16)
    }
}

/// Lightweight AppKit scroll-wheel bridge that converts vertical/horizontal scroll deltas into discrete steps.
private struct ScrollWheelStepView: NSViewRepresentable {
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
        private var accumulatedDelta: CGFloat = 0

        override func scrollWheel(with event: NSEvent) {
            let primaryDelta = abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX)
                ? -event.scrollingDeltaY
                : event.scrollingDeltaX
            let threshold: CGFloat = event.hasPreciseScrollingDeltas ? 8.0 : 0.8
            accumulatedDelta += primaryDelta
            if abs(accumulatedDelta) >= threshold {
                let direction = accumulatedDelta > 0 ? 1 : -1
                accumulatedDelta = 0
                onStep?(direction)
            }
        }
    }
}

private struct ShelfTabView: View {
    @ObservedObject var model: AppState
    @ObservedObject var shelf: ShelfService
    @ObservedObject var clipboard: ClipboardService
    @ObservedObject var settings: AppSettings
    let contentRevealProgress: CGFloat
    let onDropURLs: ([URL]) -> Void
    @State private var isDropTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if model.shelfSubMode == .files {
                if shelf.items.isEmpty {
                    emptyDropZone
                } else {
                    shelfItemsList
                }
            } else {
                ClipboardShelfView(
                    model: model,
                    clipboard: clipboard,
                    settings: settings
                )
            }
        }
        .padding(.horizontal, IslandDesignTokens.horizontalInset)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            if model.shelfSubMode != .files {
                model.shelfSubMode = .files
            }
            extractURLs(from: providers)
            return true
        }
    }

    private var emptyDropZone: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(
                    style: StrokeStyle(lineWidth: 1, dash: [4, 4])
                )
                .foregroundStyle(isDropTargeted ? Color.white.opacity(0.45) : Color.white.opacity(0.12))
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(isDropTargeted ? Color.white.opacity(0.08) : Color.white.opacity(0.025))
                )

            HStack(spacing: 8) {
                Image(systemName: isDropTargeted ? "arrow.down.doc.fill" : "arrow.down.doc")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Color.white.opacity(isDropTargeted ? 0.85 : 0.40))

                Text(isDropTargeted ? "여기에 드롭" : "파일을 드롭해 임시 보관하거나 다른 앱으로 드래그하세요")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(isDropTargeted ? 0.90 : 0.50))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var shelfItemsList: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 8) {
                ForEach(shelf.items) { item in
                    ShelfItemCardView(
                        item: item,
                        onRemove: {
                            withAnimation(.easeOut(duration: 0.16)) {
                                shelf.removeItem(id: item.id)
                            }
                        },
                        onOpen: { shelf.openFile(url: item.url) },
                        onReveal: { shelf.revealInFinder(url: item.url) }
                    )
                }

                addMoreDropCard
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var addMoreDropCard: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(style: StrokeStyle(lineWidth: 0.8, dash: [3, 3]))
                .foregroundStyle(Color.white.opacity(0.15))
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.02)))

            Image(systemName: "plus")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.35))
        }
        .frame(width: 56, height: 96)
    }

    private func extractURLs(from providers: [NSItemProvider]) {
        var urls: [URL] = []
        let group = DispatchGroup()
        for provider in providers {
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url {
                    DispatchQueue.main.async {
                        urls.append(url)
                    }
                }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            if !urls.isEmpty {
                onDropURLs(urls)
            }
        }
    }
}

private struct ClipboardShelfView: View {
    @ObservedObject var model: AppState
    @ObservedObject var clipboard: ClipboardService
    @ObservedObject var settings: AppSettings

    var body: some View {
        if !settings.clipboardHistoryEnabled {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 7) {
                    Image(systemName: "lock.shield")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color(red: 0.42, green: 0.76, blue: 1.0))
                    Text("클립보드 기록 시작하기")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.92))
                }

                Text("활성화 이후 복사한 텍스트·링크를 AES-GCM으로 암호화해 로컬에 보관합니다. 비밀번호 관리자의 concealed/transient 항목과 제외 앱은 건너뜁니다.")
                    .font(.system(size: 9.2))
                    .foregroundStyle(Color.white.opacity(0.58))
                    .lineLimit(3)

                HStack {
                    Button {
                        clipboard.enableHistory()
                    } label: {
                        Text("클립보드 기록 켜기")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(Color.black)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.white.opacity(0.92)))
                    }
                    .buttonStyle(.plain)

                    Spacer()
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 11)
                    .fill(Color.white.opacity(0.045))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11)
                            .stroke(Color.white.opacity(0.08), lineWidth: 0.6)
                    )
            )
        } else if clipboard.isScreenLocked {
            VStack(spacing: 6) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(Color.white.opacity(0.50))
                Text("화면이 잠겨 있어 클립보드 기록을 표시하지 않습니다")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.65))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.white.opacity(0.45))

                    TextField("클립보드 검색...", text: $clipboard.searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.white)

                    if !clipboard.searchQuery.isEmpty {
                        Button {
                            clipboard.searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 9.5))
                                .foregroundStyle(Color.white.opacity(0.45))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 7)
                        .fill(Color.white.opacity(0.06))
                )

                let items = clipboard.filteredItems
                if items.isEmpty {
                    VStack(spacing: 4) {
                        Text(clipboard.searchQuery.isEmpty ? "저장된 복사 기록이 없습니다" : "일치하는 항목이 없습니다")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.55))
                        Text("텍스트나 링크를 복사하면 여기에 표시됩니다")
                            .font(.system(size: 8.5))
                            .foregroundStyle(Color.white.opacity(0.36))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    HStack(spacing: 8) {
                        ScrollView(.vertical, showsIndicators: false) {
                            LazyVStack(spacing: 3.5) {
                                ForEach(items) { item in
                                    let isSelected = (clipboard.selectedItem?.id ?? items.first?.id) == item.id
                                    HStack(spacing: 6) {
                                        Image(systemName: item.kind.symbolName)
                                            .font(.system(size: 9, weight: .medium))
                                            .foregroundStyle(
                                                item.isPinned
                                                    ? Color.yellow.opacity(0.88)
                                                    : Color.white.opacity(0.52)
                                            )
                                            .frame(width: 12)

                                        Text(item.displayTitle)
                                            .font(.system(size: 9.2, weight: isSelected ? .semibold : .regular))
                                            .foregroundStyle(Color.white.opacity(isSelected ? 0.96 : 0.80))
                                            .lineLimit(1)

                                        Spacer(minLength: 2)

                                        Button {
                                            clipboard.togglePin(id: item.id)
                                        } label: {
                                            Image(systemName: item.isPinned ? "pin.fill" : "pin")
                                                .font(.system(size: 8))
                                                .foregroundStyle(
                                                    item.isPinned
                                                        ? Color.yellow.opacity(0.85)
                                                        : Color.white.opacity(0.32)
                                                )
                                        }
                                        .buttonStyle(.plain)

                                        Button {
                                            clipboard.deleteItem(id: item.id)
                                        } label: {
                                            Image(systemName: "trash")
                                                .font(.system(size: 8))
                                                .foregroundStyle(Color.white.opacity(0.35))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 4)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6)
                                            .fill(Color.white.opacity(isSelected ? 0.13 : 0.04))
                                    )
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        clipboard.selectedItemID = item.id
                                    }
                                    .onTapGesture(count: 2) {
                                        model.copyClipboardItem(item)
                                    }
                                }
                            }
                        }
                        .frame(width: 228)

                        if let activeItem = clipboard.selectedItem ?? items.first {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(activeItem.previewText)
                                    .font(.system(size: 9, design: activeItem.kind == .link ? .monospaced : .default))
                                    .foregroundStyle(Color.white.opacity(0.86))
                                    .lineLimit(4)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                                HStack(spacing: 4) {
                                    if let appName = activeItem.sourceAppName {
                                        Text(appName)
                                            .font(.system(size: 7.8))
                                            .foregroundStyle(Color.white.opacity(0.42))
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 2)
                                    Text("\(activeItem.characterCount)자")
                                        .font(.system(size: 7.8, design: .rounded))
                                        .foregroundStyle(Color.white.opacity(0.42))
                                }

                                HStack(spacing: 5) {
                                    Button {
                                        model.copyClipboardItem(activeItem)
                                    } label: {
                                        Text("복사")
                                            .font(.system(size: 8.8, weight: .semibold))
                                            .foregroundStyle(Color.black)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 3.5)
                                            .background(Capsule().fill(Color.white.opacity(0.92)))
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        model.pasteClipboardItem(activeItem)
                                    } label: {
                                        Text("붙여넣기")
                                            .font(.system(size: 8.8, weight: .semibold))
                                            .foregroundStyle(Color.white.opacity(0.90))
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 3.5)
                                            .background(Capsule().fill(Color.white.opacity(0.12)))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Color.white.opacity(0.045))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8)
                                            .stroke(Color.white.opacity(0.08), lineWidth: 0.5)
                                    )
                            )
                        }
                    }
                    .frame(maxHeight: .infinity)
                }
            }
        }
    }
}

private struct ShelfItemCardView: View {
    let item: ShelfItem
    let onRemove: () -> Void
    let onOpen: () -> Void
    let onReveal: () -> Void

    @State private var isHovered = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 4) {
                Image(nsImage: item.icon)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 34, height: 34)
                    .padding(.top, 5)

                Text(item.name)
                    .font(.system(size: 9.2, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.92))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 4)

                Text(item.sizeFormatted)
                    .font(.system(size: 8, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.45))
                    .lineLimit(1)
            }
            .padding(.vertical, 5)
            .frame(width: 82, height: 96)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.white.opacity(isHovered ? 0.08 : 0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.white.opacity(isHovered ? 0.16 : 0.08), lineWidth: 0.5)
            )

            if isHovered {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.65))
                }
                .buttonStyle(.plain)
                .padding(4)
                .transition(.opacity)
            }
        }
        .frame(width: 82, height: 96)
        .onHover { hovering in
            isHovered = hovering
            if hovering {
                NSCursor.pointingHand.push()
            } else {
                NSCursor.pop()
            }
        }
        .onDrag {
            NSItemProvider(object: item.url as NSURL)
        }
        .onTapGesture(count: 2, perform: onOpen)
        .contextMenu {
            Button("열기") { onOpen() }
            Button("Finder에서 보기") { onReveal() }
            Divider()
            Button("보관함에서 제거") { onRemove() }
        }
        .help("\(item.name) (\(item.sizeFormatted))\n드래그하여 다른 앱으로 이동")
    }
}

private struct ExpandedIslandView: View {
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


private struct MediaHeaderVolumePillView: View {
    @ObservedObject var hardware: HardwareControlService
    let tint: Color

    var body: some View {
        let state = hardware.audioOutput
        HStack(spacing: 5.5) {
            Button {
                hardware.toggleAudioMute()
            } label: {
                Image(systemName: audioSymbol(for: state))
                    .font(.system(size: 9.8, weight: .semibold))
                    .foregroundStyle(state.isMuted ? Color.white.opacity(0.46) : tint)
                    .frame(width: 13, alignment: .center)
            }
            .buttonStyle(.plain)
            .disabled(!state.isSupported)
            .help("음소거 전환 (\(state.statusText))")

            if state.isSupported {
                CompactBarSlider(
                    value: state.isMuted ? 0 : state.level,
                    onChange: hardware.setAudioVolume,
                    onStep: hardware.stepAudioVolume
                )
                .frame(width: 54, height: 14)

                Button {
                    hardware.stepAudioVolume(by: 1)
                } label: {
                    Text(state.isMuted ? "음소거" : state.formattedPercent)
                        .font(.system(size: 9.6, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color.white.opacity(state.isMuted ? 0.50 : 0.88))
                        .lineLimit(1)
                        .frame(width: 30, alignment: .trailing)
                }
                .buttonStyle(.plain)
                .help("\(state.statusText) · 5%p 단위 음량 조절")
            } else {
                Button(action: hardware.openSoundSettings) {
                    Text(state.statusText)
                        .font(.system(size: 9.4, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.72))
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(
            Capsule()
                .fill(Color.white.opacity(0.08))
                .overlay(
                    Capsule()
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
                )
        )
    }

    private func audioSymbol(for state: HardwareSliderState) -> String {
        if state.isMuted || state.level <= 0.001 {
            return "speaker.slash.fill"
        }
        if state.level < 0.35 {
            return "speaker.wave.1.fill"
        }
        if state.level < 0.70 {
            return "speaker.wave.2.fill"
        }
        return "speaker.wave.3.fill"
    }
}

private struct MediaView: View {
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @ObservedObject var model: AppState
    @ObservedObject private var media: NowPlayingService
    @ObservedObject private var hardware: HardwareControlService
    @ObservedObject private var settings: AppSettings
    let contentRevealProgress: CGFloat
    @StateObject private var trackTransition = TrackVisualTransitionState()
    @StateObject private var artworkTransition = TrackVisualTransitionState(mode: .artwork)
    @State private var metadataTrack: NowPlayingTrack?
    @State private var metadataTarget: NowPlayingTrack?
    @State private var metadataOpacity: CGFloat = 1
    @State private var metadataBlur: CGFloat = 0
    @State private var metadataOffset: CGFloat = 0
    @State private var metadataGeneration = 0
    @State private var transportResponse: CGFloat = 0
    @State private var transportResponseGeneration = 0

    init(model: AppState, contentRevealProgress: CGFloat) {
        self.model = model
        self.contentRevealProgress = contentRevealProgress
        _media = ObservedObject(wrappedValue: model.nowPlaying)
        _hardware = ObservedObject(wrappedValue: model.hardware)
        _settings = ObservedObject(wrappedValue: model.settings)
    }

    var body: some View {
        let transitionAllowed = !settings.reduceMotion
            && !systemReduceMotion
            && model.presentation == .expanded
            && contentRevealProgress > 0.985

        Group {
            if let track = trackTransition.displayedTrack ?? media.track {
                player(track)
            } else {
                emptyState
            }
        }
        .padding(.horizontal, IslandDesignTokens.horizontalInset)
        .padding(.top, 4)
        .padding(.bottom, 12)
        .onReceive(media.$track) { track in
            trackTransition.receive(
                track,
                animated: transitionAllowed,
                duration: 0.20
            )
            artworkTransition.receive(
                track,
                animated: transitionAllowed,
                duration: 0.22
            )
            receiveMetadata(track, animated: transitionAllowed)
        }
        .onChange(of: transitionAllowed) { _, isAllowed in
            guard !isAllowed else { return }
            trackTransition.receive(
                media.track,
                animated: false,
                duration: 0.20
            )
            artworkTransition.receive(
                media.track,
                animated: false,
                duration: 0.22
            )
            receiveMetadata(media.track, animated: false)
        }
        .onReceive(media.$transportRevision.dropFirst()) { _ in
            animateTransportResponse(animated: transitionAllowed)
        }
    }

    private func player(_ track: NowPlayingTrack) -> some View {
        let controlAccent = interpolatedArtworkAccent(fallback: track)
        let controlsMatchCurrentTrack = media.controlsMatch(track)
        let canSkipSeconds = controlsMatchCurrentTrack && track.duration > 0

        return HStack(spacing: 14) {
            Button {
                model.openSourceApp()
            } label: {
                ZStack {
                    if let outgoingTrack = artworkTransition.outgoingTrack {
                        expandedAlbum(
                            outgoingTrack,
                            sourceTrack: outgoingTrack,
                            appearance: expandedOutgoingAppearance(artworkTransition.progress)
                        )
                    }

                    expandedAlbum(
                        artworkTransition.displayedTrack ?? trackTransition.displayedTrack ?? track,
                        sourceTrack: track,
                        appearance: expandedArtworkIncomingAppearance(artworkTransition.progress)
                    )
                }
            }
            .buttonStyle(MediaCoverButtonStyle())
            .onHover { isHovered in
                if isHovered {
                    NSCursor.pointingHand.push()
                } else {
                    NSCursor.pop()
                }
            }
            .help("\(track.sourceName) 열기")
            .accessibilityLabel("\(track.sourceName) 열기")
            .frame(width: 116, height: 116)
            .scaleEffect(1 - 0.022 * transportResponse)
            .blur(radius: 0.65 * transportResponse)

            VStack(alignment: .leading, spacing: 5) {
                expandedMetadata(metadataTrack ?? track, accent: controlAccent)
                    .blur(radius: metadataBlur)
                    .opacity(metadataOpacity)
                    .offset(y: metadataOffset)
                    .frame(maxWidth: .infinity, minHeight: 36, alignment: .topLeading)

                HStack(spacing: 0) {
                    HStack(spacing: 10) {
                        MediaControlButton(
                            symbol: "gobackward.15",
                            label: "15초 뒤로",
                            size: 27,
                            isEnabled: canSkipSeconds,
                            action: { media.skipBackward(15) }
                        )
                        MediaControlButton(
                            symbol: "backward.fill",
                            label: "이전 항목",
                            size: 30,
                            isEnabled: controlsMatchCurrentTrack,
                            action: media.previousTrack
                        )
                        MediaControlButton(
                            symbol: track.isPlaying ? "pause.fill" : "play.fill",
                            label: track.isPlaying ? "일시 정지" : "재생",
                            size: 34,
                            prominent: true,
                            isEnabled: controlsMatchCurrentTrack,
                            action: media.togglePlayPause
                        )
                        MediaControlButton(
                            symbol: "forward.fill",
                            label: "다음 항목",
                            size: 30,
                            isEnabled: controlsMatchCurrentTrack,
                            action: media.nextTrack
                        )
                        MediaControlButton(
                            symbol: "goforward.15",
                            label: "15초 앞으로",
                            size: 27,
                            isEnabled: canSkipSeconds,
                            action: { media.skipForward(15) }
                        )
                    }

                    Spacer(minLength: 8)

                    Rectangle()
                        .fill(Color.white.opacity(0.10))
                        .frame(width: 1, height: 20)

                    Spacer(minLength: 8)

                    Button {
                        model.openSourceApp()
                    } label: {
                        HStack(spacing: 4.5) {
                            Image(systemName: "arrow.up.forward.app.fill")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(controlAccent.color)
                            Text("앱 열기")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Color.white.opacity(0.90))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 8.5)
                        .frame(height: 26)
                        .background(
                            Capsule()
                                .fill(Color.white.opacity(0.09))
                                .overlay(
                                    Capsule()
                                        .strokeBorder(Color.white.opacity(0.11), lineWidth: 0.5)
                                )
                        )
                    }
                    .buttonStyle(MediaPressButtonStyle())
                    .help("\(track.sourceName)으로 이동")
                }
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(Color.white.opacity(0.055))
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.09), lineWidth: 0.5)
                        )
                )

                MediaProgressView(
                    track: track,
                    tint: controlAccent.color,
                    isInteractive: controlsMatchCurrentTrack,
                    reduceMotion: settings.reduceMotion || systemReduceMotion,
                    onInteractionChanged: model.setMediaInteractionActive,
                    onSeek: media.seek
                )
            }
            .frame(maxWidth: .infinity, maxHeight: 116, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func interpolatedArtworkAccent(fallback track: NowPlayingTrack) -> MediaAccent {
        let incoming = artworkTransition.displayedTrack ?? track
        guard let outgoing = artworkTransition.outgoingTrack else { return incoming.accent }
        let phase = trackTransitionSmoothStep(trackTransitionClamp(artworkTransition.progress))
        return outgoing.accent.mixed(with: incoming.accent, otherFraction: Double(phase))
    }

    private func animateTransportResponse(animated: Bool) {
        transportResponseGeneration += 1
        let generation = transportResponseGeneration
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            transportResponse = 0
        }
        guard animated else { return }
        withAnimation(.easeOut(duration: 0.045)) {
            transportResponse = 1
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.045) {
            guard transportResponseGeneration == generation else { return }
            withAnimation(.interactiveSpring(response: 0.16, dampingFraction: 0.76)) {
                transportResponse = 0
            }
        }
    }

    private func expandedAlbum(
        _ track: NowPlayingTrack,
        sourceTrack: NowPlayingTrack,
        appearance: TrackTransitionAppearance
    ) -> some View {
        AlbumArtworkView(
            track: track,
            sourceTrack: sourceTrack,
            showsSourceIcon: true,
            size: 116,
            cornerRadius: IslandDesignTokens.cardCornerRadius
        )
            .compositingGroup()
            .shadow(color: track.accent.color.opacity(0.18), radius: 12, y: 2)
            .shadow(color: .black.opacity(0.42), radius: 12, y: 6)
            .scaleEffect(appearance.scale)
            .blur(radius: appearance.blurRadius)
            .opacity(appearance.opacity)
    }

    private func expandedMetadata(_ track: NowPlayingTrack, accent: MediaAccent) -> some View {
        let outputName = hardware.audioOutput.statusText
        let compactOutput = compactOutputDeviceName(for: outputName)
        return HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.98))
                    .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
                    .lineLimit(1)

                Text(subtitleText(for: track))
                    .font(.system(size: 11.2, weight: .medium))
                    .foregroundStyle(.white.opacity(0.76))
                    .shadow(color: .black.opacity(0.35), radius: 1.5, y: 1)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)

            Button(action: hardware.openSoundSettings) {
                HStack(spacing: 4) {
                    Image(systemName: outputDeviceSymbol(for: outputName))
                        .font(.system(size: 9.2, weight: .semibold))
                        .foregroundStyle(accent.color)
                    Text(compactOutput)
                        .font(.system(size: 9.4, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.84))
                        .lineLimit(1)
                }
                .padding(.horizontal, 7.5)
                .frame(height: 20)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(0.08))
                        .overlay(
                            Capsule()
                                .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
                        )
                )
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .help("사운드 출력 설정 열기 (\(outputName))")
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func subtitleText(for track: NowPlayingTrack) -> String {
        let trimmedAlbum = track.album.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedAlbum.isEmpty,
           trimmedAlbum.count <= 14,
           trimmedAlbum.caseInsensitiveCompare(track.title) != .orderedSame,
           trimmedAlbum.caseInsensitiveCompare(track.artist) != .orderedSame {
            return "\(track.artist) · \(trimmedAlbum)"
        }
        return "\(track.artist) · \(track.sourceName)"
    }

    private func compactOutputDeviceName(for name: String) -> String {
        let lower = name.lowercased()
        if (lower.contains("macbook") || lower.contains("built-in") || lower.contains("internal"))
            && (lower.contains("스피커") || lower.contains("speaker")) {
            return "내장 스피커"
        }
        return name
    }

    private func outputDeviceSymbol(for name: String) -> String {
        let lower = name.lowercased()
        if lower.contains("airpods") {
            return "airpodspro"
        }
        if lower.contains("headphone") || lower.contains("헤드폰") || lower.contains("buds") || lower.contains("이어폰") {
            return "headphones"
        }
        if lower.contains("display") || lower.contains("모니터") || lower.contains("hdmi") {
            return "tv.and.hifispeaker.fill"
        }
        return "hifispeaker.fill"
    }

    private func expandedOutgoingAppearance(_ progress: CGFloat) -> TrackTransitionAppearance {
        let opacityPhase = trackTransitionSmoothStep(trackTransitionClamp(progress))
        let detailPhase = trackTransitionSmoothStep(trackTransitionClamp(progress / 0.55))
        return TrackTransitionAppearance(
            opacity: 1 - opacityPhase,
            blurRadius: 3.2 * detailPhase,
            scale: 1 + 0.018 * detailPhase
        )
    }

    private func expandedArtworkIncomingAppearance(_ progress: CGFloat) -> TrackTransitionAppearance {
        let opacityPhase = trackTransitionSmoothStep(trackTransitionClamp(progress))
        let detailPhase = trackTransitionSmoothStep(trackTransitionClamp((progress - 0.06) / 0.94))
        return TrackTransitionAppearance(
            opacity: opacityPhase,
            blurRadius: 5.8 * (1 - detailPhase),
            scale: 0.965 + 0.035 * detailPhase
        )
    }

    private func receiveMetadata(
        _ incomingTrack: NowPlayingTrack?,
        animated: Bool
    ) {
        guard let incomingTrack else {
            metadataGeneration += 1
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                metadataTrack = nil
                metadataTarget = nil
                metadataOpacity = 1
                metadataBlur = 0
                metadataOffset = 0
            }
            return
        }

        guard let current = metadataTrack else {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                metadataTrack = incomingTrack
                metadataTarget = nil
                metadataOpacity = 1
                metadataBlur = 0
                metadataOffset = 0
            }
            return
        }

        guard animated else {
            metadataGeneration += 1
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                metadataTrack = incomingTrack
                metadataTarget = nil
                metadataOpacity = 1
                metadataBlur = 0
                metadataOffset = 0
            }
            return
        }

        let incomingKey = metadataKey(for: incomingTrack)
        let currentKey = metadataKey(for: current)
        if metadataTarget != nil {
            if incomingKey == currentKey {
                // The authoritative stream returned to what is already on
                // screen (for example next then previous before midpoint).
                // Cancel the stale closure and restore the current text.
                metadataGeneration += 1
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    metadataTrack = incomingTrack
                    metadataTarget = nil
                    metadataOpacity = 1
                    metadataBlur = 0
                    metadataOffset = 0
                }
            } else {
                // Latest wins without restarting the short fade. Playback
                // updates for the same target only refresh its model.
                metadataTarget = incomingTrack
            }
            return
        }

        guard currentKey != incomingKey else {
            metadataGeneration += 1
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                metadataTrack = incomingTrack
            }
            return
        }

        metadataTarget = incomingTrack
        metadataGeneration += 1
        let generation = metadataGeneration
        withAnimation(.timingCurve(0.36, 0, 0.74, 0.42, duration: 0.05)) {
            metadataOpacity = 0
            metadataBlur = 1.8
            metadataOffset = -2
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            guard metadataGeneration == generation,
                  let latestTarget = metadataTarget
            else { return }
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                metadataTrack = latestTarget
                metadataTarget = nil
                metadataOpacity = 0
                metadataBlur = 2.2
                metadataOffset = 2
            }
            withAnimation(.timingCurve(0.18, 0.78, 0.24, 1, duration: 0.11)) {
                metadataOpacity = 1
                metadataBlur = 0
                metadataOffset = 0
            }
        }
    }

    private func metadataKey(for track: NowPlayingTrack) -> String {
        [track.logicalIdentifier, track.title, track.artist]
            .joined(separator: "\u{1F}")
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Spacer(minLength: 0)

            HStack(spacing: 10) {
                Image(systemName: "music.note")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.76))
                    .frame(width: 36, height: 36)
                    .background(
                        RoundedRectangle(cornerRadius: IslandDesignTokens.subcardCornerRadius, style: .continuous)
                            .fill(.white.opacity(0.06))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: IslandDesignTokens.subcardCornerRadius, style: .continuous)
                            .strokeBorder(.white.opacity(0.09), lineWidth: 0.5)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text("재생 중인 미디어 없음")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.88))

                    Text("미디어 앱을 실행해 바로 재생을 시작하세요")
                        .font(.system(size: 9.8, weight: .medium))
                        .foregroundStyle(.white.opacity(0.48))
                        .lineLimit(1)
                }
            }

            HStack(spacing: 8) {
                quickLaunchAppButton(
                    title: "Apple Music",
                    symbol: "music.note",
                    bundleIdentifier: "com.apple.Music",
                    fallbackURL: URL(string: "music://")
                )
                quickLaunchAppButton(
                    title: "Spotify",
                    symbol: "waveform.circle.fill",
                    bundleIdentifier: "com.spotify.client",
                    fallbackURL: URL(string: "https://open.spotify.com")
                )
                quickLaunchAppButton(
                    title: "YouTube Music",
                    symbol: "play.circle.fill",
                    bundleIdentifier: nil,
                    fallbackURL: URL(string: "https://music.youtube.com")
                )
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func quickLaunchAppButton(
        title: String,
        symbol: String,
        bundleIdentifier: String?,
        fallbackURL: URL?
    ) -> some View {
        Button {
            if let bundleIdentifier,
               let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
                NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
            } else if let fallbackURL {
                NSWorkspace.shared.open(fallbackURL)
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.82))
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.86))
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(
                Capsule()
                    .fill(.white.opacity(0.065))
                    .overlay(
                        Capsule()
                            .strokeBorder(.white.opacity(0.09), lineWidth: 0.5)
                    )
            )
        }
        .buttonStyle(MediaPressButtonStyle())
    }
}

private struct MediaControlButton: View {
    let symbol: String
    let label: String
    let size: CGFloat
    var prominent = false
    var isEnabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: prominent ? 15.5 : 11.5, weight: .semibold))
                .frame(width: size, height: size)
                .background(
                    Circle().fill(prominent ? Color.white : Color.white.opacity(0.11))
                )
                .overlay(
                    Circle().strokeBorder(
                        prominent ? Color.clear : Color.white.opacity(0.08),
                        lineWidth: 0.5
                    )
                )
                .foregroundStyle(prominent ? Color.black : Color.white.opacity(0.86))
                .shadow(color: prominent ? .black.opacity(0.28) : .clear, radius: 5, y: 2)
        }
        .buttonStyle(MediaPressButtonStyle())
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.38)
        .accessibilityLabel(label)
    }
}

private struct MediaCoverButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(
                .interactiveSpring(response: 0.16, dampingFraction: 0.72),
                value: configuration.isPressed
            )
    }
}


private struct MediaPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.89 : 1)
            .brightness(configuration.isPressed ? 0.07 : 0)
            .animation(
                .interactiveSpring(response: 0.16, dampingFraction: 0.72),
                value: configuration.isPressed
            )
    }
}

private struct MediaProgressView: View {
    let track: NowPlayingTrack
    let tint: Color
    let isInteractive: Bool
    let reduceMotion: Bool
    let onInteractionChanged: (Bool) -> Void
    let onSeek: (TimeInterval) -> Void
    @State private var isHovering = false
    @State private var hoverFraction: Double?
    @State private var dragFraction: Double?
    @State private var pendingSeekFraction: Double?
    @State private var seekGeneration = 0

    var body: some View {
        let canSeek = isInteractive && track.duration > 0

        TimelineView(.periodic(from: .now, by: track.isPlaying ? 0.5 : 60)) { timeline in
            let elapsed = track.elapsed(at: timeline.date)
            let progress = track.duration > 0 ? min(max(elapsed / track.duration, 0), 1) : 0
            let interactionFraction = dragFraction ?? hoverFraction
            let displayedProgress = dragFraction ?? pendingSeekFraction ?? progress
            let isActive = canSeek && (isHovering || dragFraction != nil)

            VStack(spacing: 3) {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(isActive ? 0.20 : 0.15))
                            .frame(height: isActive ? 5.5 : 3.5)
                        Capsule()
                            .fill(tint.opacity(isActive ? 0.98 : 0.90))
                            .frame(width: max(3.5, proxy.size.width * displayedProgress))
                            .frame(height: isActive ? 5.5 : 3.5)
                            .shadow(
                                color: tint.opacity(isActive ? 0.46 : 0.28),
                                radius: isActive ? 3 : 2
                            )

                        Circle()
                            .fill(Color.white)
                            .overlay(Circle().stroke(tint.opacity(0.75), lineWidth: 1))
                            .shadow(color: tint.opacity(0.52), radius: 3)
                            .frame(width: 8.5, height: 8.5)
                            .scaleEffect(isActive ? 1 : 0.55)
                            .opacity(isActive ? 1 : 0)
                            .position(
                                x: thumbX(
                                    fraction: interactionFraction ?? displayedProgress,
                                    width: proxy.size.width
                                ),
                                y: proxy.size.height / 2
                            )

                    }
                    .frame(maxHeight: .infinity, alignment: .center)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                guard canSeek,
                                      proxy.size.width > 0
                                else { return }
                                if dragFraction == nil {
                                    onInteractionChanged(true)
                                }
                                dragFraction = clampedFraction(
                                    x: value.location.x,
                                    width: proxy.size.width
                                )
                            }
                            .onEnded { value in
                                guard canSeek,
                                      proxy.size.width > 0
                                else {
                                    resetInteraction()
                                    return
                                }
                                let fraction = clampedFraction(
                                    x: value.location.x,
                                    width: proxy.size.width
                                )
                                pendingSeekFraction = fraction
                                onSeek(track.duration * fraction)
                                dragFraction = nil
                                onInteractionChanged(false)
                                schedulePendingSeekReset()
                            }
                    )
                    .onContinuousHover { phase in
                        guard canSeek, proxy.size.width > 0 else { return }
                        switch phase {
                        case let .active(location):
                            if !isHovering {
                                animateInteraction { isHovering = true }
                            }
                            guard dragFraction == nil else { return }
                            let rawFraction = clampedFraction(
                                x: location.x,
                                width: proxy.size.width
                            )
                            let quantizedSeconds = (track.duration * rawFraction).rounded()
                            let quantizedFraction = quantizedSeconds / track.duration
                            if hoverFraction != quantizedFraction {
                                hoverFraction = quantizedFraction
                            }
                        case .ended:
                            animateInteraction {
                                isHovering = false
                                hoverFraction = nil
                            }
                        }
                    }
                    .allowsHitTesting(canSeek)
                    .animation(
                        reduceMotion ? nil : .easeOut(duration: 0.16),
                        value: isActive
                    )
                }
                .frame(height: 10)

                let currentElapsedSeconds = Int(
                    (interactionFraction.map { track.duration * $0 }
                        ?? pendingSeekFraction.map { track.duration * $0 }
                        ?? elapsed)
                        .rounded(.down)
                )
                let totalSeconds = Int(track.duration.rounded())
                let remainingSeconds = max(0, totalSeconds - currentElapsedSeconds)

                HStack {
                    Text(currentElapsedSeconds.clockText)
                        .foregroundStyle(.white.opacity(0.68))

                    Spacer()

                    if track.duration > 0 {
                        Text("\(track.isPlaying ? "재생 중" : "일시 정지") · -\(remainingSeconds.clockText)")
                            .font(.system(size: 9.4, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.46))
                    } else {
                        Text(track.isPlaying ? "실시간 재생 중" : "일시 정지")
                            .font(.system(size: 9.4, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.46))
                    }

                    Spacer()

                    Text(track.duration > 0 ? totalSeconds.clockText : "--:--")
                        .foregroundStyle(.white.opacity(0.68))
                }
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .monospacedDigit()
            }
        }
        .onChange(of: canSeek) { _, enabled in
            if !enabled { resetInteraction() }
        }
        .onChange(of: track.logicalIdentifier) { _, _ in
            resetInteraction()
            pendingSeekFraction = nil
            seekGeneration += 1
        }
        .onChange(of: track.elapsedTime) { _, _ in
            reconcilePendingSeek()
        }
        .onDisappear {
            resetInteraction()
            pendingSeekFraction = nil
            seekGeneration += 1
        }
    }

    private func clampedFraction(x: CGFloat, width: CGFloat) -> Double {
        Double(min(max(x / max(width, 1), 0), 1))
    }

    private func thumbX(fraction: Double, width: CGFloat) -> CGFloat {
        min(max(CGFloat(fraction) * width, 4), max(4, width - 4))
    }

    private func animateInteraction(_ changes: () -> Void) {
        if reduceMotion {
            changes()
        } else {
            withAnimation(.easeOut(duration: 0.16), changes)
        }
    }

    private func resetInteraction() {
        let wasDragging = dragFraction != nil
        isHovering = false
        hoverFraction = nil
        dragFraction = nil
        if wasDragging { onInteractionChanged(false) }
    }

    private func reconcilePendingSeek() {
        guard let target = pendingSeekFraction, track.duration > 0 else { return }
        let current = track.elapsed() / track.duration
        let tolerance = max(0.012, 2 / track.duration)
        if abs(current - target) <= tolerance {
            pendingSeekFraction = nil
            seekGeneration += 1
        }
    }

    private func schedulePendingSeekReset() {
        seekGeneration += 1
        let generation = seekGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            guard seekGeneration == generation else { return }
            pendingSeekFraction = nil
        }
    }
}

private struct NoticeView: View {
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

private extension Int {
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
