import AppKit
import Observation
import CryptoKit
import Darwin
import Foundation
import os
import ImageIO
import SwiftUI

nonisolated enum NowPlayingAvailability: Equatable, Sendable {
    case starting
    case ready
    case unavailable(String)
}

@Observable
final class NowPlayingService {
    /// Set once the app has launched its GUI; decoding may then use AppKit.
    nonisolated static let isGUIProcess = OSAllocatedUnfairLock(initialState: false)

    private(set) var track: NowPlayingTrack? {
        didSet {
            trackRevision &+= 1
            updateCompactPresentation(for: track)
        }
    }
    private(set) var compactTrack: NowPlayingTrack? {
        didSet { compactTrackRevision &+= 1 }
    }
    /// Increments on every assignment of `track`; `NowPlayingTrack` is not Equatable.
    private(set) var trackRevision = 0
    /// Increments on every assignment of `compactTrack`.
    private(set) var compactTrackRevision = 0
    private(set) var showsCompactMusicOrnament = false
    private(set) var availability: NowPlayingAvailability = .starting
    private(set) var activeItemIdentifier: String?
    private(set) var transportRevision = 0

    @ObservationIgnored private var sourceOrnamentPolicies: [String: MediaSourceOrnamentPolicy] = [:]

    private enum RemoteCommand: Int {
        case play = 0
        case pause = 1
        case next = 4
        case previous = 5
    }

    nonisolated struct StreamEnvelope {
        let isDiff: Bool
        let payload: [String: Any]
    }

    private let resources: MediaRemoteResources?
    private let presentationCoordinator: MediaPresentationCoordinator
    // Transport must never wait behind slower work. Seek shares this serial
    // queue with next/previous so commands run in the order they were issued.
    private let transportQueue = DispatchQueue(
        label: "app.notchda.mediaremote.transport",
        qos: .userInteractive
    )
    @ObservationIgnored private var stream: MediaRemoteStream?
    @ObservationIgnored private var restartTask: Task<Void, Never>?
    @ObservationIgnored private var compactTrackClearTask: Task<Void, Never>?
    @ObservationIgnored private var artworkTask: Task<Void, Never>?
    @ObservationIgnored private var artworkRefreshTarget: String?
    @ObservationIgnored private var shouldRun = false
    @ObservationIgnored private var restartAttempt = 0
    @ObservationIgnored private var rawTrack: NowPlayingTrack?

    var isPlaying: Bool {
        (track?.isPlaying == true || (track?.playbackRate ?? 0) > 0)
            || (compactTrack?.isPlaying == true || (compactTrack?.playbackRate ?? 0) > 0)
            || (rawTrack?.isPlaying == true || (rawTrack?.playbackRate ?? 0) > 0)
    }

    init(
        resources: MediaRemoteResources? = MediaRemoteResources.locate(),
        autoStart: Bool = true,
        presentationCoordinator: MediaPresentationCoordinator = MediaPresentationCoordinator()
    ) {
        self.resources = resources
        self.presentationCoordinator = presentationCoordinator
        presentationCoordinator.onCommit = { [weak self] track in
            self?.track = track
        }
        if autoStart {
            DispatchQueue.main.async { [weak self] in self?.start() }
        }
    }

    deinit {
        restartTask?.cancel()
        compactTrackClearTask?.cancel()
        artworkTask?.cancel()
        stream?.stop()
    }

    func updateSourceOrnamentPolicies(_ policies: [String: MediaSourceOrnamentPolicy]) {
        guard sourceOrnamentPolicies != policies else { return }
        sourceOrnamentPolicies = policies
        updateCompactPresentation(for: track)
    }

    func applySnapshotForTesting(_ snapshot: NowPlayingTrack?) {
        rawTrack = snapshot
        activeItemIdentifier = snapshot?.logicalIdentifier
        track = snapshot
    }

    func skipBackward(_ seconds: TimeInterval = 15) {
        guard let currentTrack = track, currentTrack.duration > 0 else { return }
        let target = max(0, currentTrack.elapsed(at: Date()) - seconds)
        seek(to: target)
    }

