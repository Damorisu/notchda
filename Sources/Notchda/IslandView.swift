import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

struct IslandRootView: View {
    @ObservedObject var model: AppState
    @State private var isDropTargeted = false

    var body: some View {
        GeometryReader { proxy in
            let expansion = shellExpansion(for: proxy.size)
            let mediaReveal = compactMediaReveal(for: proxy.size)
            let compactOpacity = 1 - smootherStep(unitClamp(expansion / 0.22))
            let contentProgress = smootherStep(unitClamp((expansion - 0.06) / 0.78))
            let compactShadowOpacity = 0.05 + 0.11 * mediaReveal
            let shadowOpacity = compactShadowOpacity + (0.26 - compactShadowOpacity) * expansion

            ZStack(alignment: .top) {
                // The NSPanel bounds are the only source of shell size. This
                // surface never adopts a future intrinsic width or height.
                Color.black

                CollapsedView(
                    geometry: model.geometry,
                    media: model.nowPlaying,
                    mediaRevealProgress: mediaReveal,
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
                    .padding(.top, model.geometry.physicalNotchHeight)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    // Content emerges downward from behind the physical notch.
                    // No scale transform is used, so the shell never looks like
                    // a detached pill growing around its own center.
                    .offset(y: -10 * (1 - contentProgress))
                    .blur(radius: 5.5 * (1 - contentProgress))
                    .opacity(contentProgress)
                    .shadow(
                        color: .black.opacity(0.32 * contentProgress),
                        radius: 11,
                        y: 5
                    )
                    .allowsHitTesting(contentProgress > 0.94)
                    .accessibilityHidden(contentProgress < 0.94)
                }

                if let notice = model.notice, expansion > 0.5 {
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        NoticeView(message: notice)
                            .padding(.bottom, 12)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                // A faint reflected edge gives the black surface definition
                // without changing it into a gradient or grey capsule.
                IslandShape(
                    hasPhysicalNotch: model.geometry.hasPhysicalNotch,
                    expansion: expansion
                )
                .stroke(
                    Color.white.opacity(0.018 + 0.032 * expansion),
                    lineWidth: 0.65
                )
                .blur(radius: 0.2 + 0.15 * expansion)
                .allowsHitTesting(false)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipShape(IslandShape(
                hasPhysicalNotch: model.geometry.hasPhysicalNotch,
                expansion: expansion
            ))
            .shadow(
                color: .black.opacity(shadowOpacity * 0.55),
                radius: 3 + 4 * expansion,
                y: 1 + 2 * expansion
            )
            .shadow(
                color: .black.opacity(shadowOpacity),
                radius: 9 + 9 * expansion,
                y: 4 + 5 * expansion
            )
        }
        .contentShape(Rectangle())
        .onHover(perform: model.hoverChanged)
        .onDrop(of: [.fileURL], delegate: IslandDropDelegate(model: model, isTargeted: $isDropTargeted))
        .contextMenu {
            Button(model.presentation == .expanded ? "아일랜드 닫기" : "아일랜드 열기") {
                model.toggleExpanded()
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

    private func shellExpansion(for size: CGSize) -> CGFloat {
        let collapsedHeight = model.geometry.size(for: .collapsed).height
        let expandedHeight = model.geometry.size(for: .expanded).height
        return unitClamp((size.height - collapsedHeight) / max(1, expandedHeight - collapsedHeight))
    }

    private func compactMediaReveal(for size: CGSize) -> CGFloat {
        let idleWidth = model.geometry.size(for: .collapsed).width
        let mediaWidth = model.geometry.size(for: .collapsed, mediaActive: true).width
        return unitClamp((size.width - idleWidth) / max(1, mediaWidth - idleWidth))
    }

    private func unitClamp(_ value: CGFloat) -> CGFloat {
        min(max(value, 0), 1)
    }

    private func smootherStep(_ value: CGFloat) -> CGFloat {
        let x = unitClamp(value)
        return x * x * x * (x * (x * 6 - 15) + 10)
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
    let mediaRevealProgress: CGFloat
    let shellExpansion: CGFloat
    @ObservedObject var settings: AppSettings
    @StateObject private var trackTransition = TrackVisualTransitionState()
    @StateObject private var artworkTransition = TrackVisualTransitionState(mode: .artwork)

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
            .accessibilityLabel(media.track.map { "\($0.title), \($0.artist), 재생 중" } ?? "Notchda 노치")
        } else {
            if let track = media.track, track.isPlaying {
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
    }

    private func compactAlbumLayer(
        track: NowPlayingTrack,
        sourceTrack: NowPlayingTrack,
        proxySize: CGSize,
        revealProgress: CGFloat,
        appearance: TrackTransitionAppearance
    ) -> some View {
        let centerX = proxySize.width / 2
        // The concave shoulder consumes 8 pt of each 35 pt wing. Both layers
        // use the exact same positions so a track change cannot read as a
        // left-to-right slide.
        let wingCenterOffset = geometry.physicalNotchWidth / 2 + 13.5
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
        let wingCenterOffset = geometry.physicalNotchWidth / 2 + 13.5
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

    var body: some View {
        Group {
            if let artwork = track.artwork {
                Image(nsImage: artwork)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(Color.white.opacity(0.09))
                    .overlay {
                        Image(systemName: "music.note")
                            .font(.system(size: size * 0.36, weight: .semibold))
                            .foregroundStyle(track.accent.color.opacity(0.84))
                    }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius)
                .stroke(Color.white.opacity(size >= 80 ? 0.08 : 0.10), lineWidth: 0.5)
        }
        .overlay(alignment: .bottomTrailing) {
            if showsSourceIcon,
               let sourceIcon = MediaSourceIconResolver.icon(for: sourceTrack ?? track) {
                let badgeSize: CGFloat = size >= 80 ? 25 : 7.5
                let badgeRadius = badgeSize * 0.28

                Image(nsImage: sourceIcon)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .padding(size >= 80 ? 1.7 : 0.7)
                    .frame(width: badgeSize, height: badgeSize)
                    .background(
                        RoundedRectangle(cornerRadius: badgeRadius)
                            .fill(Color.black.opacity(0.96))
                    )
                    .clipShape(RoundedRectangle(cornerRadius: badgeRadius))
                    .overlay {
                        RoundedRectangle(cornerRadius: badgeRadius)
                            .stroke(Color.white.opacity(0.16), lineWidth: 0.65)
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
                    withAnimation(.interactiveSpring(response: 0.22, dampingFraction: 0.82)) {
                        selectedTab = tab
                    }
                } label: {
                    Text(tab.rawValue)
                        .font(.system(size: 9.5, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.48))
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(Color.white.opacity(0.18))
                                    .matchedGeometryEffect(id: "activeTabCapsule", in: namespace)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(
            Capsule().fill(Color.white.opacity(0.065))
        )
        .overlay(
            Capsule().stroke(Color.white.opacity(0.08), lineWidth: 0.5)
        )
    }
}

private struct WeatherCardView: View {
    @ObservedObject var weather: WeatherService
    let onOpen: () -> Void

    var body: some View {
        let snapshot = weather.snapshot
        Button(action: onOpen) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color.white.opacity(0.055))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(Color.white.opacity(0.09), lineWidth: 0.6)
                    )

                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .center, spacing: 4) {
                        Image(systemName: snapshot.conditionSymbol)
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(snapshot.conditionTint)
                        Spacer(minLength: 2)
                        Text(snapshot.locationName)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.68))
                            .lineLimit(1)
                    }

                    Spacer(minLength: 0)

                    Text("\(snapshot.temperature)°")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.white)
                        .padding(.vertical, 1)

                    Spacer(minLength: 0)

                    Text(snapshot.conditionText)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.92))
                        .lineLimit(1)

                    Text("↑\(snapshot.highTemperature)° ↓\(snapshot.lowTemperature)°")
                        .font(.system(size: 8.5, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.50))
                        .lineLimit(1)
                }
                .padding(10)
            }
            .frame(width: 104, height: 104)
        }
        .buttonStyle(MediaCoverButtonStyle())
        .onHover { isHovered in
            if isHovered {
                NSCursor.pointingHand.push()
            } else {
                NSCursor.pop()
            }
        }
        .help("날씨 열기")
        .accessibilityLabel("\(snapshot.locationName) 날씨 \(snapshot.temperature)도 \(snapshot.conditionText)")
    }
}

