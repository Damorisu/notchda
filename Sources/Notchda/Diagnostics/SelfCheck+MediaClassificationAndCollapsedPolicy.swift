import AppKit
import CryptoKit
import Foundation
import Observation
import os

extension SelfCheck {
    static func checkMediaClassificationAndCollapsedPolicy(failures: inout [String]) {
        // 1. Confirmed music tracks (YouTube Music, Spotify song, Apple Music song)
        let ytmSong = NowPlayingService.track(from: [
            "title": "Song Title",
            "artist": "Song Artist",
            "bundleIdentifier": "com.google.Chrome.app.cinhimbnkkaeohfgghhklpknlkffjgod",
            "playing": true
        ])
        expect(ytmSong?.contentKind == .music, "YouTube Music classified as music", failures: &failures)
        expect(ytmSong?.showsCompactMusicOrnament() == true, "YouTube Music shows compact ornament", failures: &failures)

        let spotifySong = NowPlayingService.track(from: [
            "title": "Spotify Song",
            "artist": "Spotify Artist",
            "bundleIdentifier": "com.spotify.client",
            "isMusicApp": true,
            "mediaType": "kMRMediaRemoteNowPlayingInfoTypeMusic",
            "durationMicros": 210_000_000,
            "trackNumber": 2,
            "playing": true
        ])
        expect(spotifySong?.contentKind == .music, "Spotify song classified as music", failures: &failures)

        // 2. Spotify podcast (isMusicApp = true, but podcast mediaType or +-15s skip / long unnumbered episode)
        let spotifyPodcastByType = NowPlayingService.track(from: [
            "title": "Daily Tech Podcast #104",
            "artist": "Tech Host",
            "bundleIdentifier": "com.spotify.client",
            "isMusicApp": true,
            "mediaType": "Podcast",
            "playing": true
        ])
        expect(
            spotifyPodcastByType?.contentKind == .spokenAudio,
            "Spotify podcast mediaType classified as spokenAudio",
            failures: &failures
        )
        expect(
            spotifyPodcastByType?.showsCompactMusicOrnament() == false,
            "Spotify podcast hides compact ornament",
            failures: &failures
        )

        let spotifyPodcastBySkipControls = NowPlayingService.track(from: [
            "title": "Deep Dive Episode",
            "artist": "Podcast Show",
            "bundleIdentifier": "com.spotify.client",
            "isMusicApp": true,
            "supportsFastForward15Seconds": true,
            "supportsRewind15Seconds": true,
            "playing": true
        ])
        expect(
            spotifyPodcastBySkipControls?.contentKind == .spokenAudio,
            "Spotify episode with 15s skip controls classified as spokenAudio",
            failures: &failures
        )

        // 3. Regular YouTube / web video / lecture in Chrome or Safari
        let chromeVideo = NowPlayingService.track(from: [
            "title": "CS101 Lecture 5 - Operating Systems",
            "artist": "University Channel",
            "bundleIdentifier": "com.google.Chrome",
            "mediaType": "kMRMediaRemoteNowPlayingInfoTypeVideo",
            "playing": true
        ])
        expect(chromeVideo?.contentKind == .video, "Chrome video classified as video", failures: &failures)
        expect(chromeVideo?.showsCompactMusicOrnament() == false, "Chrome video hides compact ornament", failures: &failures)

        let genericChromeAudio = NowPlayingService.track(from: [
            "title": "Random Web Clip",
            "artist": "Channel",
            "bundleIdentifier": "com.google.Chrome",
            "mediaType": "kMRMediaRemoteNowPlayingInfoTypeAudio",
            "playing": true
        ])
        expect(
            genericChromeAudio?.contentKind == .unknown,
            "Generic browser audio without music signal classified conservatively as unknown",
            failures: &failures
        )
        expect(
            genericChromeAudio?.showsCompactMusicOrnament() == false,
            "Unknown browser audio hides compact ornament",
            failures: &failures
        )

        // 4. Same-item diff missing mediaType preserves classification, whereas new item resets it
        if let spotifySong {
            let sameItemDiff = NowPlayingService.track(
                from: [
                    "title": "Spotify Song",
                    "artist": "Spotify Artist",
                    "bundleIdentifier": "com.spotify.client",
                    "elapsedTimeMicros": 40_000_000,
                    "playing": true
                ],
                reusingArtworkFrom: spotifySong
            )
            expect(
                sameItemDiff?.contentKind == .music,
                "same-item diff preserves music classification",
                failures: &failures
            )
        }

        // 5. Music -> non-music transition strips previous music artwork & clears compactTrack immediately
        let musicPayload: [String: Any] = [
            "title": "Music Track",
            "artist": "Singer",
            "contentItemIdentifier": "music-1",
            "bundleIdentifier": "com.spotify.client",
            "mediaType": "Music",
            "artworkData": "YWJj",
            "playing": true
        ]
        let podcastDiffEnvelope = NowPlayingService.StreamEnvelope(
            isDiff: true,
            payload: [
                "title": "Podcast Episode",
                "contentItemIdentifier": "podcast-1",
                "mediaType": "Podcast",
                "playing": true
            ]
        )
        let mergedAcrossBoundary = NowPlayingService.applying(podcastDiffEnvelope, to: musicPayload)
        expect(
            mergedAcrossBoundary["artworkData"] == nil,
            "diff crossing track boundary drops previous item artworkData",
            failures: &failures
        )

        let service = NowPlayingService(resources: nil, autoStart: false)
        if let musicTrack = NowPlayingService.track(from: musicPayload),
           let nonMusicTrack = NowPlayingService.track(
               from: mergedAcrossBoundary,
               reusingArtworkFrom: musicTrack
           ) {
            expect(
                nonMusicTrack.artworkData == nil && nonMusicTrack.contentKind == .spokenAudio,
                "music to non-music transition does not inherit music cover",
                failures: &failures
            )
            service.applySnapshotForTesting(musicTrack)
            expect(
                service.track != nil && service.compactTrack != nil && service.showsCompactMusicOrnament,
                "music track populates both expanded track and compactTrack",
                failures: &failures
            )

            service.applySnapshotForTesting(nonMusicTrack)
            expect(
                service.track?.title == "Podcast Episode"
                    && service.compactTrack == nil
                    && !service.showsCompactMusicOrnament,
                "switching to non-music keeps expanded track controllable but immediately clears compactTrack",
                failures: &failures
            )

            // 6. Per-source override policy (.automatic / .alwaysMusic / .alwaysHidden)
            service.updateSourceOrnamentPolicies([nonMusicTrack.sourcePolicyKey: .alwaysMusic])
            expect(
                service.compactTrack != nil && service.showsCompactMusicOrnament,
                "alwaysMusic override enables compact ornament for source",
                failures: &failures
            )
            service.updateSourceOrnamentPolicies([nonMusicTrack.sourcePolicyKey: .alwaysHidden])
            expect(
                service.compactTrack == nil && !service.showsCompactMusicOrnament,
                "alwaysHidden override immediately hides compact ornament for source",
                failures: &failures
            )
        } else {
            failures.append("music to non-music transition setup")
        }

        // 7. Geometry & hover area removal when ornaments are hidden
        let sixteenInch = NotchGeometry.calculate(
            screenFrame: NSRect(x: 0, y: 0, width: 1_728, height: 1_117),
            safeTop: 32,
            auxiliaryLeft: nil,
            auxiliaryRight: nil
        )
        let widthNoOrnaments = sixteenInch.size(for: .collapsed, activity: .none).width
        let widthMusic = sixteenInch.size(for: .collapsed, activity: .music).width
        let widthTimerNormal = sixteenInch.size(for: .collapsed, activity: .timerNormal).width
        let widthTimerUrgent = sixteenInch.size(for: .collapsed, activity: .timerUrgent).width
        expect(widthNoOrnaments == 185, "non-music / idle has zero wing overhang", failures: &failures)
        expect(widthMusic == 255, "music activity adds 2x35pt wings", failures: &failures)
        expect(widthTimerNormal == 261, "running timer adds 2x38pt wings", failures: &failures)
        expect(widthTimerUrgent == 273, "urgent final-10s timer expands wings to 2x44pt", failures: &failures)
    }

}