    func skipForward(_ seconds: TimeInterval = 15) {
        guard let currentTrack = track, currentTrack.duration > 0 else { return }
        let target = min(currentTrack.duration, currentTrack.elapsed(at: Date()) + seconds)
        seek(to: target)
    }

    func ornamentPolicy(for track: NowPlayingTrack) -> MediaSourceOrnamentPolicy {
        sourceOrnamentPolicies[track.sourcePolicyKey] ?? .automatic
    }

    func shouldShowCompactMusicOrnament(for track: NowPlayingTrack?) -> Bool {
        guard let track, track.isPlaying else { return false }
        let policy = ornamentPolicy(for: track)
        return track.showsCompactMusicOrnament(policy: policy)
    }

    private func updateCompactPresentation(for track: NowPlayingTrack?) {
        compactTrackClearTask?.cancel()
        compactTrackClearTask = nil

        if let track, shouldShowCompactMusicOrnament(for: track) {
            // Strip any inherited cover from a previous non-matching item if needed
            compactTrack = track
            showsCompactMusicOrnament = true
            return
        }

        showsCompactMusicOrnament = false

        // When switching from a music track to a non-music item (or when the user
        // hides ornaments for the current source), drop compactTrack immediately so
        // the previous song's cover and classification never linger in the wings.
        if let track {
            let policyAllowsOrnament = ornamentPolicy(for: track).resolvesMusicOrnament(for: track.contentKind)
            if !policyAllowsOrnament {
                compactTrack = nil
                return
            }
        }

        // Retain an existing playing music card just long enough for the 0.30 s
        // centered wing collapse when pausing/stopping.
        guard compactTrack != nil else { return }
        if let track { compactTrack = track }
        compactTrackClearTask = runAfter(0.34) { [weak self] in
            self?.compactTrack = nil
            self?.compactTrackClearTask = nil
        }
    }

    func start() {
        shouldRun = true
        guard stream == nil else { return }
        launchStream()
    }

    func restart() {
        stopStream()
        shouldRun = true
        launchStream()
    }

    func stop() {
        shouldRun = false
        stopStream()
    }

    private func stopStream() {
        cancelArtworkRecovery()
        restartTask?.cancel()
        restartTask = nil
        stream?.stop()
        stream = nil
    }

    func setAnimationPreviewPlaying(_ playing: Bool) {
        if playing {
            setAnimationPreviewTrack(0)
        } else {
            rawTrack = nil
            activeItemIdentifier = nil
            presentationCoordinator.reset(to: nil)
        }
        availability = .ready
    }

    /// Deterministic, network-free tracks used by --animation-demo to inspect
    /// replacement motion and album-colour interpolation frame by frame.
    func setAnimationPreviewTrack(
        _ index: Int,
        artworkAvailable: Bool = true,
        contentKind: MediaContentKind = .music
    ) {
        let samples: [(String, String, MediaAccent, String, String)] = [
            (
                "Midnight Drive",
                "Luna Harbor",
                MediaAccent(red: 0.32, green: 0.54, blue: 0.96),
                MediaSourceIconResolver.youTubeMusicBundleIdentifier,
                "YouTube Music"
            ),
            (
                "Afterglow",
                "Paper Satellites",
                MediaAccent(red: 0.96, green: 0.42, blue: 0.22),
                "com.spotify.client",
                "Spotify"
            ),
            (
                "Glass Garden",
                "Mellow Current",
                MediaAccent(red: 0.30, green: 0.88, blue: 0.62),
                "com.apple.Music",
                "Apple Music"
            )
        ]
        let normalizedIndex = (index % samples.count + samples.count) % samples.count
        let sample = samples[normalizedIndex]
        let previewTrack = NowPlayingTrack(
            transitionIdentifier: [
                "notchda-animation-preview-\(normalizedIndex)",
                artworkAvailable ? "artwork" : "no-artwork",
                contentKind.rawValue
            ].joined(separator: "-"),
            logicalIdentifier: "notchda-animation-preview-\(normalizedIndex)",
            artworkIdentifier: artworkAvailable
                ? "notchda-animation-artwork-\(normalizedIndex)"
                : nil,
            title: sample.0,
            artist: sample.1,
            album: "UI Diagnostics",
            bundleIdentifier: sample.3,
            parentBundleIdentifier: "",
            sourceName: sample.4,
            contentKind: contentKind,
            rawMediaType: contentKind == .music ? "kMRMediaRemoteMediaTypeMusic" : "kMRMediaRemoteNowPlayingInfoTypeVideo",
            rawIsMusicApp: contentKind == .music,
            isPlaying: true,
            duration: 180,
            elapsedTime: 30 + TimeInterval(normalizedIndex * 24),
            timestamp: Date(),
            playbackRate: 1,
            artworkData: nil,
            artwork: artworkAvailable
                ? Self.previewArtwork(accent: sample.2, variant: normalizedIndex)
                : nil,
            artworkIsInherited: false,
            accent: sample.2
        )
        rawTrack = previewTrack
        activeItemIdentifier = previewTrack.logicalIdentifier
        presentationCoordinator.receive(previewTrack)
        availability = .ready
    }

