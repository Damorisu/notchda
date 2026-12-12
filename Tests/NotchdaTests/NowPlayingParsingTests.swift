import AppKit
import Foundation
import Testing
@testable import Notchda

@Suite struct NowPlayingParsingTests {
    @Test func testParsesYouTubeMusicTrack() throws {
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
        let track = try #require(try NowPlayingService.decodeStreamLine(data))

        #expect(track.title == "Test Track")
        #expect(track.artist == "Test Artist")
        #expect(track.duration == 180)
        #expect(track.isPlaying)
        #expect(track.sourceName == "YouTube Music")
    }

    @Test func testTreatsEmptyPayloadAsNoMedia() throws {
        let data = Data(#"{"type":"data","diff":false,"payload":{}}"#.utf8)
        #expect(try NowPlayingService.decodeStreamLine(data) == nil)
        #expect(try NowPlayingService.decodeSnapshotData(Data("null".utf8)) == nil)
    }

    @Test func testDecodesOneShotArtworkRefreshSnapshot() throws {
        let data = try JSONSerialization.data(withJSONObject: [
            "title": "Recovered Cover",
            "artist": "Artist",
            "contentItemIdentifier": "recovered-item",
            "playing": true
        ])
        let track = try #require(try NowPlayingService.decodeSnapshotData(data))
        #expect(track.title == "Recovered Cover")
        #expect(track.logicalIdentifier.split(separator: "\u{1E}").last.map(String.init) == "Recovered Cover")
    }

    @Test func testRecognizesMediaSourceAcrossParentBundleIdentifiers() throws {
        let spotify = try #require(NowPlayingService.track(from: [
            "title": "Spotify Track",
            "bundleIdentifier": "opaque.player",
            "parentApplicationBundleIdentifier": "com.spotify.client",
            "playing": true
        ]))
        let appleMusic = try #require(NowPlayingService.track(from: [
            "title": "Apple Music Track",
            "bundleIdentifier": "opaque.player",
            "parentApplicationBundleIdentifier": "com.apple.Music",
            "playing": true
        ]))
        let genericMusicApp = try #require(NowPlayingService.track(from: [
            "title": "Generic Track",
            "bundleIdentifier": "com.amazon.music",
            "playing": true
        ]))

        #expect(spotify.sourceName == "Spotify")
        #expect(appleMusic.sourceName == "Apple Music")
        #expect(genericMusicApp.sourceName == "미디어 제어")
        #expect(MediaSourceIconResolver.preferredBundleIdentifiers(
            sourceName: spotify.sourceName,
            bundleIdentifier: spotify.bundleIdentifier,
            parentBundleIdentifier: spotify.parentBundleIdentifier
        ).first == "com.spotify.client")
        #expect(MediaSourceIconResolver.preferredBundleIdentifiers(
            sourceName: appleMusic.sourceName,
            bundleIdentifier: appleMusic.bundleIdentifier,
            parentBundleIdentifier: appleMusic.parentBundleIdentifier
        ).first == "com.apple.Music")
        #expect(MediaSourceIconResolver.icon(for: genericMusicApp) != nil)
    }

    @Test func testChromePWAAndParentUseOneLogicalMediaIdentity() throws {
        let pwa = try #require(NowPlayingService.track(from: [
            "title": "Same Song",
            "artist": "Artist",
            "contentItemIdentifier": "item-42",
            "bundleIdentifier": "com.google.Chrome.app.cinhimbnkkaeohfgghhklpknlkffjgod"
        ]))
        let browserParent = try #require(NowPlayingService.track(
            from: [
                "title": "Same Song",
                "artist": "Artist",
                "contentItemIdentifier": "item-42",
                "bundleIdentifier": "com.google.Chrome"
            ],
            reusingArtworkFrom: pwa
        ))

        #expect(pwa.logicalIdentifier == browserParent.logicalIdentifier)
        #expect(browserParent.sourceName == "YouTube Music")
        #expect(MediaSourceIconResolver.preferredBundleIdentifiers(
            sourceName: browserParent.sourceName,
            bundleIdentifier: browserParent.bundleIdentifier,
            parentBundleIdentifier: browserParent.parentBundleIdentifier
        ).first == MediaSourceIconResolver.youTubeMusicBundleIdentifier)
        #expect(MediaSourceIconResolver.icon(for: browserParent) != nil)
    }

    @Test func testParsesStableIdentityAcrossPlaybackStateChanges() throws {
        let playing = try #require(NowPlayingService.track(from: [
            "title": "Track",
            "artist": "Artist",
            "contentItemIdentifier": "content-123",
            "playing": true,
            "elapsedTimeMicros": 1_000_000
        ]))
        let paused = try #require(NowPlayingService.track(from: [
            "title": "Track",
            "artist": "Artist",
            "contentItemIdentifier": "content-123",
            "playing": false,
            "elapsedTimeMicros": 12_000_000
        ]))

        #expect(playing.transitionIdentifier == paused.transitionIdentifier)
        #expect(playing.transitionIdentifier.contains("\u{1E}content-123\u{1E}Track\u{1D}"))
    }

    @Test func testDominantArtworkAccentFollowsArtworkColour() throws {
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
        let representation = try #require(bitmap)
        let blue = NSColor(calibratedRed: 0.12, green: 0.36, blue: 0.92, alpha: 1)
        for y in 0..<20 {
            for x in 0..<20 {
                representation.setColor(blue, atX: x, y: y)
            }
        }
        let png = try #require(representation.representation(using: .png, properties: [:]))
        let accent = try #require(MediaAccent.dominant(from: png))
        let artworkTrack = try #require(NowPlayingService.track(from: [
            "title": "Artwork Track",
            "artworkData": png.base64EncodedString()
        ]))
        let missingArtwork = try #require(NowPlayingService.track(from: [
            "title": "Next Track"
        ]))

        #expect(accent.blue > accent.red)
        #expect(accent.blue > accent.green)
        #expect(!ArtworkPresentationPolicy.shouldReplace(
            current: artworkTrack,
            with: missingArtwork
        ))

        var cache = MediaArtworkMemoryCache(capacity: 8)
        _ = cache.resolve(artworkTrack)
        let sameTrackWithoutArtwork = try #require(NowPlayingService.track(from: [
            "title": "Artwork Track"
        ]))
        let recovered = cache.resolve(sameTrackWithoutArtwork)
        #expect(recovered.artworkIdentifier == artworkTrack.artworkIdentifier)
        #expect(recovered.artwork != nil)
        #expect(!recovered.artworkIsInherited)

        let albumArtworkTrack = try #require(NowPlayingService.track(from: [
            "title": "Album Track One",
            "artist": "Album Artist",
            "album": "Shared Album",
            "contentItemIdentifier": "album-one",
            "artworkData": png.base64EncodedString()
        ]))
        _ = cache.resolve(albumArtworkTrack)
        let albumSibling = try #require(NowPlayingService.track(from: [
            "title": "Album Track Two",
            "artist": "Album Artist",
            "album": "Shared Album",
            "contentItemIdentifier": "album-two"
        ]))
        #expect(cache.resolve(albumSibling).artwork != nil)
    }

    @Test func testMergesDiffWithoutReemittingArtwork() {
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

        #expect(merged["title"] as? String == "Track")
        #expect(merged["artworkData"] as? String == "YWJj")
        #expect(merged["playing"] as? Bool == false)
        #expect(merged["album"] == nil)
    }

    @Test func testDelayedMetadataKeepsOneLogicalItemIdentity() throws {
        let titleOnly = try #require(NowPlayingService.track(from: [
            "title": "Next Song",
            "artist": "Previous Artist",
            "contentItemIdentifier": "next-item",
            "playing": true
        ]))
        let corrected = try #require(NowPlayingService.track(from: [
            "title": "Next Song",
            "artist": "Next Artist",
            "album": "Next Album",
            "contentItemIdentifier": "next-item",
            "playing": true
        ]))

        #expect(titleOnly.logicalIdentifier == corrected.logicalIdentifier)
        #expect(titleOnly.transitionIdentifier != corrected.transitionIdentifier)
    }

    @Test func testReusedContentIdentifierStillChangesAtTitleBoundary() throws {
        let first = try #require(NowPlayingService.track(from: [
            "title": "First Song",
            "artist": "Artist",
            "contentItemIdentifier": "queue-wide-id"
        ]))
        let second = try #require(NowPlayingService.track(from: [
            "title": "Second Song",
            "artist": "Artist",
            "contentItemIdentifier": "queue-wide-id"
        ]))

        #expect(first.logicalIdentifier != second.logicalIdentifier)
    }

    @Test func testInheritedArtworkIsRemovedAtBoundedCommit() throws {
        let old = try #require(NowPlayingService.track(from: [
            "title": "Old Song",
            "contentItemIdentifier": "old",
            "artworkData": "YWJj"
        ]))
        let inherited = try #require(NowPlayingService.track(
            from: [
                "title": "New Song",
                "contentItemIdentifier": "new"
            ],
            reusingArtworkFrom: old
        ))
        #expect(inherited.artworkIsInherited)

        let stripped = inherited.discardingInheritedArtwork()
        #expect(!stripped.artworkIsInherited)
        #expect(stripped.artworkIdentifier == nil)
        #expect(stripped.artworkData == nil)
    }

    @Test func testPresentationCoordinatorPublishesOnlySettledSnapshot() async throws {
        let old = try #require(NowPlayingService.track(from: [
            "title": "Old Song",
            "artist": "Old Artist",
            "contentItemIdentifier": "old-item",
            "artworkData": "YWJj",
            "playing": true
        ]))
        let titleFragment = try #require(NowPlayingService.track(from: [
            "title": "New Song",
            "artist": "Old Artist",
            "contentItemIdentifier": "new-item",
            "artworkData": "YWJj",
            "playing": true
        ]))
        let artistFragment = try #require(NowPlayingService.track(from: [
            "title": "New Song",
            "artist": "New Artist",
            "contentItemIdentifier": "new-item",
            "artworkData": "YWJj",
            "playing": true
        ]))
        let complete = try #require(NowPlayingService.track(from: [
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
        var commits: [NowPlayingTrack] = []

        coordinator.reset(to: old)
        coordinator.onCommit = { track in
            if let track { commits.append(track) }
        }
        coordinator.receive(titleFragment)
        coordinator.receive(artistFragment)
        coordinator.receive(complete)
        #expect(await eventually { !commits.isEmpty })
        #expect(commits.count == 1)
        #expect(commits.first?.transitionIdentifier == complete.transitionIdentifier)
    }

    @Test func testPresentationCoordinatorCancelsPendingWhenReturningToCurrentTrack() async throws {
        let current = try #require(NowPlayingService.track(from: [
            "title": "Current",
            "contentItemIdentifier": "current"
        ]))
        let next = try #require(NowPlayingService.track(from: [
            "title": "Next",
            "contentItemIdentifier": "next"
        ]))
        let coordinator = MediaPresentationCoordinator(
            quietInterval: 0.03,
            maximumInterval: 0.08
        )
        var revisions: [String] = []

        coordinator.reset(to: current)
        coordinator.onCommit = { track in
            if let track { revisions.append(track.transitionIdentifier) }
        }
        coordinator.receive(next)
        coordinator.receive(current)
        try await Task.sleep(for: .seconds(0.12))
        #expect(revisions.last == current.transitionIdentifier)
        #expect(!revisions.contains(next.transitionIdentifier))
    }

    @Test func testPresentationCoordinatorIgnoresTransientEmptySession() async throws {
        let current = try #require(NowPlayingService.track(from: [
            "title": "Current",
            "contentItemIdentifier": "current"
        ]))
        let coordinator = MediaPresentationCoordinator(
            quietInterval: 0.02,
            maximumInterval: 0.05,
            absenceInterval: 0.08
        )
        var committedTitles: [String?] = []

        coordinator.reset(to: current)
        coordinator.onCommit = { committedTitles.append($0?.title) }
        coordinator.receive(nil)
        // Return before yielding so scheduler load cannot turn a transient gap
        // into a persistent absence.
        coordinator.receive(current)
        try await Task.sleep(for: .seconds(0.09))
        #expect(!committedTitles.contains(where: { $0 == nil }))
        #expect(coordinator.committedTrack?.logicalIdentifier == current.logicalIdentifier)
    }

    @Test func testPresentationCoordinatorEventuallyClearsPersistentSession() async throws {
        let current = try #require(NowPlayingService.track(from: [
            "title": "Current",
            "contentItemIdentifier": "current"
        ]))
        let coordinator = MediaPresentationCoordinator(
            quietInterval: 0.02,
            maximumInterval: 0.05,
            absenceInterval: 0.07
        )
        var cleared = false

        coordinator.reset(to: current)
        coordinator.onCommit = { track in
            if track == nil { cleared = true }
        }
        coordinator.receive(nil)
        coordinator.receive(nil)
        #expect(await eventually { cleared })
        #expect(coordinator.committedTrack == nil)
    }

    @Test func testPresentationCoordinatorDoesNotWaitForDelayedArtwork() async throws {
        let old = try #require(NowPlayingService.track(from: [
            "title": "Old",
            "contentItemIdentifier": "old",
            "artworkData": "YWJj"
        ]))
        let nextWithoutOwnArtwork = try #require(NowPlayingService.track(
            from: [
                "title": "Next",
                "contentItemIdentifier": "next"
            ],
            reusingArtworkFrom: old
        ))
        #expect(nextWithoutOwnArtwork.artworkIsInherited)

        let coordinator = MediaPresentationCoordinator(
            quietInterval: 0.02,
            maximumInterval: 10,
            absenceInterval: 0.08
        )
        var committed = false

        coordinator.reset(to: old)
        coordinator.onCommit = { track in
            guard track?.logicalIdentifier == nextWithoutOwnArtwork.logicalIdentifier else { return }
            committed = true
        }
        coordinator.receive(nextWithoutOwnArtwork)
        #expect(await eventually { committed })
        // No artwork update is sent: the quiet commit must publish the inherited
        // snapshot without waiting for artwork or the 10-second maximum window.
        #expect(coordinator.committedTrack?.transitionIdentifier == nextWithoutOwnArtwork.transitionIdentifier)
    }

    @Test func testPresentationCoordinatorRapidChangesCommitLatestOnly() async throws {
        let tracks = try ["A", "B", "C"].map { title in
            try #require(NowPlayingService.track(from: [
                "title": title,
                "contentItemIdentifier": title.lowercased()
            ]))
        }
        let coordinator = MediaPresentationCoordinator(
            quietInterval: 0.035,
            maximumInterval: 0.12,
            absenceInterval: 0.08
        )
        var committed: [String] = []

        coordinator.reset(to: tracks[0])
        coordinator.onCommit = { track in
            if let track { committed.append(track.title) }
        }
        coordinator.receive(tracks[1])
        coordinator.receive(tracks[2])
        #expect(await eventually { !committed.isEmpty })
        #expect(committed == ["C"])
    }
}
