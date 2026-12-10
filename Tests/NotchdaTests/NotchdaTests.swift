import AppKit
import CryptoKit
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

    func testTailorsExpandedHeightPerActiveTab() {
        let geometry = NotchGeometry.calculate(
            screenFrame: NSRect(x: 0, y: 0, width: 1_512, height: 982),
            safeTop: 34,
            auxiliaryLeft: nil,
            auxiliaryRight: nil
        )

        let homeSize = geometry.size(for: .expanded, activeTab: .home)
        let mediaSize = geometry.size(for: .expanded, activeTab: .media)
        let shelfSize = geometry.size(for: .expanded, activeTab: .shelf)
        let cleanSize = geometry.size(for: .expanded, activeTab: .clean)

        XCTAssertEqual(homeSize.height, 34 + 280)
        XCTAssertEqual(mediaSize.height, 34 + 190)
        XCTAssertEqual(shelfSize.height, 34 + 236)
        XCTAssertEqual(cleanSize.height, 34 + 302)
        XCTAssertLessThan(mediaSize.height, homeSize.height)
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

final class MediaClassificationAndOrnamentTests: XCTestCase {
    func testSeparatesMusicFromPodcastsAndVideos() throws {
        let spotifySong = try XCTUnwrap(NowPlayingService.track(from: [
            "title": "Song",
            "artist": "Artist",
            "bundleIdentifier": "com.spotify.client",
            "isMusicApp": true,
            "mediaType": "Music",
            "playing": true
        ]))
        XCTAssertEqual(spotifySong.contentKind, .music)
        XCTAssertTrue(spotifySong.showsCompactMusicOrnament())

        let spotifyPodcast = try XCTUnwrap(NowPlayingService.track(from: [
            "title": "Podcast Episode",
            "artist": "Host",
            "bundleIdentifier": "com.spotify.client",
            "isMusicApp": true,
            "supportsFastForward15Seconds": true,
            "playing": true
        ]))
        XCTAssertEqual(spotifyPodcast.contentKind, .spokenAudio)
        XCTAssertFalse(spotifyPodcast.showsCompactMusicOrnament())

        let youtubeVideo = try XCTUnwrap(NowPlayingService.track(from: [
            "title": "Lecture 1",
            "artist": "Channel",
            "bundleIdentifier": "com.google.Chrome",
            "mediaType": "Video",
            "playing": true
        ]))
        XCTAssertEqual(youtubeVideo.contentKind, .video)
        XCTAssertFalse(youtubeVideo.showsCompactMusicOrnament())
    }

    func testMusicToNonMusicClearsCompactTrackWhileKeepingExpandedControl() throws {
        let service = NowPlayingService(resources: nil, autoStart: false)
        let song = try XCTUnwrap(NowPlayingService.track(from: [
            "title": "Song",
            "contentItemIdentifier": "song-1",
            "bundleIdentifier": "com.spotify.client",
            "mediaType": "Music",
            "artworkData": "YWJj",
            "playing": true
        ]))
        let podcast = try XCTUnwrap(NowPlayingService.track(
            from: [
                "title": "Podcast",
                "contentItemIdentifier": "pod-1",
                "bundleIdentifier": "com.spotify.client",
                "mediaType": "Podcast",
                "playing": true
            ],
            reusingArtworkFrom: song
        ))

        XCTAssertNil(podcast.artworkData)
        service.applySnapshotForTesting(song)
        XCTAssertNotNil(service.compactTrack)
        XCTAssertTrue(service.showsCompactMusicOrnament)

        service.applySnapshotForTesting(podcast)
        XCTAssertEqual(service.track?.title, "Podcast")
        XCTAssertNil(service.compactTrack)
        XCTAssertFalse(service.showsCompactMusicOrnament)
    }
}

final class TimerServiceTests: XCTestCase {
    func testLaunchUsesFiveMinutesInsteadOfRestoringAnIdleFiveSecondDraft() throws {
        let suiteName = "com.notchda.xctest.timer-default.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let original = TimerService(defaults: defaults, persistenceKey: "timer", soundEffectRunner: {}, observeWorkspaceWake: false)
        XCTAssertEqual(original.formattedDialReadout, "05:00")
        original.applyConfiguredDuration(5)

        let restored = TimerService(defaults: defaults, persistenceKey: "timer", soundEffectRunner: {}, observeWorkspaceWake: false)
        XCTAssertEqual(restored.phase, .idle)
        XCTAssertEqual(restored.totalDuration, 300)
        XCTAssertEqual(restored.remainingSeconds, 300)
        XCTAssertEqual(restored.timeInputText, "05:00")
    }

    func testRelaunchPreservesARealFiveSecondCountdownAndPausedTimer() throws {
        let suiteName = "com.notchda.xctest.timer-resume.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func makeTimer() -> TimerService {
            TimerService(
                defaults: defaults,
                persistenceKey: "timer",
                nowProvider: { now },
                uptimeProvider: { 10_000 },
                soundEffectRunner: {},
                observeWorkspaceWake: false
            )
        }

        let original = makeTimer()
        original.start(duration: 5)
        let running = makeTimer()
        XCTAssertEqual(running.phase, .running)
        XCTAssertEqual(running.remainingSeconds, 5)
        original.pause()
        let paused = makeTimer()
        XCTAssertEqual(paused.phase, .paused)
        XCTAssertEqual(paused.remainingSeconds, 5)
        original.cancel()
        running.cancel()
        paused.cancel()
    }

    func testFinalTenSecondsAndWakeCompletion() throws {
        let suiteName = "com.notchda.xctest.timer.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var now = Date(timeIntervalSince1970: 1_700_000_000)
        var uptime: TimeInterval = 5_000
        var soundFires = 0

        let timer = TimerService(
            defaults: defaults,
            persistenceKey: "timer.test",
            nowProvider: { now },
            uptimeProvider: { uptime },
            soundEffectRunner: { soundFires += 1 },
            observeWorkspaceWake: false
        )

        timer.start(duration: 12)
        XCTAssertFalse(timer.isInFinalTenSeconds)

        now.addTimeInterval(2.5)
        uptime += 2.5
        timer.tick()
        XCTAssertEqual(timer.displayCeilingSeconds, 10)
        XCTAssertTrue(timer.isInFinalTenSeconds)

        timer.pause()
        XCTAssertFalse(timer.isInFinalTenSeconds)

        timer.resume()
        now.addTimeInterval(15)
        uptime += 0.1
        timer.handleSystemWake()
        XCTAssertEqual(timer.phase, .completed)
        XCTAssertEqual(soundFires, 1)
    }

    func testCircularDialBoundaryClampingAndInlineTimeInput() throws {
        let suiteName = "com.notchda.xctest.timerdial.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let timer = TimerService(
            defaults: defaults,
            persistenceKey: "timer.dial.test",
            observeWorkspaceWake: false
        )

        // Signed angle delta across 0 / 2π boundary does not jump by ~2π
        let cwDelta = TimerService.signedAngleDeltaRadians(from: 6.20, to: 0.10)
        XCTAssertGreaterThan(cwDelta, 0)
        XCTAssertLessThan(cwDelta, 0.3)

        let ccwDelta = TimerService.signedAngleDeltaRadians(from: 0.10, to: 6.20)
        XCTAssertLessThan(ccwDelta, 0)
        XCTAssertGreaterThan(ccwDelta, -0.3)

        // Clamping at minimum (5s) and maximum (3600s) prevents wrap-around
        XCTAssertEqual(
            TimerService.durationAfterDialAngleDelta(
                currentDuration: 20,
                previousAngleRadians: 1.0,
                currentAngleRadians: 0.0
            ),
            TimerService.dialMinSeconds
        )
        XCTAssertEqual(
            TimerService.durationAfterDialAngleDelta(
                currentDuration: 3580,
                previousAngleRadians: 0.0,
                currentAngleRadians: 1.0
            ),
            TimerService.dialMaxSeconds
        )

        // Inline center time input parsing & commit
        XCTAssertEqual(TimerService.parseTimeInput("05:45"), 345)
        XCTAssertEqual(TimerService.parseTimeInput("10"), 600)
        XCTAssertNil(TimerService.parseTimeInput("08:75"))

        timer.beginTimeTextEditing()
        XCTAssertTrue(timer.isEditingTimeText)
        XCTAssertTrue(timer.isUserInteracting)
        timer.timeInputText = "invalid"
        XCTAssertFalse(timer.commitTimeTextEditing())
        XCTAssertNotNil(timer.timeInputError)
        timer.timeInputText = "03:30"
        XCTAssertTrue(timer.commitTimeTextEditing())
        XCTAssertFalse(timer.isEditingTimeText)
        XCTAssertEqual(timer.totalDuration, 210, accuracy: 0.5)
    }
}

