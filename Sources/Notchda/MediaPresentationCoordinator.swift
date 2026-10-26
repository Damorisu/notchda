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
    private var quietWorkItem: DispatchWorkItem?
    private var maximumWorkItem: DispatchWorkItem?
    private var absenceWorkItem: DispatchWorkItem?

    init(
        quietInterval: TimeInterval = 0.035,
        maximumInterval: TimeInterval = 0.095,
        absenceInterval: TimeInterval = 0.72
    ) {
        self.quietInterval = quietInterval
        self.maximumInterval = max(maximumInterval, quietInterval)
        self.absenceInterval = max(absenceInterval, quietInterval)
    }

    deinit {
        quietWorkItem?.cancel()
        maximumWorkItem?.cancel()
        absenceWorkItem?.cancel()
    }

    func receive(_ incomingTrack: NowPlayingTrack?) {
        precondition(Thread.isMainThread)

        // Browser players briefly publish an empty session while skipping,
        // switching renderer processes, or handling repeated transport input.
        // Keep the last coherent pixels during that gap, but let the service
        // clear its raw identity immediately so stale controls are disabled.
        guard let incomingTrack else {
            receiveAbsence()
            return
        }
        absenceWorkItem?.cancel()
        absenceWorkItem = nil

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

        if maximumWorkItem == nil || candidateItemChanged {
            scheduleMaximumCommit()
        }
    }

    func reset(to track: NowPlayingTrack?) {
        precondition(Thread.isMainThread)
        cancelPending()
        committedTrack = track
        onCommit?(track)
    }

    private func scheduleQuietCommit() {
        quietWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.commitCandidate()
        }
        quietWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + quietInterval, execute: item)
    }

    private func scheduleMaximumCommit() {
        maximumWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.commitCandidate()
        }
        maximumWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + maximumInterval, execute: item)
    }

    private func receiveAbsence() {
        // Repeated empty stream snapshots describe the same absence. Do not
        // keep pushing the deadline forward forever when playback really ends.
        if hasCandidate, candidateTrack == nil, absenceWorkItem != nil { return }

        guard committedTrack != nil || hasCandidate else {
            commitImmediately(nil)
            return
        }

        cancelPending()
        candidateTrack = nil
        hasCandidate = true
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.hasCandidate, self.candidateTrack == nil else { return }
            self.cancelPending()
            self.committedTrack = nil
            self.onCommit?(nil)
        }
        absenceWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + absenceInterval, execute: item)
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
        quietWorkItem?.cancel()
        maximumWorkItem?.cancel()
        absenceWorkItem?.cancel()
        quietWorkItem = nil
        maximumWorkItem = nil
        absenceWorkItem = nil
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
