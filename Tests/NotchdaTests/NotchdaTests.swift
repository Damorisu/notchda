import AppKit
import Foundation
import XCTest
@testable import Notchda

final class NotchGeometryTests: XCTestCase {
    func testInfersPhysicalNotchFromAuxiliaryAreas() {
        let frame = NSRect(x: 0, y: 0, width: 1_512, height: 982)
        let left = NSRect(x: 0, y: 948, width: 660, height: 34)
        let right = NSRect(x: 852, y: 948, width: 660, height: 34)

        let geometry = NotchGeometry.calculate(
            screenFrame: frame,
            safeTop: 34,
            auxiliaryLeft: left,
            auxiliaryRight: right
        )

        XCTAssertTrue(geometry.hasPhysicalNotch)
        XCTAssertEqual(geometry.physicalNotchWidth, 192)
        XCTAssertEqual(geometry.physicalNotchHeight, 34)
        XCTAssertEqual(geometry.panelFrame(for: .collapsed).maxY, frame.maxY)
    }

    func testUsesFloatingPillWithoutNotch() {
        let frame = NSRect(x: 1_512, y: 0, width: 1_920, height: 1_080)
        let geometry = NotchGeometry.calculate(
            screenFrame: frame,
            safeTop: 0,
            auxiliaryLeft: nil,
            auxiliaryRight: nil
        )

        XCTAssertFalse(geometry.hasPhysicalNotch)
        XCTAssertEqual(geometry.size(for: .collapsed), NSSize(width: 176, height: 38))
        XCTAssertEqual(geometry.panelFrame(for: .collapsed).maxY, frame.maxY - 8)
    }

    func testRejectsSafeAreaWithoutMeaningfulGap() {
        let geometry = NotchGeometry.calculate(
            screenFrame: NSRect(x: 0, y: 0, width: 1_000, height: 700),
            safeTop: 30,
            auxiliaryLeft: NSRect(x: 0, y: 670, width: 490, height: 30),
            auxiliaryRight: NSRect(x: 510, y: 670, width: 490, height: 30)
        )
        XCTAssertFalse(geometry.hasPhysicalNotch)
    }

    func testUsesSixteenInchFallbackWhenAuxiliaryAreasTemporarilyDisappear() {
        let geometry = NotchGeometry.calculate(
            screenFrame: NSRect(x: 0, y: 0, width: 1_728, height: 1_117),
            safeTop: 32,
            auxiliaryLeft: nil,
            auxiliaryRight: nil
        )

        XCTAssertTrue(geometry.hasPhysicalNotch)
        XCTAssertEqual(geometry.physicalNotchWidth, 185)
        XCTAssertEqual(geometry.physicalNotchHeight, 32)
        XCTAssertEqual(geometry.size(for: .collapsed).width, 185)
        XCTAssertEqual(geometry.size(for: .collapsed, mediaActive: true).width, 255)
        let idleFrame = geometry.panelFrame(for: .collapsed)
        let playingFrame = geometry.panelFrame(for: .collapsed, mediaActive: true)
        XCTAssertEqual(idleFrame.midX, playingFrame.midX)
        XCTAssertEqual(idleFrame.minX - playingFrame.minX, 35)
        XCTAssertEqual(playingFrame.maxX - idleFrame.maxX, 35)
        XCTAssertEqual(geometry.contentTopInset(for: .expanded), 32)
    }

    func testUsesFourteenInchFallbackWhenAuxiliaryAreasTemporarilyDisappear() {
        let geometry = NotchGeometry.calculate(
            screenFrame: NSRect(x: 0, y: 0, width: 1_512, height: 982),
            safeTop: 34,
            auxiliaryLeft: nil,
            auxiliaryRight: nil
        )

        XCTAssertTrue(geometry.hasPhysicalNotch)
        XCTAssertEqual(geometry.physicalNotchWidth, 192)
        XCTAssertEqual(geometry.physicalNotchHeight, 34)
        XCTAssertEqual(geometry.size(for: .collapsed).width, 192)
    }
}