private struct CalendarSpotlightView: View {
    @ObservedObject var calendar: CalendarService
    let onOpen: () -> Void

    private var formattedToday: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.dateFormat = "M월 d일 (E)"
        return formatter.string(from: Date())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 0) {
                HStack(spacing: 5) {
                    Image(systemName: "calendar")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color(red: 1.0, green: 0.32, blue: 0.32))
                    Text(formattedToday)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.90))
                }

                Spacer(minLength: 0)
            }
            .frame(height: 18)

            if calendar.authorizationDenied {
                Button(action: onOpen) {
                    VStack(alignment: .leading, spacing: 3) {
                        Spacer()
                        Text("캘린더 접근 권한이 필요해요")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.80))
                        Text("시스템 설정에서 권한을 켜주세요")
                            .font(.system(size: 9.5))
                            .foregroundStyle(Color.white.opacity(0.45))
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            } else if calendar.events.isEmpty {
                Button(action: onOpen) {
                    VStack(alignment: .leading, spacing: 2) {
                        Spacer()
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(Color.white.opacity(0.35))
                            VStack(alignment: .leading, spacing: 1) {
                                Text("오늘 예정된 일정이 없어요")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(Color.white.opacity(0.78))
                                Text("캘린더에서 새 일정 보기")
                                    .font(.system(size: 9))
                                    .foregroundStyle(Color.white.opacity(0.40))
                            }
                        }
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 5) {
                        ForEach(calendar.events) { event in
                            Button(action: onOpen) {
                                HStack(spacing: 7) {
                                    Capsule()
                                        .fill(Color(nsColor: event.calendarColor))
                                        .frame(width: 3, height: 22)

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(event.title)
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .foregroundStyle(Color.white.opacity(0.92))
                                            .lineLimit(1)

                                        HStack(spacing: 4) {
                                            Text(event.formattedTime)
                                                .font(.system(size: 8.5, weight: .medium))
                                                .foregroundStyle(Color.white.opacity(0.55))

                                            if let location = event.location, !location.isEmpty {
                                                Text("·")
                                                    .font(.system(size: 8))
                                                    .foregroundStyle(Color.white.opacity(0.35))
                                                Text(location)
                                                    .font(.system(size: 8.5))
                                                    .foregroundStyle(Color.white.opacity(0.45))
                                                    .lineLimit(1)
                                            }
                                        }
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(Color.white.opacity(0.045))
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 1)
                }
                .frame(maxHeight: .infinity)
                .mask(
                    VStack(spacing: 0) {
                        Rectangle().fill(Color.black)
                        LinearGradient(
                            colors: [Color.black, Color.clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 6)
                    }
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: 104, alignment: .topLeading)
    }
}

private struct HomeTabCardView: View {
    @ObservedObject var model: AppState
    let contentRevealProgress: CGFloat

    var body: some View {
        HStack(spacing: 14) {
            WeatherCardView(
                weather: model.weather,
                onOpen: model.openWeatherApp
            )

            CalendarSpotlightView(
                calendar: model.calendar,
                onOpen: model.openCalendarApp
            )
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

private struct ShelfTabView: View {
    @ObservedObject var shelf: ShelfService
    let contentRevealProgress: CGFloat
    let onDropURLs: ([URL]) -> Void
    @State private var isDropTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: "tray.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color(red: 0.42, green: 0.76, blue: 1.0))

                Text("보관함")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.90))

                if !shelf.items.isEmpty {
                    Text("\(shelf.items.count)")
                        .font(.system(size: 8.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.85))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.white.opacity(0.12)))

                    Spacer(minLength: 0)

                    Button("비우기") {
                        withAnimation(.easeOut(duration: 0.16)) {
                            shelf.clearAll()
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.40))
                    .onHover { isHovered in
                        if isHovered { NSCursor.pointingHand.push() } else { NSCursor.pop() }
                    }
                    .padding(.trailing, 140)
                } else {
                    Spacer(minLength: 140)
                }
            }
            .frame(height: 18)

            if shelf.items.isEmpty {
                emptyDropZone
            } else {
                shelfItemsList
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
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

                Text(isDropTargeted ? "여기에 드롭" : "파일 드롭")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.white.opacity(isDropTargeted ? 0.90 : 0.50))
            }
        }
        .frame(height: 82)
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
            .padding(.vertical, 3)
            .padding(.horizontal, 1)
        }
        .frame(height: 82)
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
        .frame(width: 50, height: 76)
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