final class ControlSurfaceInteractionTests: XCTestCase {
    func testDesktopAndFinderFileWindowHaveDifferentCompactMediaContexts() {
        let frame = CGRect(x: 0, y: 0, width: 1728, height: 1117)
        let folder = DesktopWindowSnapshot(ownerPID: 10, layer: 0, bounds: CGRect(x: 100, y: 100, width: 800, height: 600))
        XCTAssertTrue(DesktopContextProbe.isDesktopActive(foregroundPID: 10, foregroundIsFinder: true, ownPID: 30, screenFrame: frame, windows: []))
        XCTAssertFalse(DesktopContextProbe.isDesktopActive(foregroundPID: 10, foregroundIsFinder: true, ownPID: 30, screenFrame: frame, windows: [folder]))
        let otherScreen = DesktopWindowSnapshot(ownerPID: 20, layer: 0, bounds: CGRect(x: 1800, y: 100, width: 800, height: 600))
        XCTAssertTrue(DesktopContextProbe.isDesktopActive(foregroundPID: 20, foregroundIsFinder: false, ownPID: 30, screenFrame: frame, windows: [otherScreen]))
    }

    func testContinuousInputCoalescesSamplesAndFlushesTheFinalFraction() {
        var time: TimeInterval = 0
        var values: [Double] = []
        let input = ContinuousControlInput(now: { time })
        input.submit(0.371) { values.append($0) }
        time = 0.003
        input.submit(0.372) { values.append($0) }
        time = 0.006
        input.submit(0.374) { values.append($0) }
        XCTAssertEqual(values, [0.371])
        input.finish()
        XCTAssertEqual(values, [0.371, 0.374])
    }

