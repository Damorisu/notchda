import AppKit
import CryptoKit
import Foundation
import Observation
import os

extension SelfCheck {
    static func checkPresentationStabilization(failures: inout [String]) {
        guard let old = NowPlayingService.track(from: [
            "title": "Old",
            "artist": "Old Artist",
            "contentItemIdentifier": "old",
            "artworkData": "YWJj",
            "playing": true
        ]),
        let titleFragment = NowPlayingService.track(from: [
            "title": "New",
            "artist": "Old Artist",
            "contentItemIdentifier": "new",
            "artworkData": "YWJj",
            "playing": true
        ]),
        let artistFragment = NowPlayingService.track(from: [
            "title": "New",
            "artist": "New Artist",
            "contentItemIdentifier": "new",
            "artworkData": "YWJj",
            "playing": true
        ]),
        let complete = NowPlayingService.track(from: [
            "title": "New",
            "artist": "New Artist",
            "contentItemIdentifier": "new",
            "artworkData": "ZGVm",
            "playing": true
        ])
        else {
            failures.append("presentation stabilization setup")
            return
        }

        let coordinator = MediaPresentationCoordinator(
            quietInterval: 0.02,
            maximumInterval: 0.08
        )
        coordinator.reset(to: old)
        var revisions: [String] = []
        coordinator.onCommit = { track in
            if let track { revisions.append(track.transitionIdentifier) }
        }
        coordinator.receive(titleFragment)
        coordinator.receive(artistFragment)
        coordinator.receive(complete)

        let deadline = Date().addingTimeInterval(0.12)
        while Date() < deadline {
            _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.005))
        }
        expect(
            revisions == [complete.transitionIdentifier],
            "fragmented media metadata commits once",
            failures: &failures
        )

        let returnCoordinator = MediaPresentationCoordinator(
            quietInterval: 0.02,
            maximumInterval: 0.08
        )
        returnCoordinator.reset(to: old)
        var returnedRevisions: [String] = []
        returnCoordinator.onCommit = { track in
            if let track { returnedRevisions.append(track.transitionIdentifier) }
        }
        returnCoordinator.receive(titleFragment)
        returnCoordinator.receive(old)
        let returnDeadline = Date().addingTimeInterval(0.12)
        while Date() < returnDeadline {
            _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.005))
        }
        expect(
            returnedRevisions.last == old.transitionIdentifier
                && !returnedRevisions.contains(titleFragment.transitionIdentifier),
            "next then previous cancels pending presentation",
            failures: &failures
        )

        if let delayedArtwork = NowPlayingService.track(
            from: [
                "title": "Delayed Artwork",
                "contentItemIdentifier": "delayed-artwork",
                "playing": true
            ],
            reusingArtworkFrom: old
        ) {
            let fastCoordinator = MediaPresentationCoordinator(
                quietInterval: 0.015,
                maximumInterval: 0.12,
                absenceInterval: 0.06
            )
            fastCoordinator.reset(to: old)
            var fastCommit: NowPlayingTrack?
            fastCoordinator.onCommit = { fastCommit = $0 }
            fastCoordinator.receive(delayedArtwork)
            let fastDeadline = Date().addingTimeInterval(0.045)
            while Date() < fastDeadline {
                _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.003))
            }
            expect(
                fastCommit?.logicalIdentifier == delayedArtwork.logicalIdentifier,
                "metadata does not wait for delayed artwork",
                failures: &failures
            )
        } else {
            failures.append("delayed artwork presentation setup")
        }

        if let rapidMiddle = NowPlayingService.track(from: [
            "title": "Rapid Middle",
            "contentItemIdentifier": "rapid-middle"
        ]),
        let rapidLatest = NowPlayingService.track(from: [
            "title": "Rapid Latest",
            "contentItemIdentifier": "rapid-latest"
        ]) {
            let rapidCoordinator = MediaPresentationCoordinator(
                quietInterval: 0.02,
                maximumInterval: 0.08,
                absenceInterval: 0.06
            )
            rapidCoordinator.reset(to: old)
            var rapidTitles: [String] = []
            rapidCoordinator.onCommit = { track in
                if let track { rapidTitles.append(track.title) }
            }
            rapidCoordinator.receive(rapidMiddle)
            rapidCoordinator.receive(rapidLatest)
            let rapidDeadline = Date().addingTimeInterval(0.07)
            while Date() < rapidDeadline {
                _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.003))
            }
            expect(
                rapidTitles == [rapidLatest.title],
                "rapid media changes commit latest track only",
                failures: &failures
            )
        } else {
            failures.append("rapid media transition setup")
        }

        let absenceCoordinator = MediaPresentationCoordinator(
            quietInterval: 0.01,
            maximumInterval: 0.03,
            absenceInterval: 0.06
        )
        absenceCoordinator.reset(to: old)
        var absenceCommitted = false
        absenceCoordinator.onCommit = { track in
            if track == nil { absenceCommitted = true }
        }
        absenceCoordinator.receive(nil)
        let recoveryDeadline = Date().addingTimeInterval(0.02)
        while Date() < recoveryDeadline {
            _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.003))
        }
        absenceCoordinator.receive(old)
        let settledRecoveryDeadline = Date().addingTimeInterval(0.08)
        while Date() < settledRecoveryDeadline {
            _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.003))
        }
        expect(
            !absenceCommitted && absenceCoordinator.committedTrack?.logicalIdentifier == old.logicalIdentifier,
            "transient empty media session does not clear pixels",
            failures: &failures
        )
    }

}
