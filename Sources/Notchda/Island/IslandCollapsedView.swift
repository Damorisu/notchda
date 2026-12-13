import AppKit
import SwiftUI

struct CollapsedView: View {
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    let geometry: NotchGeometry
    let media: NowPlayingService
    let timer: TimerService
    let activity: CollapsedNotchActivity
    let mediaRevealProgress: CGFloat
    let shellExpansion: CGFloat
    let settings: AppSettings
    @State private var trackTransition = TrackVisualTransitionState()
    @State private var artworkTransition = TrackVisualTransitionState(mode: .artwork)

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
                .onChange(of: media.compactTrackRevision, initial: true) { _, _ in
                    let track = media.compactTrack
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
                    glowRadius: 2.6,
                    reduceMotion: settings.reduceMotion,
                    style: settings.visualizationStyle,
                    trackSeed: SyntheticBands.seed(track.transitionIdentifier),
                    moodHint: TrackMoodHint(track: track)
                )
                    .frame(width: 30, height: 17)
            }
            .padding(.horizontal, 7)
        } else {
            HStack(spacing: 8) {
                Image(nsImage: NotchdaMark.image())
                    .renderingMode(.template)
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
        let offset = wingCenterOffset(for: activity.singleSideWingWidth)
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
        let offset = wingCenterOffset(for: activity.singleSideWingWidth)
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
                .frame(width: max(24, activity.singleSideWingWidth - 10))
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
        let wingCenterOffset = wingCenterOffset(for: activity.singleSideWingWidth)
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
        let graphFrame = geometry.compactGraphFrame(panelWidth: proxySize.width,
            wingWidth: activity.singleSideWingWidth, revealProgress: revealProgress)
        let revealScale = 0.90 + 0.10 * revealProgress
        let isVisible = revealProgress > 0.05 && shellExpansion < 0.20 && appearance.opacity > 0.05

        return AudioWaveformView(
            isPlaying: track.isPlaying,
            isVisible: isVisible,
            barCount: 5,
            tint: tint,
            glowRadius: 2.4,
            reduceMotion: settings.reduceMotion,
            style: settings.visualizationStyle,
            trackSeed: SyntheticBands.seed(track.transitionIdentifier),
            bundleID: track.bundleIdentifier,
            reactsToAudio: false,
            moodHint: TrackMoodHint(track: track)
        )
        .frame(width: graphFrame.width, height: graphFrame.height)
        .scaleEffect(revealScale * appearance.scale)
        .position(
            x: graphFrame.midX,
            y: graphFrame.midY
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
