import AppKit
import Observation
import SwiftUI

struct AlbumArtworkView: View {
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

    /// The expanded media artwork; the collapsed notch keeps its own small styling.
    private var isExpanded: Bool { size >= 80 }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Group {
            if let artwork = track.artwork {
                Image(nsImage: artwork)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
            } else if isExpanded {
                shape
                    .fill(IslandDesignTokens.cardFill)
                    .overlay {
                        Image(systemName: placeholderSymbol)
                            .font(.system(size: size * 0.30, weight: .semibold))
                            .foregroundStyle(IslandDesignTokens.tertiaryText)
                    }
            } else {
                shape
                    .fill(
                        LinearGradient(
                            colors: [track.accent.color, track.accent.color.opacity(0.55)],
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
            if isExpanded {
                shape.strokeBorder(IslandDesignTokens.hairline, lineWidth: IslandDesignTokens.hairlineWidth)
            } else {
                // Dual-layer rim: inner dark hairline prevents bright white covers from bleeding,
                // while directional specular stroke defines dark covers against pure black.
                shape
                    .strokeBorder(Color.black.opacity(0.28), lineWidth: 0.5)
                    .overlay(
                        shape.strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.16),
                                    Color.white.opacity(0.10),
                                    Color.white.opacity(0.06)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.55
                        )
                    )
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if showsSourceIcon,
               let sourceIcon = MediaSourceIconResolver.icon(for: sourceTrack ?? track) {
                let badgeSize: CGFloat = isExpanded ? 27 : 18
                let badgeShape = RoundedRectangle(cornerRadius: isExpanded ? 7 : 5, style: .continuous)

                Image(nsImage: sourceIcon)
                    .resizable()
                    .interpolation(.high)
                    .foregroundStyle(IslandDesignTokens.primaryText)
                    .aspectRatio(contentMode: .fill)
                    .padding(isExpanded ? 2 : 1.5)
                    .frame(width: badgeSize, height: badgeSize)
                    .background(badgeShape.fill(Color.black))
                    .clipShape(badgeShape)
                    .overlay {
                        badgeShape.strokeBorder(Color.white.opacity(0.28), lineWidth: isExpanded ? 1 : IslandDesignTokens.hairlineWidth)
                    }
                    .offset(x: isExpanded ? 5 : 4, y: isExpanded ? 5 : 4)
                    .accessibilityHidden(true)
            }
        }
    }
}

struct TrackTransitionAppearance {
    let opacity: CGFloat
    let blurRadius: CGFloat
    let scale: CGFloat
}

enum TrackTransitionMode {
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
@Observable
final class TrackVisualTransitionState {
    private(set) var displayedTrack: NowPlayingTrack?
    private(set) var outgoingTrack: NowPlayingTrack?
    private(set) var progress: CGFloat = 1

    @ObservationIgnored private var pendingTrack: NowPlayingTrack?
    @ObservationIgnored private var isTransitioning = false
    @ObservationIgnored private var completionGeneration = 0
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

func trackTransitionClamp(_ value: CGFloat) -> CGFloat {
    min(max(value, 0), 1)
}

func trackTransitionSmoothStep(_ value: CGFloat) -> CGFloat {
    let x = trackTransitionClamp(value)
    return x * x * (3 - 2 * x)
}

struct MediaView: View {
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    let model: AppState
    private let media: NowPlayingService
    private let settings: AppSettings
    @State private var trackTransition = TrackVisualTransitionState()
    @State private var artworkTransition = TrackVisualTransitionState(mode: .artwork)
    @State private var metadataTrack: NowPlayingTrack?
    @State private var metadataTarget: NowPlayingTrack?
    @State private var metadataOpacity: CGFloat = 1
    @State private var metadataBlur: CGFloat = 0
    @State private var metadataOffset: CGFloat = 0
    @State private var metadataGeneration = 0
    @State private var styleLabelGeneration = 0
    @State private var showsStyleLabel = false
    @State private var transportResponse: CGFloat = 0
    @State private var transportResponseGeneration = 0

    init(model: AppState) {
        self.model = model
        media = model.nowPlaying
        settings = model.settings
    }

