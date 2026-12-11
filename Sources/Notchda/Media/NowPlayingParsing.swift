import AppKit
import Observation
import CryptoKit
import Darwin
import Foundation
import os
import ImageIO
import SwiftUI

private nonisolated final class MediaAccentBox: NSObject {
    let value: MediaAccent?

    init(_ value: MediaAccent?) {
        self.value = value
    }
}

extension NowPlayingService {
    private nonisolated static let maximumArtworkBytes = 8 * 1_024 * 1_024
    // NSCache is internally synchronized.
    private nonisolated(unsafe) static let accentCache: NSCache<NSString, MediaAccentBox> = {
        let cache = NSCache<NSString, MediaAccentBox>()
        cache.countLimit = 64
        return cache
    }()

    nonisolated static func decodeStreamLine(_ data: Data) throws -> NowPlayingTrack? {
        let envelope = try decodeEnvelope(data)
        let payload = applying(envelope, to: [:])
        guard !payload.isEmpty else { return nil }
        return track(from: payload)
    }

    nonisolated static func decodeSnapshotData(_ data: Data) throws -> NowPlayingTrack? {
        let root = try JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)
        guard let dictionary = root as? [String: Any] else { return nil }
        if dictionary["type"] as? String == "data",
           let payload = dictionary["payload"] as? [String: Any] {
            return payload.isEmpty ? nil : track(from: payload)
        }
        return track(from: dictionary)
    }

    nonisolated static func decodeEnvelope(_ data: Data) throws -> StreamEnvelope {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              root["type"] as? String == "data",
              let payload = root["payload"] as? [String: Any]
        else {
            throw CocoaError(.propertyListReadCorrupt)
        }
        return StreamEnvelope(isDiff: boolean(root["diff"]), payload: payload)
    }

    nonisolated static func applying(_ envelope: StreamEnvelope, to current: [String: Any]) -> [String: Any] {
        guard envelope.isDiff else {
            return envelope.payload.filter { !($0.value is NSNull) }
        }

        var merged = current
        if diffCrossesItemBoundary(diffPayload: envelope.payload, currentPayload: current) {
            // Do not carry per-item classification or cover fields across a
            // track boundary when the player emits a diff instead of a full
            // snapshot for the new item.
            let itemScopedKeys = [
                "mediaType",
                "isMusicApp",
                "genre",
                "trackNumber",
                "totalTrackCount",
                "chapterNumber",
                "totalChapterCount",
                "supportsFastForward15Seconds",
                "supportsRewind15Seconds",
                "artworkData",
                "artworkIdentifier",
                "artworkMimeType"
            ]
            for key in itemScopedKeys where !envelope.payload.keys.contains(key) {
                merged.removeValue(forKey: key)
            }
        }

        for (key, value) in envelope.payload {
            if value is NSNull {
                merged.removeValue(forKey: key)
            } else {
                merged[key] = value
            }
        }
        return merged
    }

    private nonisolated static func diffCrossesItemBoundary(
        diffPayload: [String: Any],
        currentPayload: [String: Any]
    ) -> Bool {
        if let newTitle = (diffPayload["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !newTitle.isEmpty,
           let oldTitle = (currentPayload["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !oldTitle.isEmpty,
           newTitle != oldTitle {
            return true
        }

        if let newID = nonemptyIdentifier(string(diffPayload["contentItemIdentifier"])),
           let oldID = nonemptyIdentifier(string(currentPayload["contentItemIdentifier"])),
           newID != oldID {
            return true
        }

        if let newUnique = nonemptyIdentifier(string(diffPayload["uniqueIdentifier"])),
           let oldUnique = nonemptyIdentifier(string(currentPayload["uniqueIdentifier"])),
           newUnique != oldUnique {
            return true
        }

        let oldBundle = currentPayload["bundleIdentifier"] as? String ?? ""
        let oldParent = currentPayload["parentApplicationBundleIdentifier"] as? String ?? ""
        if diffPayload.keys.contains("bundleIdentifier") || diffPayload.keys.contains("parentApplicationBundleIdentifier") {
            let newBundle = (diffPayload["bundleIdentifier"] as? String) ?? oldBundle
            let newParent = (diffPayload["parentApplicationBundleIdentifier"] as? String) ?? oldParent
            let oldNamespace = sourceNamespace(
                bundleIdentifier: oldBundle,
                parentBundleIdentifier: oldParent,
                fallback: ""
            )
            let newNamespace = sourceNamespace(
                bundleIdentifier: newBundle,
                parentBundleIdentifier: newParent,
                fallback: ""
            )
            if !oldNamespace.isEmpty, !newNamespace.isEmpty, oldNamespace != newNamespace {
                return true
            }
        }

        return false
    }

    nonisolated static func track(from payload: [String: Any]) -> NowPlayingTrack? {
        track(from: payload, previousSnapshot: nil, reuseArtwork: false)
    }

    nonisolated static func track(
        from payload: [String: Any],
        reusingArtworkFrom previousTrack: NowPlayingTrack?
    ) -> NowPlayingTrack? {
        track(
            from: payload,
            previousSnapshot: previousTrack,
            reuseArtwork: previousTrack != nil
        )
    }

    nonisolated static func track(
        from payload: [String: Any],
        previousSnapshot previousTrack: NowPlayingTrack?,
        reuseArtwork: Bool
    ) -> NowPlayingTrack? {
        guard let rawTitle = payload["title"] as? String else { return nil }
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }

        let bundleIdentifier = payload["bundleIdentifier"] as? String ?? ""
        let parentBundleIdentifier = payload["parentApplicationBundleIdentifier"] as? String ?? ""
        let reportedSourceName = sourceName(
            bundleIdentifier: bundleIdentifier,
            parentBundleIdentifier: parentBundleIdentifier
        )
        let artist = nonempty(payload["artist"] as? String, fallback: "알 수 없는 아티스트")
        let album = nonempty(payload["album"] as? String, fallback: "")
        let contentIdentifier = string(payload["contentItemIdentifier"])
        let uniqueIdentifier = string(payload["uniqueIdentifier"])
        let semanticIdentifier = nonemptyIdentifier(contentIdentifier)
            ?? nonemptyIdentifier(uniqueIdentifier)
            // Browser players frequently deliver artist and album later than
            // title. Title is the boundary; delayed fields are revisions of
            // that same item, not additional songs.
            ?? "title:\(title)"
        // Browser media sessions can alternate between a PWA child bundle and
        // the browser parent process during a single skip. Canonicalising that
        // family keeps one song/control identity instead of animating two
        // competing sessions across the same pixels.
        let sourceNamespace = sourceNamespace(
            bundleIdentifier: bundleIdentifier,
            parentBundleIdentifier: parentBundleIdentifier,
            fallback: reportedSourceName
        )
        // Title is part of the item boundary because several browser players
        // reuse one content identifier for an entire queue. Artist/album stay
        // out so their delayed arrival remains a revision of the same song.
        let logicalIdentifier = [
            sourceNamespace.lowercased(),
            semanticIdentifier,
            title
        ]
            .joined(separator: "\u{1E}")
        let isSameLogicalItem = previousTrack?.logicalIdentifier == logicalIdentifier
        let sourceName: String
        if reportedSourceName == "미디어 제어",
           isSameLogicalItem,
           let previousSource = previousTrack?.sourceName,
           previousSource != "미디어 제어" {
            sourceName = previousSource
        } else {
            sourceName = reportedSourceName
        }

        let explicitMediaType = nonemptyIdentifier(string(payload["mediaType"]))
        let explicitIsMusicApp = optionalBoolean(payload["isMusicApp"])
        let resolvedMediaType: String?
        if payload.keys.contains("mediaType") {
            resolvedMediaType = explicitMediaType
        } else if isSameLogicalItem {
            resolvedMediaType = previousTrack?.rawMediaType
        } else {
            resolvedMediaType = nil
        }

        let resolvedIsMusicApp: Bool?
        if payload.keys.contains("isMusicApp") {
            resolvedIsMusicApp = explicitIsMusicApp
        } else if isSameLogicalItem {
            resolvedIsMusicApp = previousTrack?.rawIsMusicApp
        } else {
            resolvedIsMusicApp = nil
        }

        let supportsFF15: Bool
        if payload.keys.contains("supportsFastForward15Seconds") {
            supportsFF15 = boolean(payload["supportsFastForward15Seconds"])
        } else if isSameLogicalItem {
            supportsFF15 = previousTrack?.supportsFastForward15Seconds ?? false
        } else {
            supportsFF15 = false
        }

        let supportsRewind15: Bool
        if payload.keys.contains("supportsRewind15Seconds") {
            supportsRewind15 = boolean(payload["supportsRewind15Seconds"])
        } else if isSameLogicalItem {
            supportsRewind15 = previousTrack?.supportsRewind15Seconds ?? false
        } else {
            supportsRewind15 = false
        }

        let durationSeconds = max(0, number(payload["durationMicros"]) / 1_000_000)
        let contentKind = classifyContentKind(
            payload: payload,
            bundleIdentifier: bundleIdentifier,
            parentBundleIdentifier: parentBundleIdentifier,
            sourceName: sourceName,
            rawMediaType: resolvedMediaType,
            rawIsMusicApp: resolvedIsMusicApp,
            supportsFastForward15Seconds: supportsFF15,
            supportsRewind15Seconds: supportsRewind15,
            duration: durationSeconds,
            previousSameItemKind: isSameLogicalItem ? previousTrack?.contentKind : nil
        )

        let artworkData: Data?
        let artwork: NSImage?
        let artworkIdentifier: String?
        let artworkIsInherited: Bool
        let accent: MediaAccent
        // Never carry a music track's artwork into a newly classified non-music
        // item across an item boundary.
        let canReusePreviousArtwork: Bool
        if let previousTrack, reuseArtwork {
            if !isSameLogicalItem, previousTrack.contentKind == .music, contentKind != .music {
                canReusePreviousArtwork = false
            } else {
                canReusePreviousArtwork = true
            }
        } else {
            canReusePreviousArtwork = false
        }

        if canReusePreviousArtwork, let previousTrack {
            artworkData = previousTrack.artworkData
            artwork = previousTrack.artwork
            artworkIdentifier = previousTrack.artworkIdentifier
            artworkIsInherited = previousTrack.artworkIsInherited
                || previousTrack.logicalIdentifier != logicalIdentifier
            accent = previousTrack.sourceName == sourceName
                ? previousTrack.accent
                : cachedAccent(
                    artworkData: artworkData,
                    artworkIdentifier: artworkIdentifier,
                    fallback: .fallback(for: sourceName)
                )
        } else {
            artworkData = decodeArtworkData(payload["artworkData"] as? String)
            artworkIdentifier = artworkData.map(artworkDigest)
            artwork = artworkData.flatMap(displayArtwork)
            artworkIsInherited = false
            accent = cachedAccent(
                artworkData: artworkData,
                artworkIdentifier: artworkIdentifier,
                fallback: .fallback(for: sourceName)
            )
        }
        // Some players reuse their content ID for an entire session/queue.
        // Include every visible field and the artwork revision so any actual
        // pixel change receives a replacement animation.
        let transitionIdentifier = [
            logicalIdentifier,
            title,
            artist,
            album,
            artworkIdentifier ?? "no-artwork"
        ].joined(separator: "\u{1D}")
        let timestampMicros = number(payload["timestampEpochMicros"])
        let timestamp = timestampMicros > 0
            ? Date(timeIntervalSince1970: timestampMicros / 1_000_000)
            : nil

        return NowPlayingTrack(
            transitionIdentifier: transitionIdentifier,
            logicalIdentifier: logicalIdentifier,
            artworkIdentifier: artworkIdentifier,
            title: title,
            artist: artist,
            album: album,
            bundleIdentifier: bundleIdentifier,
            parentBundleIdentifier: parentBundleIdentifier,
            sourceName: sourceName,
            contentKind: contentKind,
            rawMediaType: resolvedMediaType,
            rawIsMusicApp: resolvedIsMusicApp,
            supportsFastForward15Seconds: supportsFF15,
            supportsRewind15Seconds: supportsRewind15,
            isPlaying: boolean(payload["playing"]),
            duration: durationSeconds,
            elapsedTime: max(0, number(payload["elapsedTimeMicros"]) / 1_000_000),
            timestamp: timestamp,
            playbackRate: max(0, number(payload["playbackRate"])),
            artworkData: artworkData,
            artwork: artwork,
            artworkIsInherited: artworkIsInherited,
            accent: accent
        )
    }

    nonisolated static func classifyContentKind(
        payload: [String: Any],
        bundleIdentifier: String,
        parentBundleIdentifier: String,
        sourceName: String,
        rawMediaType: String?,
        rawIsMusicApp: Bool?,
        supportsFastForward15Seconds: Bool,
        supportsRewind15Seconds: Bool,
        duration: TimeInterval,
        previousSameItemKind: MediaContentKind?
    ) -> MediaContentKind {
        let lowerMediaType = rawMediaType?.lowercased() ?? ""
        let lowerGenre = (payload["genre"] as? String ?? "").lowercased()
        let totalChapters = Int(number(payload["totalChapterCount"]))
        let trackNumber = Int(number(payload["trackNumber"]))
        let identifiers = [bundleIdentifier, parentBundleIdentifier]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }

        // 1. Explicit non-music mediaType signals
        if !lowerMediaType.isEmpty {
            let spokenTokens = ["podcast", "audiobook", "audio_book", "spoken", "itunesu", "lecture"]
            if spokenTokens.contains(where: lowerMediaType.contains) {
                return .spokenAudio
            }
            let videoTokens = ["video", "movie", "tvshow", "tv_show", "film", "clip"]
            if videoTokens.contains(where: lowerMediaType.contains) {
                return .video
            }
        }

        // 2. Explicit podcast / audiobook / lecture metadata markers (including Spotify podcasts)
        let spokenGenreTokens = ["podcast", "팟캐스트", "audiobook", "오디오북", "spoken", "lecture", "강의"]
        if spokenGenreTokens.contains(where: lowerGenre.contains) {
            return .spokenAudio
        }
        if supportsFastForward15Seconds || supportsRewind15Seconds {
            return .spokenAudio
        }
        if totalChapters > 1, trackNumber <= 0 {
            return .spokenAudio
        }

        // 3. Dedicated podcast / audiobook / video applications
        let knownSpokenApps = [
            "com.apple.podcasts",
            "com.apple.ibooks",
            "com.apple.books",
            "fm.overcast",
            "com.pocketcasts",
            "com.audible"
        ]
        if identifiers.contains(where: { id in knownSpokenApps.contains(where: id.contains) }) {
            return .spokenAudio
        }

        let knownVideoApps = [
            "com.apple.tv",
            "com.apple.quicktimeplayerx",
            "org.videolan.vlc",
            "com.colliderli.iina",
            "io.mpv",
            "tv.twitch",
            "com.netflix",
            "us.zoom.xos"
        ]
        if identifiers.contains(where: { id in knownVideoApps.contains(where: id.contains) }) {
            return .video
        }

        // 4. Generic web browsers (unless YouTube Music PWA or handed-off same item)
        let genericBrowserBundles = [
            "com.google.chrome",
            "org.chromium.chromium",
            "com.apple.safari",
            "org.mozilla.firefox",
            "company.thebrowser.browser",
            "com.microsoft.edgemac",
            "com.brave.browser",
            "com.operasoftware.opera"
        ]
        let isYouTubeMusicSource = sourceName == "YouTube Music"
        let isGenericBrowser = !isYouTubeMusicSource && identifiers.contains(where: { id in
            genericBrowserBundles.contains(where: { id == $0 || id.hasPrefix($0 + ".helper") })
        })
        if isGenericBrowser {
            if lowerMediaType.contains("music") || lowerMediaType == "song" {
                return .music
            }
            if let previousSameItemKind, previousSameItemKind == .music {
                return .music
            }
            // Regular YouTube, web lectures, and browser tabs default conservatively
            // to video or unknown so collapsed music wings stay hidden.
            if lowerMediaType.contains("video") {
                return .video
            }
            return .unknown
        }

        // 5. Explicit music mediaType (not generic "audio")
        if lowerMediaType.contains("music") || lowerMediaType == "song" {
            if rawIsMusicApp == false {
                return .unknown
            }
            return .music
        }

        // 6. Dedicated music applications (YouTube Music, Spotify, Apple Music, etc.)
        let knownMusicApps = [
            "com.amazon.music",
            "com.tidal.desktop",
            "com.qobuz.desktop",
            "com.swinsian.swinsian",
            "com.reinvented.doppler",
            "com.coppertino.vox",
            "com.roon.roon"
        ]
        let isDedicatedMusicSource = isYouTubeMusicSource
            || sourceName == "Spotify"
            || sourceName == "Apple Music"
            || identifiers.contains(where: { id in knownMusicApps.contains(where: id.contains) })

        if isDedicatedMusicSource {
            if rawIsMusicApp == false {
                return .unknown
            }
            // Long-form unnumbered audio in Spotify/Apple Music without an explicit
            // music mediaType (e.g., 45+ minute podcast/talk episode) is treated conservatively.
            if duration >= 2_700, trackNumber <= 0, !lowerMediaType.contains("music") {
                return .spokenAudio
            }
            return .music
        }

        // 7. Explicit isMusicApp from non-browser native players
        if rawIsMusicApp == true, !identifiers.isEmpty {
            return .music
        }

        // 8. Same-item diff fallback
        if let previousSameItemKind {
            return previousSameItemKind
        }

        // 9. Conservative default: unknown (controllable in expanded view, hidden in collapsed wings)
        return .unknown
    }

    nonisolated static func runAdapterSelfTest(resources: MediaRemoteResources? = MediaRemoteResources.locate()) -> Int32 {
        guard let resources else { return 2 }
        let output = Pipe()
        let firstOutput = DispatchSemaphore(value: 0)
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        task.arguments = [
            resources.script.path,
            resources.framework.path,
            "stream",
            "--no-artwork"
        ]
        task.standardOutput = output
        task.standardError = FileHandle.nullDevice
        output.fileHandleForReading.readabilityHandler = { handle in
            guard !handle.availableData.isEmpty else { return }
            firstOutput.signal()
        }
        do {
            try task.run()
            let received = firstOutput.wait(timeout: .now() + 3) == .success
            output.fileHandleForReading.readabilityHandler = nil
            if task.isRunning {
                task.terminate()
                let deadline = Date().addingTimeInterval(1)
                while task.isRunning, Date() < deadline {
                    Thread.sleep(forTimeInterval: 0.02)
                }
                if task.isRunning { kill(task.processIdentifier, SIGKILL) }
            }
            return received ? 0 : 1
        } catch {
            output.fileHandleForReading.readabilityHandler = nil
            return 3
        }
    }

    private nonisolated static func nonempty(_ value: String?, fallback: String) -> String {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return fallback
        }
        return value
    }

    private nonisolated static func nonemptyIdentifier(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        return value
    }

    private nonisolated static func string(_ value: Any?) -> String? {
        if let string = value as? String { return string }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    private nonisolated static func optionalBoolean(_ value: Any?) -> Bool? {
        guard let value, !(value is NSNull) else { return nil }
        if let number = value as? NSNumber { return number.boolValue }
        if let text = value as? String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if ["true", "1", "yes"].contains(trimmed) { return true }
            if ["false", "0", "no"].contains(trimmed) { return false }
        }
        return nil
    }

    private nonisolated static func decodeArtworkData(_ encoded: String?) -> Data? {
        guard let encoded else { return nil }
        // Base64 is roughly 4/3 of its decoded size. Reject pathological
        // metadata before allocating the decoded buffer or constructing an
        // NSImage/SHA digest.
        let maximumEncodedBytes = ((maximumArtworkBytes + 2) / 3) * 4 + 4_096
        guard encoded.utf8.count <= maximumEncodedBytes,
              let data = Data(base64Encoded: encoded, options: .ignoreUnknownCharacters),
              data.count <= maximumArtworkBytes
        else { return nil }
        return data
    }

    private nonisolated static let hexDigits: [Character] = [
        "0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "a", "b", "c", "d", "e", "f"
    ]

    private nonisolated static func artworkDigest(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        var hex = ""
        hex.reserveCapacity(64)
        for byte in digest {
            hex.append(hexDigits[Int(byte >> 4)])
            hex.append(hexDigits[Int(byte & 0x0F)])
        }
        return hex
    }

    private nonisolated static func displayArtwork(from data: Data) -> NSImage? {
        // Headless diagnostics do not create NSApplication. Constructing an
        // NSImage from a CGImage would make AppKit register a GUI process and
        // abort in restricted shells; the live app still uses the eagerly
        // decoded thumbnail path below.
        guard isGUIProcess.withLock({ $0 }) else { return NSImage(data: data) }
        guard let source = CGImageSourceCreateWithData(data as CFData, [
            kCGImageSourceShouldCache: false
        ] as CFDictionary),
        let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 512,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary)
        else { return nil }
        return NSImage(
            cgImage: thumbnail,
            size: NSSize(width: thumbnail.width, height: thumbnail.height)
        )
    }

    private nonisolated static func cachedAccent(
        artworkData: Data?,
        artworkIdentifier: String?,
        fallback: MediaAccent
    ) -> MediaAccent {
        guard let artworkData, let artworkIdentifier else { return fallback }
        let key = artworkIdentifier as NSString
        if let cached = accentCache.object(forKey: key) {
            return cached.value?.mixed(with: fallback, otherFraction: 0.12) ?? fallback
        }

        let extracted = autoreleasepool {
            MediaAccent.dominant(from: artworkData)
        }
        // Cache failures too so malformed artwork is never decoded repeatedly.
        accentCache.setObject(MediaAccentBox(extracted), forKey: key)
        return extracted?.mixed(with: fallback, otherFraction: 0.12) ?? fallback
    }

    private nonisolated static func number(_ value: Any?) -> Double {
        if let number = value as? NSNumber { return number.doubleValue }
        if let text = value as? String { return Double(text) ?? 0 }
        return 0
    }

    private nonisolated static func boolean(_ value: Any?) -> Bool {
        if let number = value as? NSNumber { return number.boolValue }
        if let text = value as? String { return (text as NSString).boolValue }
        return false
    }

    private nonisolated static func sourceNamespace(
        bundleIdentifier: String,
        parentBundleIdentifier: String,
        fallback: String
    ) -> String {
        let identifiers = [bundleIdentifier, parentBundleIdentifier]
            .map { $0.lowercased() }

        if identifiers.contains(where: { $0.contains("spotify") }) {
            return "application:spotify"
        }
        if identifiers.contains(where: { $0.contains("com.apple.music") }) {
            return "application:apple-music"
        }

        let browserFamilies: [(tokens: [String], namespace: String)] = [
            (["chrome", "chromium"], "browser:chrome"),
            (["safari"], "browser:safari"),
            (["firefox"], "browser:firefox"),
            (["opera"], "browser:opera"),
            (["arc", "thebrowser"], "browser:arc")
        ]
        for family in browserFamilies where identifiers.contains(where: { identifier in
            family.tokens.contains(where: identifier.contains)
        }) {
            return family.namespace
        }

        return nonemptyIdentifier(bundleIdentifier)
            ?? nonemptyIdentifier(parentBundleIdentifier)
            ?? fallback
    }

    private nonisolated static func sourceName(
        bundleIdentifier: String,
        parentBundleIdentifier: String
    ) -> String {
        let identifiers = [bundleIdentifier, parentBundleIdentifier].map { $0.lowercased() }
        let knownYouTubeMusicIDs = [
            "com.google.chrome.app.cinhimbnkkaeohfgghhklpknlkffjgod",
            "com.google.youtube.music",
            "youtubemusic",
            "youtube.music"
        ]
        if identifiers.contains(where: { identifier in
            knownYouTubeMusicIDs.contains(where: identifier.contains)
        }) {
            return "YouTube Music"
        }

        if identifiers.contains(where: { $0.contains("spotify") }) { return "Spotify" }
        if identifiers.contains(where: { $0.contains("com.apple.music") }) { return "Apple Music" }
        if identifiers.contains(where: { $0.contains("com.apple.podcasts") }) { return "Apple Podcasts" }
        if identifiers.contains(where: { $0.contains("com.apple.tv") }) { return "Apple TV" }

        return "미디어 제어"
    }
}