    func testHorizontalSpacesSwipesAndMomentumNeverProduceControlSteps() {
        var scroll = ControlScrollAccumulator()
        XCTAssertNil(scroll.consume(deltaX: 0, deltaY: 8, isPrecise: true, isMomentum: false))
        XCTAssertNil(scroll.consume(deltaX: 100, deltaY: 3, isPrecise: true, isMomentum: false))
        XCTAssertNil(scroll.consume(deltaX: 0, deltaY: 5, isPrecise: true, isMomentum: false))
        XCTAssertNil(scroll.consume(deltaX: 0, deltaY: 80, isPrecise: true, isMomentum: true))
        XCTAssertNil(scroll.consume(deltaX: 0, deltaY: 7, isPrecise: true, isMomentum: false))
        XCTAssertEqual(scroll.consume(deltaX: 0, deltaY: 5, isPrecise: true, isMomentum: false), 1)
    }

    func testDragCoordinatesClampToTheControlAndPreserveAxisDirection() {
        let size = CGSize(width: 68, height: 144)
        XCTAssertEqual(ControlSliderAxis.vertical.fraction(at: CGPoint(x: 34, y: -10), in: size), 1)
        XCTAssertEqual(ControlSliderAxis.vertical.fraction(at: CGPoint(x: 34, y: 150), in: size), 0)
        XCTAssertEqual(ControlSliderAxis.vertical.fraction(at: CGPoint(x: 34, y: 72), in: size), 0.5)
        XCTAssertEqual(ControlSliderAxis.horizontal.fraction(at: CGPoint(x: 34, y: 72), in: size), 0.5)
        XCTAssertNil(ControlSliderAxis.vertical.fraction(at: .zero, in: .zero))
    }