    var body: some View {
        let transitionAllowed = !settings.reduceMotion
            && !systemReduceMotion
            && model.presentation == .expanded && model.activeTab == .media && !model.hardware.showsAudioDevices

        GeometryReader { proxy in
            ZStack(alignment: .topTrailing) {
                AudioOutputDeviceList(hardware: model.hardware)
                    .islandCard(fill: .black.opacity(0.42))
                    .environment(\.outputDeviceSurface, true)
                    .environment(\.outputDeviceReduceMotion, settings.reduceMotion)
                    .frame(maxWidth: .infinity)
                    .scaleEffect(model.hardware.showsAudioDevices ? 1 : 0.88, anchor: UnitPoint(
                        x: 1 - 15 / max(1, proxy.size.width),
                        y: (Self.artworkSize - 15) / max(1, proxy.size.height)))
                    .modifier(RetainedIslandContent(visible: model.hardware.showsAudioDevices,
                        interactive: mediaTabActive && model.hardware.showsAudioDevices,
                        animation: deviceAnimation))
                Group {
                    if let track = trackTransition.displayedTrack ?? media.track {
                        player(track)
                    } else {
                        emptyState
                    }
                }
                .modifier(RetainedIslandContent(visible: !model.hardware.showsAudioDevices,
                    interactive: mediaTabActive && !model.hardware.showsAudioDevices,
                    animation: deviceAnimation))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
        .animation(settings.reduceMotion || systemReduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.86), value: model.hardware.showsAudioDevices)
        .padding(.horizontal, IslandDesignTokens.horizontalInset)
        .padding(.top, IslandDesignTokens.bodyTopInset)
        .padding(.bottom, IslandDesignTokens.contentInset)
        .onChange(of: media.trackRevision, initial: true) { _, _ in
            let track = media.track
            trackTransition.receive(
                track,
                animated: transitionAllowed,
                duration: 0.20
            )
            artworkTransition.receive(
                track,
                animated: transitionAllowed,
                duration: 0.8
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
                duration: 0.8
            )
            receiveMetadata(media.track, animated: false)
        }
        .onChange(of: media.transportRevision) {
            animateTransportResponse(animated: transitionAllowed)
        }
    }

    private var mediaTabActive: Bool {
        model.presentation.usesExpandedLayout && model.activeTab == .media
    }

    private var deviceAnimation: Animation {
        settings.reduceMotion || systemReduceMotion ? .linear(duration: 0) : .spring(response: 0.24, dampingFraction: 0.86)
    }

    private static let artworkSize: CGFloat = 96

    private func player(_ track: NowPlayingTrack) -> some View {
        let controlAccent = interpolatedArtworkAccent(fallback: track)
        let controlsMatchCurrentTrack = media.controlsMatch(track)
        return VStack(spacing: 0) {
            HStack(alignment: .top, spacing: IslandDesignTokens.contentInset) {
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
                .buttonStyle(IslandInteractionButtonStyle())
                .help("\(track.sourceName) 열기")
                .accessibilityLabel("\(track.sourceName) 열기")
                .frame(width: Self.artworkSize, height: Self.artworkSize)
                .background {
                    MediaBassPulse(track: track, color: controlAccent.color, reduceMotion: settings.reduceMotion)
                        .allowsHitTesting(false)
                }
                .scaleEffect(1 - 0.022 * transportResponse)
                .blur(radius: 0.65 * transportResponse)

                VStack(alignment: .leading, spacing: 0) {
                    expandedMetadata(metadataTrack ?? track)
                        .padding(.trailing, 172)
                        .blur(radius: metadataBlur)
                        .opacity(metadataOpacity)
                        .offset(y: metadataOffset)

                    Spacer(minLength: 0)

                    HStack(spacing: 12) {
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
                            size: 38,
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
                        Spacer(minLength: 0)
                        MediaControlButton(symbol: model.hardware.audioState.transportKind.symbol,
                            label: "출력 장치: \(model.hardware.audioState.deviceName)", size: 30) {
                            model.hardware.showsAudioDevices = true
                        }
                    }
                    .islandControlGroup(spacing: 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .frame(height: Self.artworkSize)
                .overlay(alignment: .topTrailing) {
                    visualization(track, accent: controlAccent.color)
                }

            }

            Spacer(minLength: 0)

            MediaProgressView(
                track: track,
                tint: controlAccent.color,
                isInteractive: controlsMatchCurrentTrack,
                reduceMotion: settings.reduceMotion || systemReduceMotion,
                onInteractionChanged: model.setMediaInteractionActive,
                onSeek: media.seek
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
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
            size: Self.artworkSize,
            cornerRadius: IslandDesignTokens.cardRadius
        )
            .scaleEffect(appearance.scale)
            .blur(radius: appearance.blurRadius)
            .opacity(appearance.opacity)
    }

    private func visualization(_ track: NowPlayingTrack, accent: Color) -> some View {
        Button {
            settings.visualizationStyle = settings.visualizationStyle.next
            styleLabelGeneration += 1
            let generation = styleLabelGeneration
            showsStyleLabel = true
            runAfter(1) { if generation == styleLabelGeneration { showsStyleLabel = false } }
        } label: {
            AudioWaveformView(
                isPlaying: track.isPlaying && media.isPlaying,
                isVisible: mediaTabActive && !model.hardware.showsAudioDevices,
                barCount: 14, tint: accent, glowRadius: 2,
                reduceMotion: settings.reduceMotion, style: settings.visualizationStyle,
                trackSeed: SyntheticBands.seed(track.transitionIdentifier),
                bundleID: track.bundleIdentifier, reactsToAudio: settings.reactsToAudio,
                palette: NotchOklabPaletteCache.shared.palette(
                    for: track.artworkIdentifier ?? track.transitionIdentifier,
                    accent: track.accent, artwork: track.artwork
                ),
                moodHint: TrackMoodHint(track: track, palette: NotchOklabPaletteCache.shared.palette(
                    for: track.artworkIdentifier ?? track.transitionIdentifier,
                    accent: track.accent, artwork: track.artwork))
            )
            .frame(width: 160, height: 40)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) {
                if showsStyleLabel {
                    Text(settings.visualizationStyle.title)
                        .font(.system(size: 10)).fixedSize()
                        .padding(4).background(.black.opacity(0.75), in: Capsule())
                        .allowsHitTesting(false)
                }
            }
        }
        .buttonStyle(IslandInteractionButtonStyle())
        .accessibilityLabel("음향 그래프")
        .accessibilityValue(settings.visualizationStyle.title)
        .accessibilityHint("클릭하거나 스페이스 키를 눌러 스타일 변경")
        .help("음향 그래프 스타일 변경: \(settings.visualizationStyle.title)")
    }

    private func expandedMetadata(_ track: NowPlayingTrack) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text(track.title)
                    .font(.system(size: IslandDesignTokens.titleSize, weight: .semibold))
                    .foregroundStyle(IslandDesignTokens.primaryText)
                    .lineLimit(1)
            }

            Text(track.artist.isEmpty ? track.sourceName : track.artist)
                .font(.system(size: IslandDesignTokens.bodySize, weight: .medium))
                .foregroundStyle(IslandDesignTokens.secondaryText)
                .lineLimit(1)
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
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "music.note")
                    .font(.system(size: IslandDesignTokens.bodySize, weight: .semibold))
                    .foregroundStyle(IslandDesignTokens.secondaryText)
                    .frame(width: 32, height: 32)
                    .islandCard(radius: IslandDesignTokens.innerRadius)

                Text("재생 중인 미디어 없음")
                    .font(.system(size: IslandDesignTokens.bodySize, weight: .semibold))
                    .foregroundStyle(IslandDesignTokens.primaryText)
            }