final class NowPlayingParsingTests: XCTestCase {
    func testParsesYouTubeMusicTrack() throws {
        let envelope: [String: Any] = [
            "type": "data",
            "diff": false,
            "payload": [
                "title": "Test Track",
                "artist": "Test Artist",
                "album": "Test Album",
                "bundleIdentifier": "com.google.Chrome.app.cinhimbnkkaeohfgghhklpknlkffjgod",
                "playing": true,
                "durationMicros": 180_000_000,
                "elapsedTimeMicros": 30_000_000,
                "timestampEpochMicros": 1_000_000,
                "playbackRate": 1
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: envelope)
        let track = try XCTUnwrap(NowPlayingService.decodeStreamLine(data))

        XCTAssertEqual(track.title, "Test Track")
        XCTAssertEqual(track.artist, "Test Artist")
        XCTAssertEqual(track.duration, 180)
        XCTAssertTrue(track.isPlaying)
        XCTAssertEqual(track.sourceName, "YouTube Music")
    }

    func testTreatsEmptyPayloadAsNoMedia() throws {
        let data = Data(#"{"type":"data","diff":false,"payload":{}}"#.utf8)
        XCTAssertNil(try NowPlayingService.decodeStreamLine(data))
        XCTAssertNil(try NowPlayingService.decodeSnapshotData(Data("null".utf8)))
    }

    func testDecodesOneShotArtworkRefreshSnapshot() throws {
        let data = try JSONSerialization.data(withJSONObject: [
            "title": "Recovered Cover",
            "artist": "Artist",
            "contentItemIdentifier": "recovered-item",
            "playing": true
        ])
        let track = try XCTUnwrap(NowPlayingService.decodeSnapshotData(data))
        XCTAssertEqual(track.title, "Recovered Cover")
        XCTAssertEqual(
            track.logicalIdentifier.split(separator: "\u{1E}").last.map(String.init),
            "Recovered Cover"
        )
    }

    func testRecognizesMediaSourceAcrossParentBundleIdentifiers() throws {
        let spotify = try XCTUnwrap(NowPlayingService.track(from: [
            "title": "Spotify Track",
            "bundleIdentifier": "opaque.player",
            "parentApplicationBundleIdentifier": "com.spotify.client",
            "playing": true
        ]))
        let appleMusic = try XCTUnwrap(NowPlayingService.track(from: [
            "title": "Apple Music Track",
            "bundleIdentifier": "opaque.player",
            "parentApplicationBundleIdentifier": "com.apple.Music",
            "playing": true
        ]))
        let genericMusicApp = try XCTUnwrap(NowPlayingService.track(from: [
            "title": "Generic Track",
            "bundleIdentifier": "com.amazon.music",
            "playing": true
        ]))

        XCTAssertEqual(spotify.sourceName, "Spotify")
        XCTAssertEqual(appleMusic.sourceName, "Apple Music")
        XCTAssertEqual(genericMusicApp.sourceName, "미디어 제어")
        XCTAssertEqual(
            MediaSourceIconResolver.preferredBundleIdentifiers(
                sourceName: spotify.sourceName,
                bundleIdentifier: spotify.bundleIdentifier,
                parentBundleIdentifier: spotify.parentBundleIdentifier
            ).first,
            "com.spotify.client"
        )
        XCTAssertEqual(
            MediaSourceIconResolver.preferredBundleIdentifiers(
                sourceName: appleMusic.sourceName,
                bundleIdentifier: appleMusic.bundleIdentifier,
                parentBundleIdentifier: appleMusic.parentBundleIdentifier
            ).first,
            "com.apple.Music"
        )
        XCTAssertNotNil(MediaSourceIconResolver.icon(for: genericMusicApp))
    }

    func testChromePWAAndParentUseOneLogicalMediaIdentity() throws {
        let pwa = try XCTUnwrap(NowPlayingService.track(from: [
            "title": "Same Song",
            "artist": "Artist",
            "contentItemIdentifier": "item-42",
            "bundleIdentifier": "com.google.Chrome.app.cinhimbnkkaeohfgghhklpknlkffjgod"
        ]))
        let browserParent = try XCTUnwrap(NowPlayingService.track(
            from: [
                "title": "Same Song",
                "artist": "Artist",
                "contentItemIdentifier": "item-42",
                "bundleIdentifier": "com.google.Chrome"
            ],
            reusingArtworkFrom: pwa
        ))

        XCTAssertEqual(pwa.logicalIdentifier, browserParent.logicalIdentifier)
        XCTAssertEqual(browserParent.sourceName, "YouTube Music")
        XCTAssertEqual(
            MediaSourceIconResolver.preferredBundleIdentifiers(
                sourceName: browserParent.sourceName,
                bundleIdentifier: browserParent.bundleIdentifier,
                parentBundleIdentifier: browserParent.parentBundleIdentifier
            ).first,
            MediaSourceIconResolver.youTubeMusicBundleIdentifier
        )
        XCTAssertNotNil(MediaSourceIconResolver.icon(for: browserParent))
    }

    func testParsesStableIdentityAcrossPlaybackStateChanges() throws {
        let playing = try XCTUnwrap(NowPlayingService.track(from: [
            "title": "Track",
            "artist": "Artist",
            "contentItemIdentifier": "content-123",
            "playing": true,
            "elapsedTimeMicros": 1_000_000
        ]))
        let paused = try XCTUnwrap(NowPlayingService.track(from: [
            "title": "Track",
            "artist": "Artist",
            "contentItemIdentifier": "content-123",
            "playing": false,
            "elapsedTimeMicros": 12_000_000
        ]))

        XCTAssertEqual(playing.transitionIdentifier, paused.transitionIdentifier)
        XCTAssertTrue(playing.transitionIdentifier.contains("\u{1E}content-123\u{1E}Track\u{1D}"))
    }

    func testDominantArtworkAccentFollowsArtworkColour() throws {
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 20,
            pixelsHigh: 20,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )
        let representation = try XCTUnwrap(bitmap)
        let blue = NSColor(calibratedRed: 0.12, green: 0.36, blue: 0.92, alpha: 1)
        for y in 0..<20 {
            for x in 0..<20 {
                representation.setColor(blue, atX: x, y: y)
            }
        }
        let png = try XCTUnwrap(representation.representation(using: .png, properties: [:]))
        let accent = try XCTUnwrap(MediaAccent.dominant(from: png))
        let artworkTrack = try XCTUnwrap(NowPlayingService.track(from: [
            "title": "Artwork Track",
            "artworkData": png.base64EncodedString()
        ]))
        let missingArtwork = try XCTUnwrap(NowPlayingService.track(from: [
            "title": "Next Track"
        ]))

        XCTAssertGreaterThan(accent.blue, accent.red)
        XCTAssertGreaterThan(accent.blue, accent.green)
        XCTAssertFalse(ArtworkPresentationPolicy.shouldReplace(
            current: artworkTrack,
            with: missingArtwork
        ))

        var cache = MediaArtworkMemoryCache(capacity: 8)
        _ = cache.resolve(artworkTrack)
        let sameTrackWithoutArtwork = try XCTUnwrap(NowPlayingService.track(from: [
            "title": "Artwork Track"
        ]))
        let recovered = cache.resolve(sameTrackWithoutArtwork)
        XCTAssertEqual(recovered.artworkIdentifier, artworkTrack.artworkIdentifier)
        XCTAssertNotNil(recovered.artwork)
        XCTAssertFalse(recovered.artworkIsInherited)

        let albumArtworkTrack = try XCTUnwrap(NowPlayingService.track(from: [
            "title": "Album Track One",
            "artist": "Album Artist",
            "album": "Shared Album",
            "contentItemIdentifier": "album-one",
            "artworkData": png.base64EncodedString()
        ]))
        _ = cache.resolve(albumArtworkTrack)
        let albumSibling = try XCTUnwrap(NowPlayingService.track(from: [
            "title": "Album Track Two",
            "artist": "Album Artist",
            "album": "Shared Album",
            "contentItemIdentifier": "album-two"
        ]))
        XCTAssertNotNil(cache.resolve(albumSibling).artwork)
    }

    func testMergesDiffWithoutReemittingArtwork() {
        let current: [String: Any] = [
            "title": "Track",
            "playing": true,
            "artworkData": "YWJj"
        ]
        let envelope = NowPlayingService.StreamEnvelope(
            isDiff: true,
            payload: ["playing": false, "album": NSNull()]
        )
        let merged = NowPlayingService.applying(envelope, to: current)

        XCTAssertEqual(merged["title"] as? String, "Track")
        XCTAssertEqual(merged["artworkData"] as? String, "YWJj")
        XCTAssertEqual(merged["playing"] as? Bool, false)
        XCTAssertNil(merged["album"])
    }

    func testDelayedMetadataKeepsOneLogicalItemIdentity() throws {
        let titleOnly = try XCTUnwrap(NowPlayingService.track(from: [
            "title": "Next Song",
            "artist": "Previous Artist",
            "contentItemIdentifier": "next-item",
            "playing": true
        ]))
        let corrected = try XCTUnwrap(NowPlayingService.track(from: [
            "title": "Next Song",
            "artist": "Next Artist",
            "album": "Next Album",
            "contentItemIdentifier": "next-item",
            "playing": true
        ]))

        XCTAssertEqual(titleOnly.logicalIdentifier, corrected.logicalIdentifier)
        XCTAssertNotEqual(titleOnly.transitionIdentifier, corrected.transitionIdentifier)
    }

    func testReusedContentIdentifierStillChangesAtTitleBoundary() throws {
        let first = try XCTUnwrap(NowPlayingService.track(from: [
            "title": "First Song",
            "artist": "Artist",
            "contentItemIdentifier": "queue-wide-id"
        ]))
        let second = try XCTUnwrap(NowPlayingService.track(from: [
            "title": "Second Song",
            "artist": "Artist",
            "contentItemIdentifier": "queue-wide-id"
        ]))

        XCTAssertNotEqual(first.logicalIdentifier, second.logicalIdentifier)
    }

    func testInheritedArtworkIsRemovedAtBoundedCommit() throws {
        let old = try XCTUnwrap(NowPlayingService.track(from: [
            "title": "Old Song",
            "contentItemIdentifier": "old",
            "artworkData": "YWJj"
        ]))
        let inherited = try XCTUnwrap(NowPlayingService.track(
            from: [
                "title": "New Song",
                "contentItemIdentifier": "new"
            ],
            reusingArtworkFrom: old
        ))
        XCTAssertTrue(inherited.artworkIsInherited)

        let stripped = inherited.discardingInheritedArtwork()
        XCTAssertFalse(stripped.artworkIsInherited)
        XCTAssertNil(stripped.artworkIdentifier)
        XCTAssertNil(stripped.artworkData)
    }

    func testPresentationCoordinatorPublishesOnlySettledSnapshot() throws {
        let old = try XCTUnwrap(NowPlayingService.track(from: [
            "title": "Old Song",
            "artist": "Old Artist",
            "contentItemIdentifier": "old-item",
            "artworkData": "YWJj",
            "playing": true
        ]))
        let titleFragment = try XCTUnwrap(NowPlayingService.track(from: [
            "title": "New Song",
            "artist": "Old Artist",
            "contentItemIdentifier": "new-item",
            "artworkData": "YWJj",
            "playing": true
        ]))
        let artistFragment = try XCTUnwrap(NowPlayingService.track(from: [
            "title": "New Song",
            "artist": "New Artist",
            "contentItemIdentifier": "new-item",
            "artworkData": "YWJj",
            "playing": true
        ]))
        let complete = try XCTUnwrap(NowPlayingService.track(from: [
            "title": "New Song",
            "artist": "New Artist",
            "album": "New Album",
            "contentItemIdentifier": "new-item",
            "artworkData": "ZGVm",
            "playing": true
        ]))

        let coordinator = MediaPresentationCoordinator(
            quietInterval: 0.035,
            maximumInterval: 0.12
        )
        let finished = expectation(description: "settled presentation")
        var commits: [NowPlayingTrack] = []

        DispatchQueue.main.async {
            coordinator.reset(to: old)
            coordinator.onCommit = { track in
                if let track { commits.append(track) }
            }
            coordinator.receive(titleFragment)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.012) {
                coordinator.receive(artistFragment)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.024) {
                coordinator.receive(complete)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                finished.fulfill()
            }
        }

        wait(for: [finished], timeout: 1)
        XCTAssertEqual(commits.count, 1)
        XCTAssertEqual(commits.first?.transitionIdentifier, complete.transitionIdentifier)
    }