    func testPhysicalCameraFootprintIsTransparentInEveryPanelSize() {
        let geometry = NotchGeometry(
            screenFrame: NSRect(x: 0, y: 0, width: 1728, height: 1117),
            hasPhysicalNotch: true,
            physicalNotchWidth: 185,
            physicalNotchHeight: 32
        )
        for width: CGFloat in [185, 255, 460] {
            let bounds = CGRect(x: 0, y: 0, width: width, height: 312)
            let mask = HardwareNotchExclusionMask(geometry: geometry).path(in: bounds)
            XCTAssertFalse(mask.contains(CGPoint(x: width / 2, y: 12), eoFill: true))
            XCTAssertTrue(mask.contains(CGPoint(x: width / 2, y: 60), eoFill: true))
        }
        XCTAssertNil(NotchGeometry.fallback.hardwareCutoutRect(in: CGRect(x: 0, y: 0, width: 460, height: 280)))
    }
}

final class WeeklyCalendarTests: XCTestCase {
    func testWeekBoundsAndMultiDayEventOccurrence() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 9 * 3600)!
        cal.firstWeekday = 2 // Monday

        let dec30 = cal.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 12))!
        let bounds = CalendarService.weekBounds(containing: dec30, calendar: cal)
        XCTAssertEqual(cal.component(.day, from: bounds.start), 28)
        XCTAssertEqual(cal.component(.month, from: bounds.end), 1)
        XCTAssertEqual(cal.component(.day, from: bounds.end), 4)

        let service = CalendarService(calendarProvider: { cal }, nowProvider: { dec30 })
        XCTAssertEqual(service.weekDays.count, 7)
        XCTAssertEqual(service.weekDays.filter { $0.isToday }.count, 1)
        XCTAssertEqual(service.weekDays.filter { $0.isSelected }.count, 1)
    }
}

final class HardwareAndTabTransitionTests: XCTestCase {
    func testContinuousHardwarePolicyPreservesExternalFractions() {
        XCTAssertEqual(HardwareLevelPolicy.clamp(0.374), 0.374, accuracy: 0.0001)
        XCTAssertEqual(HardwareLevelPolicy.clamp(0.376), 0.376, accuracy: 0.0001)
        XCTAssertEqual(HardwareLevelPolicy.adjustedValue(from: 0.375, direction: 1), 0.385, accuracy: 0.0001)
        XCTAssertEqual(HardwareLevelPolicy.adjustedValue(from: 0.375, direction: -1), 0.365, accuracy: 0.0001)
    }

    func testTopLevelTabsAndShellExpansionContinuityToHome() {
        XCTAssertEqual(IslandExpandedTab.allCases.map(\.rawValue), ["홈", "미디어", "보관함"])

        let geometry = NotchGeometry(
            screenFrame: NSRect(x: 0, y: 0, width: 1_512, height: 982),
            hasPhysicalNotch: true,
            physicalNotchWidth: 184,
            physicalNotchHeight: 32
        )
        let collapsedSize = geometry.size(for: .collapsed, activity: .none)
        let mediaSize = geometry.size(for: .expanded, activity: .none, activeTab: .media)
        let shelfSize = geometry.size(for: .expanded, activity: .none, activeTab: .shelf)
        let homeSize = geometry.size(for: .expanded, activity: .none, activeTab: .home)

        XCTAssertEqual(
            IslandRootView.shellExpansion(for: collapsedSize, geometry: geometry, collapsedActivity: .none),
            0.0,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            IslandRootView.shellExpansion(for: mediaSize, geometry: geometry, collapsedActivity: .none),
            1.0,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            IslandRootView.shellExpansion(for: shelfSize, geometry: geometry, collapsedActivity: .none),
            1.0,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            IslandRootView.shellExpansion(for: homeSize, geometry: geometry, collapsedActivity: .none),
            1.0,
            accuracy: 0.0001
        )
        // Intermediate height during .media -> .home spring transition must also stay at 1.0
        let midTransitionSize = NSSize(width: mediaSize.width, height: 248)
        XCTAssertEqual(
            IslandRootView.shellExpansion(for: midTransitionSize, geometry: geometry, collapsedActivity: .none),
            1.0,
            accuracy: 0.0001
        )
    }

