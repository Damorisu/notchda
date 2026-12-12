import Foundation

/// Coalesces the fragmented title/artist/artwork notifications emitted by
/// browser players into one presentation snapshot. Transport state remains
/// immediate in NowPlayingService; only pixels wait for the quiet window.
final class MediaPresentationCoordinator {
    let quietInterval: TimeInterval
    let maximumInterval: TimeInterval
    let absenceInterval: TimeInterval
    var onCommit: ((NowPlayingTrack?) -> Void)?

    private(set) var committedTrack: NowPlayingTrack?
    private var candidateTrack: NowPlayingTrack?
    private var hasCandidate = false
    private var quietTask: Task<Void, Never>?
    private var maximumTask: Task<Void, Never>?
    private var absenceTask: Task<Void, Never>?

    private var transportDeadline: Date?
    private var playbackTask: Task<Void, Never>?

    /// Keep the current cover, palette and compact wings during skip feedback.
    func beginTransportTransition() {
        transportDeadline = Date().addingTimeInterval(absenceInterval)
    }

    init(
        quietInterval: TimeInterval = 0.035,
        maximumInterval: TimeInterval = 0.095,
        absenceInterval: TimeInterval = 1.5
    ) {
        self.quietInterval = quietInterval
        self.maximumInterval = max(maximumInterval, quietInterval)
        self.absenceInterval = max(absenceInterval, quietInterval)
    }

    func receive(_ incomingTrack: NowPlayingTrack?) {
        // Browser players briefly publish an empty session while skipping,
        // switching renderer processes, or handling repeated transport input.
        // Keep the last coherent pixels during that gap, but let the service
        // clear its raw identity immediately so stale controls are disabled.
        guard let incomingTrack else {
            receiveAbsence()
            return
        }
        absenceTask?.cancel()
        absenceTask = nil
        playbackTask?.cancel()
        playbackTask = nil
        if let deadline = transportDeadline,
           incomingTrack.logicalIdentifier == committedTrack?.logicalIdentifier,
           !incomingTrack.isPlaying, incomingTrack.playbackRate <= 0,
           deadline.timeIntervalSinceNow > 0 {
            cancelPending()
            playbackTask = runAfter(deadline.timeIntervalSinceNow) { [weak self] in
                self?.transportDeadline = nil
                self?.receive(incomingTrack)
            }
            return
        }
        if incomingTrack.logicalIdentifier != committedTrack?.logicalIdentifier {
            transportDeadline = nil
        }

        if sameVisualSnapshot(incomingTrack, committedTrack), !hasCandidate {
            commitImmediately(incomingTrack)
            return
        }

        if hasCandidate {
            if sameVisualSnapshot(incomingTrack, candidateTrack) {
                // Elapsed time, playback and feedback changes update the
                // candidate without extending the visual settling window.
                candidateTrack = incomingTrack
                return
            }

            // The stream returned to the currently displayed item (for
            // example next then previous inside the quiet window). Latest
            // authoritative input wins and the candidate must not leak later.
            if sameVisualSnapshot(incomingTrack, committedTrack) {
                cancelPending()
                commitImmediately(incomingTrack)
                return
            }
        }

        let candidateItemChanged = itemIdentifier(candidateTrack)
            != itemIdentifier(incomingTrack)
        candidateTrack = incomingTrack
        hasCandidate = true
        scheduleQuietCommit()

        if maximumTask == nil || candidateItemChanged {
            scheduleMaximumCommit()
        }
    }

    func reset(to track: NowPlayingTrack?) {
        transportDeadline = nil
        cancelPending()
        committedTrack = track
        onCommit?(track)
    }

    private func scheduleQuietCommit() {
        quietTask?.cancel()
        quietTask = runAfter(quietInterval) { [weak self] in self?.commitCandidate() }
    }

    private func scheduleMaximumCommit() {
        maximumTask?.cancel()
        maximumTask = runAfter(maximumInterval) { [weak self] in self?.commitCandidate() }
    }

    private func receiveAbsence() {
        // Repeated empty stream snapshots describe the same absence. Do not
        // keep pushing the deadline forward forever when playback really ends.
        if hasCandidate, candidateTrack == nil, absenceTask != nil { return }

        guard committedTrack != nil || hasCandidate else {
            commitImmediately(nil)
            return
        }

        cancelPending()
        candidateTrack = nil
        hasCandidate = true
        absenceTask = runAfter(absenceInterval) { [weak self] in
            guard let self, self.hasCandidate, self.candidateTrack == nil else { return }
            self.cancelPending()
            self.committedTrack = nil
            self.onCommit?(nil)
        }
    }

    private func commitCandidate() {
        guard hasCandidate else { return }
        let track = candidateTrack
        cancelPending()
        committedTrack = track
        onCommit?(track)
    }

    private func commitImmediately(_ track: NowPlayingTrack?) {
        committedTrack = track
        onCommit?(track)
    }

    private func cancelPending() {
        playbackTask?.cancel()
        playbackTask = nil
        quietTask?.cancel()
        maximumTask?.cancel()
        absenceTask?.cancel()
        quietTask = nil
        maximumTask = nil
        absenceTask = nil
        candidateTrack = nil
        hasCandidate = false
    }

    private func sameVisualSnapshot(
        _ lhs: NowPlayingTrack?,
        _ rhs: NowPlayingTrack?
    ) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil):
            true
        case let (lhs?, rhs?):
            lhs.transitionIdentifier == rhs.transitionIdentifier
                && lhs.contentKind == rhs.contentKind
        default:
            false
        }
    }

    private func itemIdentifier(_ track: NowPlayingTrack?) -> String? {
        track?.logicalIdentifier
    }
}
