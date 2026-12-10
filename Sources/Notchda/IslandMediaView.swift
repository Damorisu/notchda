import AppKit
import Combine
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
final class TrackVisualTransitionState: ObservableObject {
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

func trackTransitionClamp(_ value: CGFloat) -> CGFloat {
    min(max(value, 0), 1)
}

func trackTransitionSmoothStep(_ value: CGFloat) -> CGFloat {
    let x = trackTransitionClamp(value)
    return x * x * (3 - 2 * x)
}

/// Compact transport volume control used by the media tab.
struct CompactBarSlider: View {
    let value: Double
    let onChange: (Double) -> Void
    var onStep: ((Int) -> Void)?
    var onInteractionChanged: (Bool) -> Void = { _ in }
    @StateObject private var hardwareInput = ContinuousControlInput()
    @State private var isDragging = false

    var body: some View {
        GeometryReader { proxy in
            let clamped = min(max(value, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12)).frame(height: 5)
                Capsule().fill(Color.white.opacity(0.88))
                    .frame(width: max(4, proxy.size.width * clamped), height: 5)
            }
            .frame(maxHeight: .infinity, alignment: .center)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        guard proxy.size.width > 0 else { return }
                        setDragging(true)
                        let fraction = Double(min(max(gesture.location.x / proxy.size.width, 0), 1))
                        hardwareInput.submit(fraction, write: onChange)
                    }
                    .onEnded { _ in
                        hardwareInput.finish()
                        setDragging(false)
                    }
            )
            .background {
                ScrollWheelStepView { steps in
                    if let onStep {
                        onStep(steps)
                    } else {
                        onChange(HardwareLevelPolicy.adjustedValue(from: value, direction: steps))
                    }
                }
            }
        }
        .frame(height: 16)
        .onDisappear {
            hardwareInput.finish()
            setDragging(false)
        }
    }

    private func setDragging(_ dragging: Bool) {
        guard isDragging != dragging else { return }
        isDragging = dragging
        onInteractionChanged(dragging)
    }
}

struct MediaHeaderVolumePillView: View {
    @ObservedObject var hardware: HardwareControlService
    let tint: Color
    let onInteractionChanged: (Bool) -> Void

    var body: some View {
        let state = hardware.audioOutput
        HStack(spacing: 5.5) {
            Button {
                hardware.toggleAudioMute()
            } label: {
                Image(systemName: state.speakerSymbol)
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
                    onStep: hardware.stepAudioVolume,
                    onInteractionChanged: onInteractionChanged
                )
                .frame(width: 54, height: 14)
                .accessibilityLabel("음량")
                .accessibilityValue(state.isMuted ? "음소거" : state.formattedPercent)
                .help("\(state.statusText) · 드래그로 연속 음량 조절")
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
}

struct MediaView: View {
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
        // Music keeps the three essential transport controls; long-form
        // audio and video add 15-second skips.
        let showsSecondSkips = track.contentKind != .music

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
            .pointingHandCursor()
            .help("\(track.sourceName) 열기")
            .accessibilityLabel("\(track.sourceName) 열기")
            .frame(width: 116, height: 116)
            .scaleEffect(1 - 0.022 * transportResponse)
            .blur(radius: 0.65 * transportResponse)

            VStack(alignment: .leading, spacing: 5) {
                expandedMetadata(metadataTrack ?? track)
                    .blur(radius: metadataBlur)
                    .opacity(metadataOpacity)
                    .offset(y: metadataOffset)
                    .frame(maxWidth: .infinity, minHeight: 36, alignment: .topLeading)

                HStack(spacing: 0) {
                    HStack(spacing: 10) {
                        if showsSecondSkips {
                            MediaControlButton(
                                symbol: "gobackward.15",
                                label: "15초 뒤로",
                                size: 27,
                                isEnabled: canSkipSeconds,
                                action: { media.skipBackward(15) }
                            )
                        }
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
                        if showsSecondSkips {
                            MediaControlButton(
                                symbol: "goforward.15",
                                label: "15초 앞으로",
                                size: 27,
                                isEnabled: canSkipSeconds,
                                action: { media.skipForward(15) }
                            )
                        }
                    }

                }
                .frame(maxWidth: .infinity)
                .frame(height: 42)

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

    private func expandedMetadata(_ track: NowPlayingTrack) -> some View {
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
    }

    private func subtitleText(for track: NowPlayingTrack) -> String {
        let trimmedAlbum = track.album.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedAlbum.isEmpty,
           trimmedAlbum.count <= 14,
           trimmedAlbum.caseInsensitiveCompare(track.title) != .orderedSame,
           trimmedAlbum.caseInsensitiveCompare(track.artist) != .orderedSame {
            return "\(track.artist) · \(trimmedAlbum)"
        }
        // The source app already sits in the header pill.
        return track.artist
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

                Text("재생 중인 미디어 없음")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.88))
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
                    Spacer()
                    Text(track.duration > 0 ? "-\(remainingSeconds.clockText)" : "LIVE")
                }
                .foregroundStyle(.white.opacity(0.62))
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