    func testPresentationCoordinatorCancelsPendingWhenReturningToCurrentTrack() throws {
        let current = try XCTUnwrap(NowPlayingService.track(from: [
            "title": "Current",
            "contentItemIdentifier": "current"
        ]))
        let next = try XCTUnwrap(NowPlayingService.track(from: [
            "title": "Next",
            "contentItemIdentifier": "next"
        ]))
        let coordinator = MediaPresentationCoordinator(
            quietInterval: 0.03,
            maximumInterval: 0.08
        )
        let finished = expectation(description: "pending cancelled")
        var revisions: [String] = []

        DispatchQueue.main.async {
            coordinator.reset(to: current)
            coordinator.onCommit = { track in
                if let track { revisions.append(track.transitionIdentifier) }
            }
            coordinator.receive(next)
            coordinator.receive(current)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                finished.fulfill()
            }
        }

        wait(for: [finished], timeout: 1)
        XCTAssertEqual(revisions.last, current.transitionIdentifier)
        XCTAssertFalse(revisions.contains(next.transitionIdentifier))
    }

    func testPresentationCoordinatorIgnoresTransientEmptySession() throws {
        let current = try XCTUnwrap(NowPlayingService.track(from: [
            "title": "Current",
            "contentItemIdentifier": "current"
        ]))
        let coordinator = MediaPresentationCoordinator(
            quietInterval: 0.02,
            maximumInterval: 0.05,
            absenceInterval: 0.08
        )
        let finished = expectation(description: "transient absence ignored")
        var committedTitles: [String?] = []

        DispatchQueue.main.async {
            coordinator.reset(to: current)
            coordinator.onCommit = { committedTitles.append($0?.title) }
            coordinator.receive(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
                coordinator.receive(current)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                finished.fulfill()
            }
        }

        wait(for: [finished], timeout: 1)
        XCTAssertFalse(committedTitles.contains(where: { $0 == nil }))
        XCTAssertEqual(coordinator.committedTrack?.logicalIdentifier, current.logicalIdentifier)
    }

    func testPresentationCoordinatorEventuallyClearsPersistentSession() throws {
        let current = try XCTUnwrap(NowPlayingService.track(from: [
            "title": "Current",
            "contentItemIdentifier": "current"
        ]))
        let coordinator = MediaPresentationCoordinator(
            quietInterval: 0.02,
            maximumInterval: 0.05,
            absenceInterval: 0.07
        )
        let cleared = expectation(description: "persistent absence cleared")

        DispatchQueue.main.async {
            coordinator.reset(to: current)
            coordinator.onCommit = { track in
                if track == nil { cleared.fulfill() }
            }
            coordinator.receive(nil)
            coordinator.receive(nil)
        }

        wait(for: [cleared], timeout: 1)
        XCTAssertNil(coordinator.committedTrack)
    }

    func testPresentationCoordinatorDoesNotWaitForDelayedArtwork() throws {
        let old = try XCTUnwrap(NowPlayingService.track(from: [
            "title": "Old",
            "contentItemIdentifier": "old",
            "artworkData": "YWJj"
        ]))
        let nextWithoutOwnArtwork = try XCTUnwrap(NowPlayingService.track(
            from: [
                "title": "Next",
                "contentItemIdentifier": "next"
            ],
            reusingArtworkFrom: old
        ))
        XCTAssertTrue(nextWithoutOwnArtwork.artworkIsInherited)

        let coordinator = MediaPresentationCoordinator(
            quietInterval: 0.02,
            maximumInterval: 0.20,
            absenceInterval: 0.08
        )
        let committed = expectation(description: "metadata commits before artwork")
        let startedAt = Date()
        var elapsed: TimeInterval?

        DispatchQueue.main.async {
            coordinator.reset(to: old)
            coordinator.onCommit = { track in
                guard track?.logicalIdentifier == nextWithoutOwnArtwork.logicalIdentifier else { return }
                elapsed = Date().timeIntervalSince(startedAt)
                committed.fulfill()
            }
            coordinator.receive(nextWithoutOwnArtwork)
        }

        wait(for: [committed], timeout: 1)
        XCTAssertLessThan(elapsed ?? 1, 0.12)
    }

    func testPresentationCoordinatorRapidChangesCommitLatestOnly() throws {
        let tracks = try ["A", "B", "C"].map { title in
            try XCTUnwrap(NowPlayingService.track(from: [
                "title": title,
                "contentItemIdentifier": title.lowercased()
            ]))
        }
        let coordinator = MediaPresentationCoordinator(
            quietInterval: 0.035,
            maximumInterval: 0.12,
            absenceInterval: 0.08
        )
        let finished = expectation(description: "latest rapid track committed")
        var committed: [String] = []

        DispatchQueue.main.async {
            coordinator.reset(to: tracks[0])
            coordinator.onCommit = { track in
                if let track { committed.append(track.title) }
            }
            coordinator.receive(tracks[1])
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.012) {
                coordinator.receive(tracks[2])
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.11) {
                finished.fulfill()
            }
        }

        wait(for: [finished], timeout: 1)
        XCTAssertEqual(committed, ["C"])
    }
}
