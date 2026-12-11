import AppKit
import CryptoKit
import Foundation
import Observation
import os

extension SelfCheck {
    static func checkNowPlayingParsing(failures: inout [String]) {
        let track = NowPlayingService.track(from: [
            "title": "Test Track",
            "artist": "Test Artist",
            "album": "Test Album",
            "bundleIdentifier": "com.google.Chrome.app.cinhimbnkkaeohfgghhklpknlkffjgod",
            "playing": true,
            "durationMicros": 180_000_000,
            "elapsedTimeMicros": 30_000_000,
            "timestampEpochMicros": 1_000_000,
            "playbackRate": 1
        ])
        expect(track?.title == "Test Track", "Now Playing title parsing", failures: &failures)
        expect(track?.isPlaying == true, "Now Playing playback parsing", failures: &failures)
        expect(track?.duration == 180, "Now Playing duration conversion", failures: &failures)
        expect(track?.sourceName == "YouTube Music", "YouTube Music source recognition", failures: &failures)

        let spotify = NowPlayingService.track(from: [
            "title": "Spotify Track",
            "bundleIdentifier": "opaque.player",
            "parentApplicationBundleIdentifier": "com.spotify.client",
            "playing": true
        ])
        let appleMusic = NowPlayingService.track(from: [
            "title": "Apple Music Track",
            "bundleIdentifier": "opaque.player",
            "parentApplicationBundleIdentifier": "com.apple.Music",
            "playing": true
        ])
        let genericMusic = NowPlayingService.track(from: [
            "title": "Generic Track",
            "bundleIdentifier": "com.amazon.music",
            "playing": true
        ])
        expect(spotify?.sourceName == "Spotify", "Spotify parent source recognition", failures: &failures)
        expect(appleMusic?.sourceName == "Apple Music", "Apple Music source recognition", failures: &failures)
        expect(genericMusic?.sourceName == "미디어 제어", "generic music source fallback", failures: &failures)
        if let spotify {
            expect(
                MediaSourceIconResolver.preferredBundleIdentifiers(
                    sourceName: spotify.sourceName,
                    bundleIdentifier: spotify.bundleIdentifier,
                    parentBundleIdentifier: spotify.parentBundleIdentifier
                ).first == "com.spotify.client",
                "Spotify app icon lookup candidate",
                failures: &failures
            )
        }
        if let appleMusic {
            expect(
                MediaSourceIconResolver.preferredBundleIdentifiers(
                    sourceName: appleMusic.sourceName,
                    bundleIdentifier: appleMusic.bundleIdentifier,
                    parentBundleIdentifier: appleMusic.parentBundleIdentifier
                ).first == "com.apple.Music",
                "Apple Music app icon lookup candidate",
                failures: &failures
            )
        }

        let browserChild = NowPlayingService.track(from: [
            "title": "Same Browser Song",
            "contentItemIdentifier": "browser-item",
            "bundleIdentifier": "com.google.Chrome.app.cinhimbnkkaeohfgghhklpknlkffjgod"
        ])
        let browserParent = browserChild.flatMap { previous in
            NowPlayingService.track(
                from: [
                    "title": "Same Browser Song",
                    "contentItemIdentifier": "browser-item",
                    "bundleIdentifier": "com.google.Chrome"
                ],
                reusingArtworkFrom: previous
            )
        }
        expect(
            browserChild?.logicalIdentifier == browserParent?.logicalIdentifier,
            "browser child and parent share media identity",
            failures: &failures
        )
        expect(
            browserParent?.sourceName == "YouTube Music",
            "browser source classification survives handoff",
            failures: &failures
        )
        if let browserParent {
            expect(
                MediaSourceIconResolver.preferredBundleIdentifiers(
                    sourceName: browserParent.sourceName,
                    bundleIdentifier: browserParent.bundleIdentifier,
                    parentBundleIdentifier: browserParent.parentBundleIdentifier
                ).first == MediaSourceIconResolver.youTubeMusicBundleIdentifier,
                "YouTube Music app icon is preferred over the browser icon",
                failures: &failures
            )
        }

        let refreshedSnapshotData = try? JSONSerialization.data(withJSONObject: [
            "title": "Recovered",
            "contentItemIdentifier": "recovered",
            "playing": true
        ])
        let refreshedSnapshot: NowPlayingTrack?
        if let refreshedSnapshotData {
            do {
                refreshedSnapshot = try NowPlayingService.decodeSnapshotData(refreshedSnapshotData)
            } catch {
                refreshedSnapshot = nil
            }
        } else {
            refreshedSnapshot = nil
        }
        expect(
            refreshedSnapshot?.title == "Recovered",
            "one-shot artwork refresh snapshot parsing",
            failures: &failures
        )

        let identifiedTrack = NowPlayingService.track(from: [
            "title": "Identified Track",
            "contentItemIdentifier": "track-42",
            "playing": true
        ])
        expect(
            identifiedTrack?.transitionIdentifier.contains("\u{1E}track-42\u{1E}Identified Track\u{1D}") == true,
            "stable namespaced media identity",
            failures: &failures
        )

        if let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 12,
            pixelsHigh: 12,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) {
            let blue = NSColor(calibratedRed: 0.10, green: 0.32, blue: 0.94, alpha: 1)
            for y in 0..<12 {
                for x in 0..<12 { bitmap.setColor(blue, atX: x, y: y) }
            }
            let artwork = bitmap.representation(using: .png, properties: [:])
            let colouredTrack = artwork.flatMap { data in
                NowPlayingService.track(from: [
                    "title": "Blue Cover",
                    "artworkData": data.base64EncodedString(),
                    "playing": true
                ])
            }
            expect(
                colouredTrack.map { $0.accent.blue > $0.accent.red && $0.accent.blue > $0.accent.green }
                    == true,
                "album artwork dominant colour",
                failures: &failures
            )
            let missingArtwork = NowPlayingService.track(from: ["title": "Next Without Artwork"])
            expect(
                colouredTrack.flatMap { current in
                    missingArtwork.map {
                        !ArtworkPresentationPolicy.shouldReplace(current: current, with: $0)
                    }
                } == true,
                "complete album artwork survives an empty replacement",
                failures: &failures
            )
            if let colouredTrack, let artwork {
                var cache = MediaArtworkMemoryCache(capacity: 8)
                _ = cache.resolve(colouredTrack)
                let sameTrackWithoutArtwork = NowPlayingService.track(from: [
                    "title": "Blue Cover",
                    "playing": true
                ])
                let recovered = sameTrackWithoutArtwork.map { cache.resolve($0) }
                expect(
                    recovered?.artworkIdentifier == colouredTrack.artworkIdentifier
                        && recovered?.artwork != nil
                        && recovered?.artworkIsInherited == false,
                    "rapid round-trip restores exact cached album artwork",
                    failures: &failures
                )

                let albumTrack = NowPlayingService.track(from: [
                    "title": "Album One",
                    "artist": "Album Artist",
                    "album": "Shared Album",
                    "contentItemIdentifier": "album-one",
                    "artworkData": artwork.base64EncodedString()
                ])
                if let albumTrack {
                    _ = cache.resolve(albumTrack)
                    let sibling = NowPlayingService.track(from: [
                        "title": "Album Two",
                        "artist": "Album Artist",
                        "album": "Shared Album",
                        "contentItemIdentifier": "album-two"
                    ])
                    expect(
                        sibling.map { cache.resolve($0).artwork != nil } == true,
                        "same-album metadata recovers missing cover",
                        failures: &failures
                    )
                } else {
                    failures.append("same-album artwork cache setup")
                }
            } else {
                failures.append("artwork cache setup")
            }
        } else {
            failures.append("album artwork dominant colour setup")
        }

