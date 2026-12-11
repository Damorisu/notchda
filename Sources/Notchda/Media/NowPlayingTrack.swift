import AppKit
import Observation
import CryptoKit
import Darwin
import Foundation
import os
import ImageIO
import SwiftUI

nonisolated struct NowPlayingTrack: @unchecked Sendable {
    /// Stable across elapsed-time and play/pause updates; changes only when
    /// the visible song changes.
    let transitionIdentifier: String
    let logicalIdentifier: String
    let artworkIdentifier: String?
    let title: String
    let artist: String
    let album: String
    let bundleIdentifier: String
    let parentBundleIdentifier: String
    let sourceName: String
    let contentKind: MediaContentKind
    let rawMediaType: String?
    let rawIsMusicApp: Bool?
    let supportsFastForward15Seconds: Bool
    let supportsRewind15Seconds: Bool
    let isPlaying: Bool
    let duration: TimeInterval
    let elapsedTime: TimeInterval
    let timestamp: Date?
    let playbackRate: Double
    let artworkData: Data?
    let artwork: NSImage?
    let artworkIsInherited: Bool
    let accent: MediaAccent

    init(
        transitionIdentifier: String,
        logicalIdentifier: String,
        artworkIdentifier: String?,
        title: String,
        artist: String,
        album: String,
        bundleIdentifier: String,
        parentBundleIdentifier: String,
        sourceName: String,
        contentKind: MediaContentKind = .music,
        rawMediaType: String? = nil,
        rawIsMusicApp: Bool? = nil,
        supportsFastForward15Seconds: Bool = false,
        supportsRewind15Seconds: Bool = false,
        isPlaying: Bool,
        duration: TimeInterval,
        elapsedTime: TimeInterval,
        timestamp: Date?,
        playbackRate: Double,
        artworkData: Data?,
        artwork: NSImage?,
        artworkIsInherited: Bool,
        accent: MediaAccent
    ) {
        self.transitionIdentifier = transitionIdentifier
        self.logicalIdentifier = logicalIdentifier
        self.artworkIdentifier = artworkIdentifier
        self.title = title
        self.artist = artist
        self.album = album
        self.bundleIdentifier = bundleIdentifier
        self.parentBundleIdentifier = parentBundleIdentifier
        self.sourceName = sourceName
        self.contentKind = contentKind
        self.rawMediaType = rawMediaType
        self.rawIsMusicApp = rawIsMusicApp
        self.supportsFastForward15Seconds = supportsFastForward15Seconds
        self.supportsRewind15Seconds = supportsRewind15Seconds
        self.isPlaying = isPlaying
        self.duration = duration
        self.elapsedTime = elapsedTime
        self.timestamp = timestamp
        self.playbackRate = playbackRate
        self.artworkData = artworkData
        self.artwork = artwork
        self.artworkIsInherited = artworkIsInherited
        self.accent = accent
    }

    var sourcePolicyKey: String {
        let bundle = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        if !bundle.isEmpty { return bundle }
        let parent = parentBundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        if !parent.isEmpty { return parent }
        if sourceName != "미디어 제어", !sourceName.isEmpty {
            return sourceName
        }
        return "default"
    }

    func showsCompactMusicOrnament(policy: MediaSourceOrnamentPolicy = .automatic) -> Bool {
        policy.resolvesMusicOrnament(for: contentKind)
    }

    func elapsed(at date: Date = Date()) -> TimeInterval {
        var value = elapsedTime
        if isPlaying, playbackRate > 0, let timestamp {
            value += max(0, date.timeIntervalSince(timestamp)) * playbackRate
        }
        if duration > 0 { value = min(value, duration) }
        return max(0, value)
    }

    func settingPlayback(_ playing: Bool) -> NowPlayingTrack {
        NowPlayingTrack(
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
            rawMediaType: rawMediaType,
            rawIsMusicApp: rawIsMusicApp,
            supportsFastForward15Seconds: supportsFastForward15Seconds,
            supportsRewind15Seconds: supportsRewind15Seconds,
            isPlaying: playing,
            duration: duration,
            elapsedTime: elapsed(),
            timestamp: Date(),
            playbackRate: playing ? max(playbackRate, 1) : 0,
            artworkData: artworkData,
            artwork: artwork,
            artworkIsInherited: artworkIsInherited,
            accent: accent
        )
    }

    func discardingInheritedArtwork() -> NowPlayingTrack {
        guard artworkIsInherited else { return self }
        return NowPlayingTrack(
            transitionIdentifier: [
                logicalIdentifier,
                title,
                artist,
                album,
                "no-artwork"
            ].joined(separator: "\u{1D}"),
            logicalIdentifier: logicalIdentifier,
            artworkIdentifier: nil,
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
            elapsedTime: elapsed(),
            timestamp: timestamp,
            playbackRate: playbackRate,
            artworkData: nil,
            artwork: nil,
            artworkIsInherited: false,
            accent: .fallback(for: sourceName)
        )
    }
}