            HStack(spacing: IslandDesignTokens.spacing) {
                quickLaunchAppButton(
                    title: "Apple Music",
                    bundleIdentifier: "com.apple.Music",
                    fallbackURL: URL(string: "music://")
                )
                quickLaunchAppButton(
                    title: "Spotify",
                    bundleIdentifier: "com.spotify.client",
                    fallbackURL: URL(string: "https://open.spotify.com")
                )
                quickLaunchAppButton(
                    title: "YouTube Music",
                    bundleIdentifier: nil,
                    fallbackURL: URL(string: "https://music.youtube.com")
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func quickLaunchAppButton(
        title: String,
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
            Text(title)
                .font(.system(size: IslandDesignTokens.labelSize, weight: .medium))
                .foregroundStyle(IslandDesignTokens.primaryText)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(height: 26)
                .islandControlGlass(Capsule())
        }
        .buttonStyle(IslandInteractionButtonStyle())
    }
}

struct MediaControlButton: View {
    let symbol: String
    let label: String
    let size: CGFloat
    var prominent = false
    var isEnabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: prominent ? 15 : IslandDesignTokens.labelSize, weight: .semibold))
                .frame(width: size, height: size)
                .foregroundStyle(controlForeground(prominent: prominent))
                .islandControlGlass(Circle(), fill: prominent ? IslandDesignTokens.primaryText : IslandDesignTokens.controlFill)
                .contentShape(Circle())
        }
        .buttonStyle(IslandInteractionButtonStyle())
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.38)
        .qaControl(symbol == "forward.fill" ? "media-next" : (symbol == "play.fill" || symbol == "pause.fill") ? "media-play" : label.hasPrefix("출력 장치:") ? "media-devices" : "media-previous")
        .accessibilityLabel(label)
    }
}

struct MediaCoverButtonStyle: ButtonStyle {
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

struct MediaPressButtonStyle: ButtonStyle {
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

struct MediaProgressView: View {
    @Environment(\.islandTabActive) private var tabActive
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

        TimelineView(.animation(minimumInterval: track.isPlaying ? 0.5 : 60, paused: !tabActive)) { timeline in
            let elapsed = track.elapsed(at: timeline.date)
            let progress = track.duration > 0 ? min(max(elapsed / track.duration, 0), 1) : 0
            let interactionFraction = dragFraction ?? hoverFraction
            let displayedProgress = dragFraction ?? pendingSeekFraction ?? progress
            let isActive = canSeek && (isHovering || dragFraction != nil)

            let barHeight: CGFloat = isActive ? 5 : 3
            VStack(spacing: 2) {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(IslandDesignTokens.inactiveTrack)
                            .frame(height: barHeight)
                        Capsule()
                            .fill(tint)
                            .frame(width: max(barHeight, proxy.size.width * displayedProgress))
                            .frame(height: barHeight)

                        Circle()
                            .fill(IslandDesignTokens.primaryText)
                            .frame(width: 9, height: 9)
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
                    Spacer()
                    Text(track.duration > 0 ? "-\(remainingSeconds.clockText)" : "LIVE")
                }
                .foregroundStyle(IslandDesignTokens.secondaryText)
                .font(.system(size: IslandDesignTokens.captionSize, weight: .medium))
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
