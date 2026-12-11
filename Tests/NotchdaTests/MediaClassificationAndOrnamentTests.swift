import AppKit
import CryptoKit
import Foundation
import Testing
@testable import Notchda

@Suite struct MediaClassificationAndOrnamentTests {
    @Test func testSeparatesMusicFromPodcastsAndVideos() throws {
        let spotifySong = try #require(NowPlayingService.track(from: [
            "title": "Song",
            "artist": "Artist",
            "bundleIdentifier": "com.spotify.client",
            "isMusicApp": true,
            "mediaType": "Music",
            "playing": true
        ]))
        #expect(spotifySong.contentKind == .music)
        #expect(spotifySong.showsCompactMusicOrnament())

        let spotifyPodcast = try #require(NowPlayingService.track(from: [
            "title": "Podcast Episode",
            "artist": "Host",
            "bundleIdentifier": "com.spotify.client",
            "isMusicApp": true,
            "supportsFastForward15Seconds": true,
            "playing": true
        ]))
        #expect(spotifyPodcast.contentKind == .spokenAudio)
        #expect(!spotifyPodcast.showsCompactMusicOrnament())

        let youtubeVideo = try #require(NowPlayingService.track(from: [
            "title": "Lecture 1",
            "artist": "Channel",
            "bundleIdentifier": "com.google.Chrome",
            "mediaType": "Video",
            "playing": true
        ]))
        #expect(youtubeVideo.contentKind == .video)
        #expect(!youtubeVideo.showsCompactMusicOrnament())
    }

    @Test func testMusicToNonMusicClearsCompactTrackWhileKeepingExpandedControl() throws {
        let service = NowPlayingService(resources: nil, autoStart: false)
        let song = try #require(NowPlayingService.track(from: [
            "title": "Song",
            "contentItemIdentifier": "song-1",
            "bundleIdentifier": "com.spotify.client",
            "mediaType": "Music",
            "artworkData": "YWJj",
            "playing": true
        ]))
        let podcast = try #require(NowPlayingService.track(
            from: [
                "title": "Podcast",
                "contentItemIdentifier": "pod-1",
                "bundleIdentifier": "com.spotify.client",
                "mediaType": "Podcast",
                "playing": true
            ],
            reusingArtworkFrom: song
        ))

        #expect(podcast.artworkData == nil)
        service.applySnapshotForTesting(song)
        #expect(service.compactTrack != nil)
        #expect(service.showsCompactMusicOrnament)

        service.applySnapshotForTesting(podcast)
        #expect(service.track?.title == "Podcast")
        #expect(service.compactTrack == nil)
        #expect(!service.showsCompactMusicOrnament)
    }
}