    func testSelectedDayThreeOrMoreEventsPreservedForScrolling() {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: "ko_KR")
        cal.firstWeekday = 1
        let today = cal.date(from: DateComponents(year: 2026, month: 10, day: 21, hour: 9, minute: 0))!
        let dayStart = cal.startOfDay(for: today)
        let events = [
            CalendarEventItem(
                id: "ev-1",
                title: "오전 스탠드업",
                startDate: dayStart.addingTimeInterval(10 * 3600),
                endDate: dayStart.addingTimeInterval(10.5 * 3600),
                isAllDay: false,
                calendarColor: .systemBlue,
                calendarTitle: "업무"
            ),
            CalendarEventItem(
                id: "ev-2",
                title: "디자인 시스템 리뷰",
                startDate: dayStart.addingTimeInterval(14 * 3600),
                endDate: dayStart.addingTimeInterval(15 * 3600),
                isAllDay: false,
                calendarColor: .systemGreen,
                calendarTitle: "디자인"
            ),
            CalendarEventItem(
                id: "ev-3",
                title: "릴리스 최종 점검",
                startDate: dayStart.addingTimeInterval(18 * 3600),
                endDate: dayStart.addingTimeInterval(19 * 3600),
                isAllDay: false,
                calendarColor: .systemOrange,
                calendarTitle: "릴리스"
            )
        ]
        let service = CalendarService(
            calendarProvider: { cal },
            nowProvider: { today },
            customEventFetcher: { _, _, completion in
                completion(events)
            }
        )
        service.start()
        XCTAssertEqual(service.selectedDayEvents.count, 3)
        XCTAssertEqual(service.selectedDayEvents.map(\.id), ["ev-1", "ev-2", "ev-3"])
    }
}

final class ShaderAndSpringTests: XCTestCase {
    func testOklabShaderPaletteAndTopNotchBlackoutInvariant() {
        let whiteAccent = MediaAccent(red: 1.0, green: 1.0, blue: 1.0)
        let palette = NotchOklabPalette.from(accent: whiteAccent)
        XCTAssertLessThanOrEqual(palette.primary.L, 0.45)
        XCTAssertLessThanOrEqual(palette.primary.chroma, 0.145)

        let notchHeight: CGFloat = 34
        for y: CGFloat in [0, 15, 34, 44] {
            let rgb = NotchShaderField.sampleRGB(
                normalizedX: 0.5,
                yFromTop: y,
                notchHeight: notchHeight,
                totalHeight: 222,
                palette: palette,
                phase: 1.0
            )
            XCTAssertEqual(rgb.red, 0, accuracy: 0.0001)
            XCTAssertEqual(rgb.green, 0, accuracy: 0.0001)
            XCTAssertEqual(rgb.blue, 0, accuracy: 0.0001)
        }

        // Visible FlowingGradient in lower media body & WCAG contrast >= 4.5:1
        let vibrantPalette = NotchOklabPalette.from(accent: MediaAccent(red: 0.92, green: 0.34, blue: 0.18))
        let rgb = NotchShaderField.sampleRGB(
            normalizedX: 0.55,
            yFromTop: 155,
            notchHeight: notchHeight,
            totalHeight: 222,
            palette: vibrantPalette,
            phase: 1.2
        )
        XCTAssertGreaterThan(max(rgb.red, max(rgb.green, rgb.blue)), 0.14)
        XCTAssertGreaterThanOrEqual(
            NotchShaderField.whiteTextContrastRatio(over: rgb),
            4.5
        )

        // Critically-damped spring preserves velocity across mid-flight reversal
        let collapsed = NSRect(x: 650, y: 948, width: 212, height: 34)
        let expanded = NSRect(x: 526, y: 692, width: 460, height: 290)
        var animator = PanelFrameSpringAnimator(initialFrame: collapsed)
        animator.retarget(to: expanded, targetExpanded: true)
        let mid = animator.step(dt: 0.07)
        XCTAssertGreaterThan(mid.width, collapsed.width)
        XCTAssertLessThan(mid.width, expanded.width)
        XCTAssertEqual(mid.maxY, collapsed.maxY, accuracy: 0.01)
        XCTAssertEqual(mid.midX, collapsed.midX, accuracy: 0.01)
        animator.retarget(to: collapsed, targetExpanded: false)
        let reversed = animator.step(dt: 1.0 / 120.0)
        XCTAssertEqual(reversed.width, mid.width, accuracy: 12.0)
    }
}