private struct ShelfItemCardView: View {
    let item: ShelfItem
    let onRemove: () -> Void
    let onOpen: () -> Void
    let onReveal: () -> Void

    @State private var isHovered = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 3) {
                Image(nsImage: item.icon)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 30, height: 30)
                    .padding(.top, 4)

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
            .padding(.vertical, 4)
            .frame(width: 74, height: 76)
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
        .frame(width: 74, height: 76)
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

    var body: some View {
        ZStack(alignment: .topTrailing) {
            ZStack {
                switch model.activeTab {
                case .home:
                    HomeTabCardView(
                        model: model,
                        contentRevealProgress: contentRevealProgress
                    )
                    .transition(.opacity)
                case .media:
                    MediaView(
                        model: model,
                        contentRevealProgress: contentRevealProgress
                    )
                    .transition(.opacity)
                case .shelf:
                    ShelfTabView(
                        shelf: model.shelf,
                        contentRevealProgress: contentRevealProgress,
                        onDropURLs: model.handleDroppedURLs
                    )
                    .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.18), value: model.activeTab)

            IslandTabSwitcher(
                selectedTab: $model.activeTab,
                namespace: tabPillNamespace
            )
            .opacity(contentRevealProgress)
            .padding(.trailing, 24)
            .padding(.top, 10)
        }
    }
}

