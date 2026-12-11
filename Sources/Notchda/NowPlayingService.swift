import AppKit
import Observation
import CryptoKit
import Darwin
import Foundation
import os
import ImageIO
import SwiftUI

nonisolated enum NowPlayingAvailability: Equatable, Sendable {
    case starting
    case ready
    case unavailable(String)
}

/// RGB stored as values so SwiftUI can interpolate album colours without
/// rerunning artwork analysis in the waveform animation timeline.
nonisolated struct MediaAccent: Equatable, Sendable {
    let red: Double
    let green: Double
    let blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = min(max(red, 0), 1)
        self.green = min(max(green, 0), 1)
        self.blue = min(max(blue, 0), 1)
    }

    var color: Color {
        Color(red: red, green: green, blue: blue)
    }

    static func fallback(for sourceName: String) -> MediaAccent {
        switch sourceName.lowercased() {
        case let source where source.contains("youtube"):
            MediaAccent(red: 1.00, green: 0.23, blue: 0.31)
        case let source where source.contains("spotify"):
            MediaAccent(red: 0.12, green: 0.84, blue: 0.38)
        case let source where source.contains("apple music"):
            MediaAccent(red: 0.98, green: 0.29, blue: 0.48)
        default:
            MediaAccent(red: 0.39, green: 0.82, blue: 1.00)
        }
    }

    func mixed(with other: MediaAccent, otherFraction: Double) -> MediaAccent {
        let fraction = min(max(otherFraction, 0), 1)
        return MediaAccent(
            red: red * (1 - fraction) + other.red * fraction,
            green: green * (1 - fraction) + other.green * fraction,
            blue: blue * (1 - fraction) + other.blue * fraction
        )
    }

    /// Produces a representative colour from a bounded ImageIO thumbnail.
    /// Hue bucketing keeps black/white cover backgrounds from washing out a
    /// smaller but visually defining album colour.
    static func dominant(from artworkData: Data) -> MediaAccent? {
        guard !artworkData.isEmpty, artworkData.count <= 8 * 1_024 * 1_024,
              let source = CGImageSourceCreateWithData(artworkData as CFData, [
                kCGImageSourceShouldCache: false
              ] as CFDictionary),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 24,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary)
        else { return nil }

        let width = 24
        let height = 24
        let bytesPerPixel = 4
        let bytesPerRow = width * bytesPerPixel
        var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue
            | CGImageAlphaInfo.premultipliedLast.rawValue
        let rendered = pixels.withUnsafeMutableBytes { storage -> Bool in
            guard let context = CGContext(
                data: storage.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(thumbnail, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard rendered else { return nil }

        struct Bucket {
            var score = 0.0
            var red = 0.0
            var green = 0.0
            var blue = 0.0
            var samples = 0
        }

        var hueBuckets = Array(repeating: Bucket(), count: 18)
        var neutral = Bucket()

        for pixelIndex in 0..<(width * height) {
            let index = pixelIndex * bytesPerPixel
            let alpha = Double(pixels[index + 3]) / 255
            guard alpha > 0.45 else { continue }

            // The bitmap is premultiplied RGBA; recover the original colour
            // so translucent artwork edges are not classified as black.
            let red = min(Double(pixels[index]) / 255 / alpha, 1)
            let green = min(Double(pixels[index + 1]) / 255 / alpha, 1)
            let blue = min(Double(pixels[index + 2]) / 255 / alpha, 1)
            let maximum = max(red, green, blue)
            let minimum = min(red, green, blue)
            let chroma = maximum - minimum
            let saturation = maximum > 0 ? chroma / maximum : 0
            let luminance = 0.2126 * red + 0.7152 * green + 0.0722 * blue
            guard maximum > 0.075 else { continue }

            let x = Double(pixelIndex % width) / Double(width - 1)
            let y = Double(pixelIndex / width) / Double(height - 1)
            let edgeDistance = max(abs(x - 0.5), abs(y - 0.5)) * 2
            let centerWeight = 1 - 0.25 * min(edgeDistance, 1)
            let midtoneWeight = 0.62
                + 0.38 * (1 - min(abs(luminance - 0.52) / 0.52, 1))

            if saturation >= 0.16, chroma > 0 {
                let hue: Double
                if maximum == red {
                    hue = ((green - blue) / chroma).truncatingRemainder(dividingBy: 6) / 6
                } else if maximum == green {
                    hue = ((blue - red) / chroma + 2) / 6
                } else {
                    hue = ((red - green) / chroma + 4) / 6
                }
                let normalizedHue = hue < 0 ? hue + 1 : hue
                let bucketIndex = min(
                    Int(normalizedHue * Double(hueBuckets.count)),
                    hueBuckets.count - 1
                )
                let weight = alpha * centerWeight * midtoneWeight
                    * (0.18 + 0.82 * saturation * saturation)
                hueBuckets[bucketIndex].score += weight
                hueBuckets[bucketIndex].red += red * weight
                hueBuckets[bucketIndex].green += green * weight
                hueBuckets[bucketIndex].blue += blue * weight
                hueBuckets[bucketIndex].samples += 1
            } else {
                let brightPenalty = maximum > 0.96 ? 0.12 : 0.36
                let weight = alpha * centerWeight * midtoneWeight * brightPenalty
                neutral.score += weight
                neutral.red += red * weight
                neutral.green += green * weight
                neutral.blue += blue * weight
                neutral.samples += 1
            }
        }

        let neighborhoodScore: (Int) -> Double = { index in
            (-1...1).reduce(0) { partial, offset in
                let neighbor = (index + offset + hueBuckets.count) % hueBuckets.count
                return partial + hueBuckets[neighbor].score
            }
        }
        let winningIndex = hueBuckets.indices.max { lhs, rhs in
            neighborhoodScore(lhs) < neighborhoodScore(rhs)
        }
        var chromatic = Bucket()
        if let winningIndex {
            for offset in -1...1 {
                let index = (winningIndex + offset + hueBuckets.count) % hueBuckets.count
                let bucket = hueBuckets[index]
                chromatic.score += bucket.score
                chromatic.red += bucket.red
                chromatic.green += bucket.green
                chromatic.blue += bucket.blue
                chromatic.samples += bucket.samples
            }
        }
        if chromatic.samples >= 12, chromatic.score >= 0.75 {
            return polished(
                red: chromatic.red / chromatic.score,
                green: chromatic.green / chromatic.score,
                blue: chromatic.blue / chromatic.score,
                minimumSaturation: 0.48
            )
        }
        guard neutral.samples >= 24, neutral.score >= 0.5 else { return nil }
        return polished(
            red: neutral.red / neutral.score,
            green: neutral.green / neutral.score,
            blue: neutral.blue / neutral.score,
            minimumSaturation: 0
        )
    }

    private static func polished(
        red: Double,
        green: Double,
        blue: Double,
        minimumSaturation: Double
    ) -> MediaAccent {
        let maximum = max(red, green, blue)
        let minimum = min(red, green, blue)
        let chroma = maximum - minimum
        let saturation = maximum > 0 ? chroma / maximum : 0
        let hue: Double
        if chroma == 0 {
            hue = 0
        } else if maximum == red {
            let raw = ((green - blue) / chroma).truncatingRemainder(dividingBy: 6) / 6
            hue = raw < 0 ? raw + 1 : raw
        } else if maximum == green {
            hue = ((blue - red) / chroma + 2) / 6
        } else {
            hue = ((red - green) / chroma + 4) / 6
        }

        let adjustedSaturation = min(max(saturation * 1.08, minimumSaturation), 0.88)
        let adjustedValue = min(max(maximum * 1.06, 0.72), 0.96)
        let sector = hue * 6
        let sectorIndex = Int(floor(sector)) % 6
        let fraction = sector - floor(sector)
        let p = adjustedValue * (1 - adjustedSaturation)
        let q = adjustedValue * (1 - fraction * adjustedSaturation)
        let t = adjustedValue * (1 - (1 - fraction) * adjustedSaturation)
        let rgb: (Double, Double, Double)
        switch sectorIndex {
        case 0: rgb = (adjustedValue, t, p)
        case 1: rgb = (q, adjustedValue, p)
        case 2: rgb = (p, adjustedValue, t)
        case 3: rgb = (p, q, adjustedValue)
        case 4: rgb = (t, p, adjustedValue)
        default: rgb = (adjustedValue, p, q)
        }
        return MediaAccent(red: rgb.0, green: rgb.1, blue: rgb.2)
    }
}

/// Immutable snapshot; the `NSImage` artwork is never mutated after decoding.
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

private nonisolated final class MediaAccentBox: NSObject {
    let value: MediaAccent?

    init(_ value: MediaAccent?) {
        self.value = value
    }
}

nonisolated struct MediaRemoteResources: Sendable {
    let script: URL
    let framework: URL
    let testClient: URL?

    static func locate(bundle: Bundle = .main) -> MediaRemoteResources? {
        if let resources = bundle.resourceURL {
            let directory = resources.appendingPathComponent("MediaRemoteAdapter", isDirectory: true)
            if let located = bundledResources(in: directory) { return located }
        }

        // SwiftPM command-line builds do not have an app resource directory.
        // Keep diagnostics usable from the source tree without affecting the
        // paths used by the packaged application.
        let sourceRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let script = sourceRoot
            .appendingPathComponent("Vendor/MediaRemoteAdapter/mediaremote-adapter.pl")
        let buildDirectory = sourceRoot
            .appendingPathComponent(".build/mediaremote-adapter", isDirectory: true)
        let framework = buildDirectory
            .appendingPathComponent("MediaRemoteAdapter.framework", isDirectory: true)
        guard FileManager.default.isReadableFile(atPath: script.path),
              FileManager.default.isReadableFile(
                atPath: framework.appendingPathComponent("MediaRemoteAdapter").path
              )
        else { return nil }

        let testClient = buildDirectory.appendingPathComponent("MediaRemoteAdapterTestClient")
        return MediaRemoteResources(
            script: script,
            framework: framework,
            testClient: FileManager.default.isExecutableFile(atPath: testClient.path) ? testClient : nil
        )
    }

    private static func bundledResources(in directory: URL) -> MediaRemoteResources? {
        let script = directory.appendingPathComponent("mediaremote-adapter.pl")
        let framework = directory.appendingPathComponent("MediaRemoteAdapter.framework", isDirectory: true)
        guard FileManager.default.isReadableFile(atPath: script.path),
              FileManager.default.isReadableFile(
                atPath: framework.appendingPathComponent("MediaRemoteAdapter").path
              )
        else { return nil }

        let testClient = directory.appendingPathComponent("MediaRemoteAdapterTestClient")
        return MediaRemoteResources(
            script: script,
            framework: framework,
            testClient: FileManager.default.isExecutableFile(atPath: testClient.path) ? testClient : nil
        )
    }
}

@Observable
final class NowPlayingService {
    /// Set once the app has launched its GUI; decoding may then use AppKit.
    nonisolated static let isGUIProcess = OSAllocatedUnfairLock(initialState: false)

    private nonisolated static let maximumArtworkBytes = 8 * 1_024 * 1_024
    // NSCache is internally synchronized.
    private nonisolated(unsafe) static let accentCache: NSCache<NSString, MediaAccentBox> = {
        let cache = NSCache<NSString, MediaAccentBox>()
        cache.countLimit = 64
        return cache
    }()

    private(set) var track: NowPlayingTrack? {
        didSet {
            trackRevision &+= 1
            updateCompactPresentation(for: track)
        }
    }
    private(set) var compactTrack: NowPlayingTrack? {
        didSet { compactTrackRevision &+= 1 }
    }
    /// Increments on every assignment of `track`; `NowPlayingTrack` is not Equatable.
    private(set) var trackRevision = 0
    /// Increments on every assignment of `compactTrack`.
    private(set) var compactTrackRevision = 0
    private(set) var showsCompactMusicOrnament = false
    private(set) var availability: NowPlayingAvailability = .starting
    private(set) var activeItemIdentifier: String?
    private(set) var transportRevision = 0

    @ObservationIgnored private var sourceOrnamentPolicies: [String: MediaSourceOrnamentPolicy] = [:]

    private enum RemoteCommand: Int {
        case play = 0
        case pause = 1
        case next = 4
        case previous = 5
    }

    nonisolated struct StreamEnvelope {
        let isDiff: Bool
        let payload: [String: Any]
    }

    private let resources: MediaRemoteResources?
    private let presentationCoordinator: MediaPresentationCoordinator
    // Transport must never wait behind slower work. Seek shares this serial
    // queue with next/previous so commands run in the order they were issued.
    private let transportQueue = DispatchQueue(
        label: "app.notchda.mediaremote.transport",
        qos: .userInteractive
    )
    @ObservationIgnored private var stream: MediaRemoteStream?
    @ObservationIgnored private var restartTask: Task<Void, Never>?
    @ObservationIgnored private var compactTrackClearTask: Task<Void, Never>?
    @ObservationIgnored private var artworkTask: Task<Void, Never>?
    @ObservationIgnored private var artworkRefreshTarget: String?
    @ObservationIgnored private var shouldRun = false
    @ObservationIgnored private var restartAttempt = 0
    @ObservationIgnored private var rawTrack: NowPlayingTrack?

    var isPlaying: Bool {
        (track?.isPlaying == true || (track?.playbackRate ?? 0) > 0)
            || (compactTrack?.isPlaying == true || (compactTrack?.playbackRate ?? 0) > 0)
            || (rawTrack?.isPlaying == true || (rawTrack?.playbackRate ?? 0) > 0)
    }

    init(
        resources: MediaRemoteResources? = MediaRemoteResources.locate(),
        autoStart: Bool = true,
        presentationCoordinator: MediaPresentationCoordinator = MediaPresentationCoordinator()
    ) {
        self.resources = resources
        self.presentationCoordinator = presentationCoordinator
        presentationCoordinator.onCommit = { [weak self] track in
            self?.track = track
        }
        if autoStart {
            DispatchQueue.main.async { [weak self] in self?.start() }
        }
    }

    deinit {
        restartTask?.cancel()
        compactTrackClearTask?.cancel()
        artworkTask?.cancel()
        stream?.stop()
    }

    func updateSourceOrnamentPolicies(_ policies: [String: MediaSourceOrnamentPolicy]) {
        guard sourceOrnamentPolicies != policies else { return }
        sourceOrnamentPolicies = policies
        updateCompactPresentation(for: track)
    }

    func applySnapshotForTesting(_ snapshot: NowPlayingTrack?) {
        rawTrack = snapshot
        activeItemIdentifier = snapshot?.logicalIdentifier
        track = snapshot
    }

    func skipBackward(_ seconds: TimeInterval = 15) {
        guard let currentTrack = track, currentTrack.duration > 0 else { return }
        let target = max(0, currentTrack.elapsed(at: Date()) - seconds)
        seek(to: target)
    }

    func skipForward(_ seconds: TimeInterval = 15) {
        guard let currentTrack = track, currentTrack.duration > 0 else { return }
        let target = min(currentTrack.duration, currentTrack.elapsed(at: Date()) + seconds)
        seek(to: target)
    }

    func ornamentPolicy(for track: NowPlayingTrack) -> MediaSourceOrnamentPolicy {
        sourceOrnamentPolicies[track.sourcePolicyKey] ?? .automatic
    }

    func shouldShowCompactMusicOrnament(for track: NowPlayingTrack?) -> Bool {
        guard let track, track.isPlaying else { return false }
        let policy = ornamentPolicy(for: track)
        return track.showsCompactMusicOrnament(policy: policy)
    }

    private func updateCompactPresentation(for track: NowPlayingTrack?) {
        compactTrackClearTask?.cancel()
        compactTrackClearTask = nil

        if let track, shouldShowCompactMusicOrnament(for: track) {
            // Strip any inherited cover from a previous non-matching item if needed
            compactTrack = track
            showsCompactMusicOrnament = true
            return
        }

        showsCompactMusicOrnament = false

        // When switching from a music track to a non-music item (or when the user
        // hides ornaments for the current source), drop compactTrack immediately so
        // the previous song's cover and classification never linger in the wings.
        if let track {
            let policyAllowsOrnament = ornamentPolicy(for: track).resolvesMusicOrnament(for: track.contentKind)
            if !policyAllowsOrnament {
                compactTrack = nil
                return
            }
        }

        // Retain an existing playing music card just long enough for the 0.30 s
        // centered wing collapse when pausing/stopping.
        guard compactTrack != nil else { return }
        if let track { compactTrack = track }
        compactTrackClearTask = runAfter(0.34) { [weak self] in
            self?.compactTrack = nil
            self?.compactTrackClearTask = nil
        }
    }

    func start() {
        shouldRun = true
        guard stream == nil else { return }
        launchStream()
    }

    func restart() {
        stopStream()
        shouldRun = true
        launchStream()
    }

    func stop() {
        shouldRun = false
        stopStream()
    }

    private func stopStream() {
        cancelArtworkRecovery()
        restartTask?.cancel()
        restartTask = nil
        stream?.stop()
        stream = nil
    }

    func setAnimationPreviewPlaying(_ playing: Bool) {
        if playing {
            setAnimationPreviewTrack(0)
        } else {
            rawTrack = nil
            activeItemIdentifier = nil
            presentationCoordinator.reset(to: nil)
        }
        availability = .ready
    }

    /// Deterministic, network-free tracks used by --animation-demo to inspect
    /// replacement motion and album-colour interpolation frame by frame.
    func setAnimationPreviewTrack(
        _ index: Int,
        artworkAvailable: Bool = true,
        contentKind: MediaContentKind = .music
    ) {
        let samples: [(String, String, MediaAccent, String, String)] = [
            (
                "Midnight Drive",
                "Luna Harbor",
                MediaAccent(red: 0.32, green: 0.54, blue: 0.96),
                MediaSourceIconResolver.youTubeMusicBundleIdentifier,
                "YouTube Music"
            ),
            (
                "Afterglow",
                "Paper Satellites",
                MediaAccent(red: 0.96, green: 0.42, blue: 0.22),
                "com.spotify.client",
                "Spotify"
            ),
            (
                "Glass Garden",
                "Mellow Current",
                MediaAccent(red: 0.30, green: 0.88, blue: 0.62),
                "com.apple.Music",
                "Apple Music"
            )
        ]
        let normalizedIndex = (index % samples.count + samples.count) % samples.count
        let sample = samples[normalizedIndex]
        let previewTrack = NowPlayingTrack(
            transitionIdentifier: [
                "notchda-animation-preview-\(normalizedIndex)",
                artworkAvailable ? "artwork" : "no-artwork",
                contentKind.rawValue
            ].joined(separator: "-"),
            logicalIdentifier: "notchda-animation-preview-\(normalizedIndex)",
            artworkIdentifier: artworkAvailable
                ? "notchda-animation-artwork-\(normalizedIndex)"
                : nil,
            title: sample.0,
            artist: sample.1,
            album: "UI Diagnostics",
            bundleIdentifier: sample.3,
            parentBundleIdentifier: "",
            sourceName: sample.4,
            contentKind: contentKind,
            rawMediaType: contentKind == .music ? "kMRMediaRemoteMediaTypeMusic" : "kMRMediaRemoteNowPlayingInfoTypeVideo",
            rawIsMusicApp: contentKind == .music,
            isPlaying: true,
            duration: 180,
            elapsedTime: 30 + TimeInterval(normalizedIndex * 24),
            timestamp: Date(),
            playbackRate: 1,
            artworkData: nil,
            artwork: artworkAvailable
                ? Self.previewArtwork(accent: sample.2, variant: normalizedIndex)
                : nil,
            artworkIsInherited: false,
            accent: sample.2
        )
        rawTrack = previewTrack
        activeItemIdentifier = previewTrack.logicalIdentifier
        presentationCoordinator.receive(previewTrack)
        availability = .ready
    }

    func setAnimationPreviewTransientAbsence() {
        rawTrack = nil
        activeItemIdentifier = nil
        presentationCoordinator.receive(nil)
    }

    private static func previewArtwork(accent: MediaAccent, variant: Int) -> NSImage {
        let size = NSSize(width: 160, height: 160)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor(calibratedWhite: 0.055, alpha: 1).setFill()
        NSBezierPath(rect: NSRect(origin: .zero, size: size)).fill()

        let colour = NSColor(
            calibratedRed: accent.red,
            green: accent.green,
            blue: accent.blue,
            alpha: 1
        )
        colour.setFill()
        let inset = CGFloat(24 + variant * 8)
        NSBezierPath(
            roundedRect: NSRect(x: inset, y: inset, width: 160 - inset * 2, height: 160 - inset * 2),
            xRadius: variant == 1 ? 18 : 48,
            yRadius: variant == 1 ? 18 : 48
        ).fill()

        NSColor.white.withAlphaComponent(0.82).setFill()
        let markSize = CGFloat(18 + variant * 4)
        NSBezierPath(
            ovalIn: NSRect(
                x: (160 - markSize) / 2,
                y: (160 - markSize) / 2,
                width: markSize,
                height: markSize
            )
        ).fill()
        image.unlockFocus()
        return image
    }

    func togglePlayPause() {
        guard let track = rawTrack else { return }
        let shouldPlay = !track.isPlaying
        let updated = track.settingPlayback(shouldPlay)
        rawTrack = updated
        presentationCoordinator.receive(updated)
        send(shouldPlay ? .play : .pause)
    }

    func previousTrack() {
        guard rawTrack != nil else { return }
        transportRevision &+= 1
        send(.previous)
    }

    func nextTrack() {
        guard rawTrack != nil else { return }
        transportRevision &+= 1
        send(.next)
    }

    func controlsMatch(_ displayedTrack: NowPlayingTrack) -> Bool {
        displayedTrack.logicalIdentifier == activeItemIdentifier
    }

    func seek(to seconds: TimeInterval) {
        guard let rawTrack else { return }
        let clamped = max(0, min(seconds, rawTrack.duration > 0 ? rawTrack.duration : seconds))
        let updated = NowPlayingTrack(
            transitionIdentifier: rawTrack.transitionIdentifier,
            logicalIdentifier: rawTrack.logicalIdentifier,
            artworkIdentifier: rawTrack.artworkIdentifier,
            title: rawTrack.title,
            artist: rawTrack.artist,
            album: rawTrack.album,
            bundleIdentifier: rawTrack.bundleIdentifier,
            parentBundleIdentifier: rawTrack.parentBundleIdentifier,
            sourceName: rawTrack.sourceName,
            contentKind: rawTrack.contentKind,
            rawMediaType: rawTrack.rawMediaType,
            rawIsMusicApp: rawTrack.rawIsMusicApp,
            supportsFastForward15Seconds: rawTrack.supportsFastForward15Seconds,
            supportsRewind15Seconds: rawTrack.supportsRewind15Seconds,
            isPlaying: rawTrack.isPlaying,
            duration: rawTrack.duration,
            elapsedTime: clamped,
            timestamp: Date(),
            playbackRate: rawTrack.playbackRate,
            artworkData: rawTrack.artworkData,
            artwork: rawTrack.artwork,
            artworkIsInherited: rawTrack.artworkIsInherited,
            accent: rawTrack.accent
        )
        self.rawTrack = updated
        presentationCoordinator.receive(updated)

        guard let resources else { return }
        let microseconds = Int64((clamped * 1_000_000).rounded())
        transportQueue.async {
            _ = MediaRemoteProcess.runBlocking(resources, ["seek", String(microseconds)])
        }
    }

    private func launchStream() {
        guard shouldRun else { return }
        guard let resources else {
            availability = .unavailable("Now Playing 구성 요소를 찾을 수 없어요")
            return
        }
        availability = .starting

        // Callbacks from a replaced stream are ignored by identity.
        let newStream = MediaRemoteStream(
            resources: resources,
            onTrack: { [weak self] source, track in
                guard let self, self.stream === source else { return }
                self.restartAttempt = 0
                self.availability = .ready
                self.receiveRawTrack(track)
            },
            onExit: { [weak self] source, status in
                guard let self, self.stream === source else { return }
                self.stream = nil
                guard self.shouldRun else { return }
                self.availability = .unavailable("Now Playing 연결이 종료됐어요 (코드 \(status))")
                self.scheduleRestart()
            }
        )
        do {
            try newStream.start()
            stream = newStream
        } catch {
            availability = .unavailable("Now Playing을 시작할 수 없어요")
            scheduleRestart()
        }
    }

    private func scheduleRestart() {
        guard shouldRun else { return }
        restartTask?.cancel()
        let delay = min(pow(2, Double(restartAttempt)), 15)
        restartAttempt = min(restartAttempt + 1, 4)
        restartTask = runAfter(delay) { [weak self] in
            guard let self, self.shouldRun, self.stream == nil else { return }
            self.launchStream()
        }
    }

    private func receiveRawTrack(_ incomingTrack: NowPlayingTrack?) {
        rawTrack = incomingTrack
        activeItemIdentifier = incomingTrack?.logicalIdentifier
        presentationCoordinator.receive(incomingTrack)
        updateArtworkRecovery(for: incomingTrack)
    }

    /// Some players publish a track before its artwork. Poll a one-shot
    /// snapshot with backoff until the cover arrives or the track changes.
    private func updateArtworkRecovery(for track: NowPlayingTrack?) {
        guard let track, track.artwork == nil || track.artworkIsInherited else {
            cancelArtworkRecovery()
            return
        }
        guard let resources, artworkRefreshTarget != track.logicalIdentifier else { return }

        cancelArtworkRecovery()
        let target = track.logicalIdentifier
        artworkRefreshTarget = target
        artworkTask = Task { [weak self] in
            for delay in [0.08, 0.18, 0.42, 0.90, 1.80] {
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled else { return }
                let outcome = await MediaRemoteProcess.run(resources, ["get", "--micros"])
                guard let self, !Task.isCancelled,
                      let current = self.rawTrack, current.logicalIdentifier == target
                else { return }
                if outcome.status == 0,
                   let refreshed = (try? Self.decodeSnapshotData(outcome.output)) ?? nil,
                   refreshed.logicalIdentifier == target,
                   refreshed.artwork != nil {
                    let enriched = current.settingArtwork(from: refreshed)
                    self.rawTrack = enriched
                    self.activeItemIdentifier = enriched.logicalIdentifier
                    self.presentationCoordinator.receive(enriched)
                    self.artworkTask = nil
                    return
                }
            }
            // Not marked exhausted: a later revision of the same item may
            // start a fresh bounded recovery when the player publishes artwork.
            self?.artworkRefreshTarget = nil
        }
    }

    private func cancelArtworkRecovery() {
        artworkTask?.cancel()
        artworkTask = nil
        artworkRefreshTarget = nil
    }

    private func send(_ command: RemoteCommand) {
        guard let resources else { return }
        transportQueue.async {
            _ = MediaRemoteProcess.runBlocking(resources, ["send", String(command.rawValue)])
        }
    }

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