final class ClipboardAndAppCleanerTests: XCTestCase {
    func testEncryptedClipboardStoreAndFiltering() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("NotchdaXCTestClipboard-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempDir) }

        let fileURL = tempDir.appendingPathComponent("clip.enc")
        let key = SymmetricKey(size: .bits256)
        let store = ClipboardEncryptedStore(fileURL: fileURL, keyProvider: { key })
        let pasteboard = NSPasteboard.withUniqueName()
        let settings = AppSettings.shared
        let prevEnabled = settings.clipboardHistoryEnabled
        defer { settings.clipboardHistoryEnabled = prevEnabled }

        settings.clipboardHistoryEnabled = true
        let service = ClipboardService(
            settings: settings,
            pasteboard: pasteboard,
            store: store,
            observeSystemEvents: false
        )

        XCTAssertTrue(service.ingestClipboardCandidate(rawText: "EncryptedToken-12345"))
        XCTAssertFalse(service.ingestClipboardCandidate(
            rawText: "SecretPass",
            pasteboardTypeRawValues: ["org.nspasteboard.ConcealedType"]
        ))

        let rawDisk = try Data(contentsOf: fileURL)
        XCTAssertNil(rawDisk.range(of: Data("EncryptedToken-12345".utf8)))
        XCTAssertEqual(try store.load().count, 1)
    }

    func testFlowingGradientShaderBlackoutContrastAndSpringContinuity() {
        let notchHeight: CGFloat = 34
        let vibrantPalette = NotchOklabPalette.from(accent: MediaAccent(red: 0.92, green: 0.34, blue: 0.18))
        XCTAssertLessThanOrEqual(vibrantPalette.primary.L, 0.45)

        // Top notch seamless blackout invariant (y <= notchHeight + 10pt)
        for y in [CGFloat(0), 16, 34, 44] {
            let rgb = NotchShaderField.sampleRGB(
                normalizedX: 0.5,
                yFromTop: y,
                notchHeight: notchHeight,
                totalHeight: 222,
                palette: vibrantPalette,
                phase: 1.5
            )
            XCTAssertEqual(rgb.red, 0.0, accuracy: 0.0001)
            XCTAssertEqual(rgb.green, 0.0, accuracy: 0.0001)
            XCTAssertEqual(rgb.blue, 0.0, accuracy: 0.0001)
        }

        // Visible lower-body FlowingGradient & WCAG >= 4.5:1 white text contrast
        let sample0 = NotchShaderField.sampleRGB(
            normalizedX: 0.56,
            yFromTop: 155,
            notchHeight: notchHeight,
            totalHeight: 222,
            palette: vibrantPalette,
            phase: 0.0
        )
        let sample1 = NotchShaderField.sampleRGB(
            normalizedX: 0.56,
            yFromTop: 155,
            notchHeight: notchHeight,
            totalHeight: 222,
            palette: vibrantPalette,
            phase: 1.2
        )
        XCTAssertGreaterThan(max(sample0.red, max(sample0.green, sample0.blue)), 0.14)
        XCTAssertGreaterThanOrEqual(NotchShaderField.whiteTextContrastRatio(over: sample0), 4.5)
        XCTAssertGreaterThanOrEqual(NotchShaderField.whiteTextContrastRatio(over: sample1), 4.5)
        let delta = abs(sample0.red - sample1.red) + abs(sample0.green - sample1.green) + abs(sample0.blue - sample1.blue)
        XCTAssertGreaterThan(delta, 0.01)

        // Critically-damped spring mid-flight reversal continuity
        let collapsed = NSRect(x: 650, y: 948, width: 212, height: 34)
        let expanded = NSRect(x: 526, y: 692, width: 460, height: 290)
        var spring = PanelFrameSpringAnimator(initialFrame: collapsed)
        spring.retarget(to: expanded, targetExpanded: true)
        let mid = spring.step(dt: 0.05)
        let preVel = spring.widthSpring.velocity
        spring.retarget(to: collapsed, targetExpanded: false)
        XCTAssertEqual(spring.currentFrame.width, mid.width, accuracy: 0.001)
        XCTAssertEqual(spring.widthSpring.velocity, preVel, accuracy: 0.001)
        let next = spring.step(dt: 1.0 / 120.0)
        XCTAssertGreaterThan(next.width, mid.width)
        XCTAssertLessThan(spring.widthSpring.velocity, preVel)
    }
}