private struct MediaView: View {
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @ObservedObject var model: AppState
    @ObservedObject private var media: NowPlayingService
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
        .padding(.horizontal, 24)
        .padding(.vertical, 10)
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
            .frame(width: 104, height: 104)
            .scaleEffect(1 - 0.022 * transportResponse)
            .blur(radius: 0.65 * transportResponse)

            VStack(alignment: .leading, spacing: 0) {
                expandedMetadata(metadataTrack ?? track, accent: controlAccent)
                    .blur(radius: metadataBlur)
                    .opacity(metadataOpacity)
                    .offset(y: metadataOffset)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)

                Spacer(minLength: 2)

                HStack(spacing: 16) {
                    MediaControlButton(
                        symbol: "backward.fill",
                        label: "이전 곡",
                        size: 28,
                        isEnabled: controlsMatchCurrentTrack,
                        action: media.previousTrack
                    )
                    MediaControlButton(
                        symbol: track.isPlaying ? "pause.fill" : "play.fill",
                        label: track.isPlaying ? "일시 정지" : "재생",
                        size: 38,
                        prominent: true,
                        isEnabled: controlsMatchCurrentTrack,
                        action: media.togglePlayPause
                    )
                    MediaControlButton(
                        symbol: "forward.fill",
                        label: "다음 곡",
                        size: 28,
                        isEnabled: controlsMatchCurrentTrack,
                        action: media.nextTrack
                    )
                }
                .frame(maxWidth: .infinity, alignment: .center)

                MediaProgressView(
                    track: track,
                    tint: controlAccent.color,
                    isInteractive: controlsMatchCurrentTrack,
                    reduceMotion: settings.reduceMotion || systemReduceMotion,
                    onInteractionChanged: model.setMediaInteractionActive,
                    onSeek: media.seek
                )
                    .padding(.top, 1)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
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
            size: 104,
            cornerRadius: 16
        )
            .compositingGroup()
            .shadow(color: track.accent.color.opacity(0.10), radius: 9, y: 1)
            .shadow(color: .black.opacity(0.22), radius: 10, y: 5)
            .shadow(color: .black.opacity(0.42), radius: 3, y: 2)
            .scaleEffect(appearance.scale)
            .blur(radius: appearance.blurRadius)
            .opacity(appearance.opacity)
    }

    private func expandedMetadata(_ track: NowPlayingTrack, accent: MediaAccent) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                AudioWaveformView(
                    isPlaying: track.isPlaying,
                    isVisible: contentRevealProgress > 0.1,
                    barCount: 5,
                    tint: accent.color,
                    glowRadius: 2
                )
                .frame(width: 25, height: 11)

                Spacer(minLength: 0)
            }
            .frame(height: 18)

            Text(track.title)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .lineLimit(1)
                .padding(.top, 3)

            Text(track.artist)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.65))
                .lineLimit(1)
                .padding(.top, 1)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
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
        VStack(spacing: 0) {
            HStack {
                Spacer()
            }
            .frame(height: 18)

            Spacer(minLength: 0)

            Image(systemName: "music.note")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(.white.opacity(0.54))
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: 13).fill(.white.opacity(0.055)))

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                .font(.system(size: prominent ? 15 : 11, weight: .semibold))
                .frame(width: size, height: size)
                .background(
                    Circle().fill(prominent ? Color.white : Color.white.opacity(0.09))
                )
                .foregroundStyle(prominent ? Color.black : Color.white.opacity(0.78))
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

            VStack(spacing: 1) {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(isActive ? 0.17 : 0.12))
                            .frame(height: isActive ? 5 : 3)
                        Capsule()
                            .fill(tint.opacity(isActive ? 0.96 : 0.86))
                            .frame(width: max(3, proxy.size.width * displayedProgress))
                            .frame(height: isActive ? 5 : 3)
                            .shadow(
                                color: tint.opacity(isActive ? 0.46 : 0.28),
                                radius: isActive ? 3 : 2
                            )

                        Circle()
                            .fill(Color.white)
                            .overlay(Circle().stroke(tint.opacity(0.75), lineWidth: 1))
                            .shadow(color: tint.opacity(0.52), radius: 3)
                            .frame(width: 8, height: 8)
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
                .frame(height: 9)

                HStack {
                    Text(
                        Int(
                            (interactionFraction.map { track.duration * $0 }
                                ?? pendingSeekFraction.map { track.duration * $0 }
                                ?? elapsed)
                                .rounded(.down)
                        ).clockText
                    )
                    Spacer()
                    Text(track.duration > 0 ? Int(track.duration.rounded()).clockText : "--:--")
                }
                .font(.system(size: 8, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.34))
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