        let merged = NowPlayingService.applying(
            .init(isDiff: true, payload: ["playing": false, "album": NSNull()]),
            to: ["title": "Test Track", "playing": true, "album": "Test Album"]
        )
        expect(merged["title"] as? String == "Test Track", "Now Playing diff merge", failures: &failures)
        expect(merged["album"] == nil, "Now Playing diff null removal", failures: &failures)

        let reusedFirst = NowPlayingService.track(from: [
            "title": "First",
            "contentItemIdentifier": "queue-id"
        ])
        let reusedSecond = NowPlayingService.track(from: [
            "title": "Second",
            "contentItemIdentifier": "queue-id"
        ])
        expect(
            reusedFirst?.logicalIdentifier != reusedSecond?.logicalIdentifier,
            "reused content ID respects title boundary",
            failures: &failures
        )

        if let oldArtwork = NowPlayingService.track(from: [
            "title": "Old",
            "contentItemIdentifier": "old-art",
            "artworkData": "YWJj"
        ]),
        let inheritedArtwork = NowPlayingService.track(
            from: [
                "title": "New",
                "contentItemIdentifier": "new-art"
            ],
            reusingArtworkFrom: oldArtwork
        ) {
            let stripped = inheritedArtwork.discardingInheritedArtwork()
            expect(inheritedArtwork.artworkIsInherited, "inherited artwork provenance", failures: &failures)
            expect(stripped.artworkData == nil, "stale artwork bounded removal", failures: &failures)
        } else {
            failures.append("inherited artwork setup")
        }
    }

}
