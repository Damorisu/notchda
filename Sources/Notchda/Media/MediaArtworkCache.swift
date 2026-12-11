import AppKit

nonisolated struct MediaArtworkSnapshot {
    let identifier: String
    let image: NSImage
    let accent: MediaAccent
}

/// Small in-memory LRU used to recover covers when MediaRemote temporarily
/// drops artwork during rapid next/previous navigation. It never writes user
/// media or artwork to disk.
nonisolated struct MediaArtworkMemoryCache {
    private let capacity: Int
    private var entries: [String: MediaArtworkSnapshot] = [:]
    private var recency: [String] = []

    init(capacity: Int = 72) {
        self.capacity = max(4, capacity)
    }

    mutating func resolve(_ track: NowPlayingTrack) -> NowPlayingTrack {
        if !track.artworkIsInherited,
           let identifier = track.artworkIdentifier,
           let image = track.artwork {
            let primaryKey = "item:\(track.logicalIdentifier)"
            if entries[primaryKey]?.identifier == identifier {
                return track
            }

            let snapshot = MediaArtworkSnapshot(
                identifier: identifier,
                image: image,
                accent: track.accent
            )
            for key in Self.lookupKeys(for: track) {
                insert(snapshot, for: key)
            }
            return track
        }

        for key in Self.lookupKeys(for: track) {
            guard let snapshot = entries[key] else { continue }
            touch(key)
            return track.settingArtwork(snapshot, inherited: false)
        }
        return track
    }

    static func lookupKeys(for track: NowPlayingTrack) -> [String] {
        var keys = ["item:\(track.logicalIdentifier)"]
        // Only share album/artist metadata artwork cache entries within the
        // same content kind so music album covers never bleed into non-music
        // items that happen to share an artist/channel name.
        let kindToken = track.contentKind.rawValue
        let source = normalized(track.sourceName)
        let title = normalized(track.title)
        let artist = normalized(track.artist)
        if !title.isEmpty, !artist.isEmpty, artist != normalized("알 수 없는 아티스트") {
            keys.append("metadata:\(kindToken)\u{1F}\(source)\u{1F}\(title)\u{1F}\(artist)")
        }
        let album = normalized(track.album)
        if !album.isEmpty, !artist.isEmpty {
            keys.append("album:\(kindToken)\u{1F}\(source)\u{1F}\(album)\u{1F}\(artist)")
        }
        return keys
    }

    private mutating func insert(_ snapshot: MediaArtworkSnapshot, for key: String) {
        entries[key] = snapshot
        touch(key)
        while recency.count > capacity {
            let removed = recency.removeFirst()
            entries.removeValue(forKey: removed)
        }
    }

    private mutating func touch(_ key: String) {
        if let index = recency.firstIndex(of: key) {
            recency.remove(at: index)
        }
        recency.append(key)
    }

    private static func normalized(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .lowercased()
    }
}

nonisolated extension NowPlayingTrack {
    func settingArtwork(
        _ snapshot: MediaArtworkSnapshot,
        inherited: Bool
    ) -> NowPlayingTrack {
        NowPlayingTrack(
            transitionIdentifier: [
                logicalIdentifier,
                title,
                artist,
                album,
                snapshot.identifier
            ].joined(separator: "\u{1D}"),
            logicalIdentifier: logicalIdentifier,
            artworkIdentifier: snapshot.identifier,
            title: title,
            artist: artist,
            album: album,
            bundleIdentifier: bundleIdentifier,
            parentBundleIdentifier: parentBundleIdentifier,
            sourceName: sourceName,
            contentKind: contentKind,
            rawMediaType: rawMediaType,
            rawIsMusicApp: rawIsMusicApp,
            supportsFastForward15Seconds: supportsFastForward15Seconds,
            supportsRewind15Seconds: supportsRewind15Seconds,
            isPlaying: isPlaying,
            duration: duration,
            elapsedTime: elapsedTime,
            timestamp: timestamp,
            playbackRate: playbackRate,
            artworkData: nil,
            artwork: snapshot.image,
            artworkIsInherited: inherited,
            accent: snapshot.accent
        )
    }

    func settingArtwork(from source: NowPlayingTrack) -> NowPlayingTrack {
        guard let identifier = source.artworkIdentifier,
              let image = source.artwork
        else { return self }
        return settingArtwork(
            MediaArtworkSnapshot(
                identifier: identifier,
                image: image,
                accent: source.accent
            ),
            inherited: false
        )
    }
}