    func setAnimationPreviewTransientAbsence() {
        rawTrack = nil
        activeItemIdentifier = nil
        presentationCoordinator.receive(nil)
    }

    private static func previewArtwork(accent: MediaAccent, variant: Int) -> NSImage {
        let size = NSSize(width: 160, height: 160)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor(calibratedWhite: 0.055, alpha: 1).setFill()
        NSBezierPath(rect: NSRect(origin: .zero, size: size)).fill()

        let colour = NSColor(
            calibratedRed: accent.red,
            green: accent.green,
            blue: accent.blue,
            alpha: 1
        )
        colour.setFill()
        let inset = CGFloat(24 + variant * 8)
        NSBezierPath(
            roundedRect: NSRect(x: inset, y: inset, width: 160 - inset * 2, height: 160 - inset * 2),
            xRadius: variant == 1 ? 18 : 48,
            yRadius: variant == 1 ? 18 : 48
        ).fill()

        NSColor.white.withAlphaComponent(0.82).setFill()
        let markSize = CGFloat(18 + variant * 4)
        NSBezierPath(
            ovalIn: NSRect(
                x: (160 - markSize) / 2,
                y: (160 - markSize) / 2,
                width: markSize,
                height: markSize
            )
        ).fill()
        image.unlockFocus()
        return image
    }

    func togglePlayPause() {
        guard let track = rawTrack else { return }
        let shouldPlay = !track.isPlaying
        let updated = track.settingPlayback(shouldPlay)
        rawTrack = updated
        presentationCoordinator.receive(updated)
        send(shouldPlay ? .play : .pause)
    }

    func previousTrack() {
        guard rawTrack != nil else { return }
        transportRevision &+= 1
        send(.previous)
    }

    func nextTrack() {
        guard rawTrack != nil else { return }
        transportRevision &+= 1
        send(.next)
    }

    func controlsMatch(_ displayedTrack: NowPlayingTrack) -> Bool {
        displayedTrack.logicalIdentifier == activeItemIdentifier
    }

    func seek(to seconds: TimeInterval) {
        guard let rawTrack else { return }
        let clamped = max(0, min(seconds, rawTrack.duration > 0 ? rawTrack.duration : seconds))
        let updated = NowPlayingTrack(
            transitionIdentifier: rawTrack.transitionIdentifier,
            logicalIdentifier: rawTrack.logicalIdentifier,
            artworkIdentifier: rawTrack.artworkIdentifier,
            title: rawTrack.title,
            artist: rawTrack.artist,
            album: rawTrack.album,
            bundleIdentifier: rawTrack.bundleIdentifier,
            parentBundleIdentifier: rawTrack.parentBundleIdentifier,
            sourceName: rawTrack.sourceName,
            contentKind: rawTrack.contentKind,
            rawMediaType: rawTrack.rawMediaType,
            rawIsMusicApp: rawTrack.rawIsMusicApp,
            supportsFastForward15Seconds: rawTrack.supportsFastForward15Seconds,
            supportsRewind15Seconds: rawTrack.supportsRewind15Seconds,
            isPlaying: rawTrack.isPlaying,
            duration: rawTrack.duration,
            elapsedTime: clamped,
            timestamp: Date(),
            playbackRate: rawTrack.playbackRate,
            artworkData: rawTrack.artworkData,
            artwork: rawTrack.artwork,
            artworkIsInherited: rawTrack.artworkIsInherited,
            accent: rawTrack.accent
        )
        self.rawTrack = updated
        presentationCoordinator.receive(updated)

        guard let resources else { return }
        let microseconds = Int64((clamped * 1_000_000).rounded())
        transportQueue.async {
            _ = MediaRemoteProcess.runBlocking(resources, ["seek", String(microseconds)])
        }
    }

    private func launchStream() {
        guard shouldRun else { return }
        guard let resources else {
            availability = .unavailable("Now Playing 구성 요소를 찾을 수 없어요")
            return
        }
        availability = .starting

        // Callbacks from a replaced stream are ignored by identity.
        let newStream = MediaRemoteStream(
            resources: resources,
            onTrack: { [weak self] source, track in
                guard let self, self.stream === source else { return }
                self.restartAttempt = 0
                self.availability = .ready
                self.receiveRawTrack(track)
            },
            onExit: { [weak self] source, status in
                guard let self, self.stream === source else { return }
                self.stream = nil
                guard self.shouldRun else { return }
                self.availability = .unavailable("Now Playing 연결이 종료됐어요 (코드 \(status))")
                self.scheduleRestart()
            }
        )
        do {
            try newStream.start()
            stream = newStream
        } catch {
            availability = .unavailable("Now Playing을 시작할 수 없어요")
            scheduleRestart()
        }
    }

    private func scheduleRestart() {
        guard shouldRun else { return }
        restartTask?.cancel()
        let delay = min(pow(2, Double(restartAttempt)), 15)
        restartAttempt = min(restartAttempt + 1, 4)
        restartTask = runAfter(delay) { [weak self] in
            guard let self, self.shouldRun, self.stream == nil else { return }
            self.launchStream()
        }
    }

    private func receiveRawTrack(_ incomingTrack: NowPlayingTrack?) {
        rawTrack = incomingTrack
        activeItemIdentifier = incomingTrack?.logicalIdentifier
        presentationCoordinator.receive(incomingTrack)
        updateArtworkRecovery(for: incomingTrack)
    }

    /// Some players publish a track before its artwork. Poll a one-shot
    /// snapshot with backoff until the cover arrives or the track changes.
    private func updateArtworkRecovery(for track: NowPlayingTrack?) {
        guard let track, track.artwork == nil || track.artworkIsInherited else {
            cancelArtworkRecovery()
            return
        }
        guard let resources, artworkRefreshTarget != track.logicalIdentifier else { return }

        cancelArtworkRecovery()
        let target = track.logicalIdentifier
        artworkRefreshTarget = target
        artworkTask = Task { [weak self] in
            for delay in [0.08, 0.18, 0.42, 0.90, 1.80] {
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled else { return }
                let outcome = await MediaRemoteProcess.run(resources, ["get", "--micros"])
                guard let self, !Task.isCancelled,
                      let current = self.rawTrack, current.logicalIdentifier == target
                else { return }
                if outcome.status == 0,
                   let refreshed = (try? Self.decodeSnapshotData(outcome.output)) ?? nil,
                   refreshed.logicalIdentifier == target,
                   refreshed.artwork != nil {
                    let enriched = current.settingArtwork(from: refreshed)
                    self.rawTrack = enriched
                    self.activeItemIdentifier = enriched.logicalIdentifier
                    self.presentationCoordinator.receive(enriched)
                    self.artworkTask = nil
                    return
                }
            }
            // Not marked exhausted: a later revision of the same item may
            // start a fresh bounded recovery when the player publishes artwork.
            self?.artworkRefreshTarget = nil
        }
    }

    private func cancelArtworkRecovery() {
        artworkTask?.cancel()
        artworkTask = nil
        artworkRefreshTarget = nil
    }

    private func send(_ command: RemoteCommand) {
        guard let resources else { return }
        transportQueue.async {
            _ = MediaRemoteProcess.runBlocking(resources, ["send", String(command.rawValue)])
        }
    }

}
