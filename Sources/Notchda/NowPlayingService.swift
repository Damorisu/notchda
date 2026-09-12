import AppKit
import Combine
import CryptoKit
import Darwin
import Foundation
import ImageIO
import SwiftUI

enum NowPlayingAvailability: Equatable {
    case starting
    case ready
    case unavailable(String)
}

/// RGB stored as values so SwiftUI can interpolate album colours without
/// rerunning artwork analysis in the waveform animation timeline.
struct MediaAccent: Equatable, Sendable {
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

struct NowPlayingTrack {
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
    let isPlaying: Bool
    let duration: TimeInterval
    let elapsedTime: TimeInterval
    let timestamp: Date?
    let playbackRate: Double
    let artworkData: Data?
    let artwork: NSImage?
    let artworkIsInherited: Bool
    let accent: MediaAccent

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

private final class MediaAccentBox: NSObject {
    let value: MediaAccent?

    init(_ value: MediaAccent?) {
        self.value = value
    }
}

struct MediaRemoteResources {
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

final class NowPlayingService: ObservableObject {
    private static let maximumArtworkBytes = 8 * 1_024 * 1_024
    private static let accentCache: NSCache<NSString, MediaAccentBox> = {
        let cache = NSCache<NSString, MediaAccentBox>()
        cache.countLimit = 64
        return cache
    }()

    @Published private(set) var track: NowPlayingTrack? {
        didSet {
            updateCompactTrack(for: track)
        }
    }
    @Published private(set) var compactTrack: NowPlayingTrack?
    @Published private(set) var availability: NowPlayingAvailability = .starting
    @Published private(set) var activeItemIdentifier: String?
    @Published private(set) var transportRevision = 0

    private enum RemoteCommand: Int {
        case play = 0
        case pause = 1
        case next = 4
        case previous = 5
    }

    private struct StreamParserState {
        var lineBuffer = Data()
        var payload: [String: Any] = [:]
        var parsedTrack: NowPlayingTrack?
    }

    struct StreamEnvelope {
        let isDiff: Bool
        let payload: [String: Any]
    }

    private let resources: MediaRemoteResources?
    private let presentationCoordinator: MediaPresentationCoordinator
    private let parsingQueue = DispatchQueue(label: "app.notchda.mediaremote.parse", qos: .utility)
    // Transport must never wait behind slower browser feedback automation.
    // Seek shares this queue so a seek followed by next/previous preserves the
    // exact order in which the user issued those commands.
    private let transportQueue = DispatchQueue(
        label: "app.notchda.mediaremote.transport",
        qos: .userInteractive
    )
    private let commandQueue = DispatchQueue(label: "app.notchda.mediaremote.command", qos: .userInitiated)
    private let artworkRefreshQueue = DispatchQueue(
        label: "app.notchda.mediaremote.artwork-refresh",
        qos: .utility
    )
    private var process: Process?
    private var restartWorkItem: DispatchWorkItem?
    private var compactTrackClearWorkItem: DispatchWorkItem?
    private var artworkRefreshWorkItem: DispatchWorkItem?
    private var artworkRefreshTarget: String?
    private var artworkRefreshGeneration = 0
    private var shouldRun = false
    private var generation = 0
    private var restartAttempt = 0
    private var parserStates: [Int: StreamParserState] = [:]
    private var artworkCache = MediaArtworkMemoryCache()
    private var rawTrack: NowPlayingTrack?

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
        restartWorkItem?.cancel()
        compactTrackClearWorkItem?.cancel()
        artworkRefreshWorkItem?.cancel()
        if process?.isRunning == true { process?.terminate() }
    }

    private func updateCompactTrack(for track: NowPlayingTrack?) {
        compactTrackClearWorkItem?.cancel()
        compactTrackClearWorkItem = nil

        if let track, track.isPlaying {
            compactTrack = track
            return
        }

        // Retain an existing playing card just long enough for the 0.30 s
        // centered wing collapse. A paused track discovered while already
        // idle must never create compact media during a later hover.
        guard compactTrack != nil else { return }
        if let track { compactTrack = track }
        let item = DispatchWorkItem { [weak self] in
            self?.compactTrack = nil
            self?.compactTrackClearWorkItem = nil
        }
        compactTrackClearWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.34, execute: item)
    }

    func start() {
        shouldRun = true
        guard process == nil else { return }
        launchStream()
    }

    func restart() {
        shouldRun = true
        cancelArtworkRecovery()
        restartWorkItem?.cancel()
        restartWorkItem = nil
        generation += 1
        let oldProcess = process
        process = nil
        if oldProcess?.isRunning == true { oldProcess?.terminate() }
        launchStream()
    }

    func stop() {
        shouldRun = false
        cancelArtworkRecovery()
        restartWorkItem?.cancel()
        restartWorkItem = nil
        generation += 1
        let oldProcess = process
        process = nil
        if oldProcess?.isRunning == true { oldProcess?.terminate() }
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
    func setAnimationPreviewTrack(_ index: Int, artworkAvailable: Bool = true) {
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
                artworkAvailable ? "artwork" : "no-artwork"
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
        guard let resources, let rawTrack else { return }
        let clamped = max(0, min(seconds, rawTrack.duration > 0 ? rawTrack.duration : seconds))
        let microseconds = Int64((clamped * 1_000_000).rounded())
        runOneShot(
            resources: resources,
            arguments: ["seek", String(microseconds)],
            queue: transportQueue
        )
    }

    private func launchStream() {
        guard shouldRun else { return }
        guard let resources else {
            availability = .unavailable("Now Playing 구성 요소를 찾을 수 없어요")
            return
        }

        generation += 1
        let currentGeneration = generation
        parsingQueue.async { [weak self] in
            guard let self else { return }
            self.parserStates = self.parserStates.filter { $0.key == currentGeneration }
        }
        availability = .starting

        let output = Pipe()
        let errors = Pipe()
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        task.arguments = [
            resources.script.path,
            resources.framework.path,
            "stream",
            "--debounce=20",
            "--micros"
        ]
        task.standardOutput = output
        task.standardError = errors

        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            self?.parsingQueue.async { [weak self] in
                self?.consume(data, generation: currentGeneration)
            }
        }
        errors.fileHandleForReading.readabilityHandler = { handle in
            _ = handle.availableData
        }
        task.terminationHandler = { [weak self, weak task] terminated in
            DispatchQueue.main.async {
                guard let self, let task, self.process === task else { return }
                self.process = nil
                output.fileHandleForReading.readabilityHandler = nil
                errors.fileHandleForReading.readabilityHandler = nil
                guard self.shouldRun else { return }
                self.availability = .unavailable(
                    "Now Playing 연결이 종료됐어요 (코드 \(terminated.terminationStatus))"
                )
                self.scheduleRestart()
            }
        }

        do {
            try task.run()
            process = task
        } catch {
            output.fileHandleForReading.readabilityHandler = nil
            errors.fileHandleForReading.readabilityHandler = nil
            availability = .unavailable("Now Playing을 시작할 수 없어요")
            scheduleRestart()
        }
    }

    private func scheduleRestart() {
        guard shouldRun else { return }
        restartWorkItem?.cancel()
        let delay = min(pow(2, Double(restartAttempt)), 15)
        restartAttempt = min(restartAttempt + 1, 4)
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.shouldRun, self.process == nil else { return }
            self.launchStream()
        }
        restartWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func consume(_ data: Data, generation: Int) {
        var state = parserStates[generation] ?? StreamParserState()
        state.lineBuffer.append(data)
        var parsedAtLeastOneEnvelope = false
        var searchStart = state.lineBuffer.startIndex

        while let newline = state.lineBuffer[searchStart...].firstIndex(of: 0x0A) {
            let line = Data(state.lineBuffer[searchStart..<newline])
            searchStart = state.lineBuffer.index(after: newline)
            guard !line.isEmpty else { continue }

            do {
                let envelope = try Self.decodeEnvelope(line)
                state.payload = Self.applying(envelope, to: state.payload)
                // Chrome sometimes emits a full next-item snapshot before its
                // artwork field. Preserve the last decoded image until the
                // artwork revision arrives; the artwork presentation layer
                // keeps this temporary hybrid from replacing a complete cover.
                let canReuseArtwork = !envelope.payload.keys.contains("artworkData")
                let parsed = state.payload.isEmpty ? nil : Self.track(
                    from: state.payload,
                    previousSnapshot: state.parsedTrack,
                    reuseArtwork: canReuseArtwork
                )
                state.parsedTrack = parsed.map { self.artworkCache.resolve($0) }
                parsedAtLeastOneEnvelope = true
            } catch {
                // A malformed line must not tear down a healthy long-running
                // stream. The next MediaRemote notification can still recover.
            }
        }

        if searchStart > state.lineBuffer.startIndex {
            state.lineBuffer.removeSubrange(..<searchStart)
        }

        parserStates[generation] = state
        guard parsedAtLeastOneEnvelope else { return }
        let latestTrack = state.parsedTrack
        // A pipe read can contain title, artwork and playback diffs together.
        // Publish only the final merged snapshot to avoid a one-frame old-art
        // flash between two lines from the same notification burst.
        DispatchQueue.main.async { [weak self] in
            guard let self, generation == self.generation else { return }
            self.restartAttempt = 0
            self.availability = .ready
            self.receiveRawTrack(latestTrack)
        }
    }

    private func receiveRawTrack(_ incomingTrack: NowPlayingTrack?) {
        rawTrack = incomingTrack
        activeItemIdentifier = incomingTrack?.logicalIdentifier
        presentationCoordinator.receive(incomingTrack)
        updateArtworkRecovery(for: incomingTrack)
    }

    private func updateArtworkRecovery(for track: NowPlayingTrack?) {
        precondition(Thread.isMainThread)
        guard let track else {
            cancelArtworkRecovery()
            return
        }
        guard track.artwork == nil || track.artworkIsInherited else {
            cancelArtworkRecovery()
            return
        }
        guard resources != nil else { return }
        guard artworkRefreshTarget != track.logicalIdentifier else { return }

        cancelArtworkRecovery()
        artworkRefreshTarget = track.logicalIdentifier
        let generation = artworkRefreshGeneration
        enqueueArtworkRefresh(
            targetIdentifier: track.logicalIdentifier,
            attempt: 0,
            generation: generation,
            delay: 0.08
        )
    }

    private func enqueueArtworkRefresh(
        targetIdentifier: String,
        attempt: Int,
        generation: Int,
        delay: TimeInterval
    ) {
        let item = DispatchWorkItem { [weak self] in
            self?.fetchArtworkSnapshot(
                targetIdentifier: targetIdentifier,
                attempt: attempt,
                generation: generation
            )
        }
        artworkRefreshWorkItem = item
        artworkRefreshQueue.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func fetchArtworkSnapshot(
        targetIdentifier: String,
        attempt: Int,
        generation: Int
    ) {
        guard let resources else {
            finishArtworkRefresh(
                nil,
                targetIdentifier: targetIdentifier,
                attempt: attempt,
                generation: generation
            )
            return
        }

        let output = Pipe()
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        task.arguments = [
            resources.script.path,
            resources.framework.path,
            "get",
            "--micros"
        ]
        task.standardOutput = output
        task.standardError = FileHandle.nullDevice

        do {
            try task.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            guard task.terminationStatus == 0 else {
                finishArtworkRefresh(
                    nil,
                    targetIdentifier: targetIdentifier,
                    attempt: attempt,
                    generation: generation
                )
                return
            }
            parsingQueue.async { [weak self] in
                guard let self else { return }
                let decoded: NowPlayingTrack?
                do {
                    decoded = try Self.decodeSnapshotData(data)
                } catch {
                    decoded = nil
                }
                let parsed = decoded.map { self.artworkCache.resolve($0) }
                self.finishArtworkRefresh(
                    parsed,
                    targetIdentifier: targetIdentifier,
                    attempt: attempt,
                    generation: generation
                )
            }
        } catch {
            finishArtworkRefresh(
                nil,
                targetIdentifier: targetIdentifier,
                attempt: attempt,
                generation: generation
            )
        }
    }

    private func finishArtworkRefresh(
        _ refreshedTrack: NowPlayingTrack?,
        targetIdentifier: String,
        attempt: Int,
        generation: Int
    ) {
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  self.artworkRefreshGeneration == generation,
                  self.artworkRefreshTarget == targetIdentifier,
                  let current = self.rawTrack,
                  current.logicalIdentifier == targetIdentifier
            else { return }

            self.artworkRefreshWorkItem = nil
            if let refreshedTrack,
               refreshedTrack.logicalIdentifier == targetIdentifier,
               refreshedTrack.artwork != nil,
               !refreshedTrack.artworkIsInherited {
                let enriched = current.settingArtwork(from: refreshedTrack)
                self.rawTrack = enriched
                self.activeItemIdentifier = enriched.logicalIdentifier
                self.presentationCoordinator.receive(enriched)
                self.cancelArtworkRecovery()
                return
            }

            let retryDelays: [TimeInterval] = [0.18, 0.42, 0.90, 1.80]
            guard attempt < retryDelays.count else {
                // Do not permanently mark this item as exhausted. A later
                // MediaRemote revision for the same song can start a fresh
                // bounded recovery cycle when the player finally publishes
                // artwork.
                self.artworkRefreshTarget = nil
                return
            }
            self.enqueueArtworkRefresh(
                targetIdentifier: targetIdentifier,
                attempt: attempt + 1,
                generation: generation,
                delay: retryDelays[attempt]
            )
        }
    }

    private func cancelArtworkRecovery() {
        artworkRefreshWorkItem?.cancel()
        artworkRefreshWorkItem = nil
        artworkRefreshTarget = nil
        artworkRefreshGeneration += 1
    }

    private func send(_ command: RemoteCommand) {
        guard let resources else { return }
        runOneShot(
            resources: resources,
            arguments: ["send", String(command.rawValue)],
            queue: transportQueue
        )
    }

    private func runOneShot(
        resources: MediaRemoteResources,
        arguments: [String],
        queue: DispatchQueue? = nil,
        completion: ((Int32, String?) -> Void)? = nil
    ) {
        (queue ?? commandQueue).async {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
            task.arguments = [resources.script.path, resources.framework.path] + arguments
            task.standardOutput = FileHandle.nullDevice
            let errorPipe = completion == nil ? nil : Pipe()
            task.standardError = errorPipe ?? FileHandle.nullDevice
            do {
                try task.run()
                task.waitUntilExit()
                let errorText = errorPipe
                    .map { $0.fileHandleForReading.readDataToEndOfFile() }
                    .flatMap { String(data: $0, encoding: .utf8) }
                    .flatMap { text -> String? in
                        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        return trimmed.isEmpty ? nil : trimmed
                    }
                completion?(task.terminationStatus, errorText)
            } catch {
                // The streaming connection remains authoritative. A failed
                // control invocation is intentionally non-fatal.
                completion?(-1, error.localizedDescription)
            }
        }
    }

    static func decodeStreamLine(_ data: Data) throws -> NowPlayingTrack? {
        let envelope = try decodeEnvelope(data)
        let payload = applying(envelope, to: [:])
        guard !payload.isEmpty else { return nil }
        return track(from: payload)
    }

    static func decodeSnapshotData(_ data: Data) throws -> NowPlayingTrack? {
        let root = try JSONSerialization.jsonObject(with: data)
        guard let dictionary = root as? [String: Any] else { return nil }
        if dictionary["type"] as? String == "data",
           let payload = dictionary["payload"] as? [String: Any] {
            return payload.isEmpty ? nil : track(from: payload)
        }
        return track(from: dictionary)
    }

    static func decodeEnvelope(_ data: Data) throws -> StreamEnvelope {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              root["type"] as? String == "data",
              let payload = root["payload"] as? [String: Any]
        else {
            throw CocoaError(.propertyListReadCorrupt)
        }
        return StreamEnvelope(isDiff: boolean(root["diff"]), payload: payload)
    }

    static func applying(_ envelope: StreamEnvelope, to current: [String: Any]) -> [String: Any] {
        guard envelope.isDiff else {
            return envelope.payload.filter { !($0.value is NSNull) }
        }

        var merged = current
        for (key, value) in envelope.payload {
            if value is NSNull {
                merged.removeValue(forKey: key)
            } else {
                merged[key] = value
            }
        }
        return merged
    }

    static func track(from payload: [String: Any]) -> NowPlayingTrack? {
        track(from: payload, previousSnapshot: nil, reuseArtwork: false)
    }

    static func track(
        from payload: [String: Any],
        reusingArtworkFrom previousTrack: NowPlayingTrack?
    ) -> NowPlayingTrack? {
        track(
            from: payload,
            previousSnapshot: previousTrack,
            reuseArtwork: previousTrack != nil
        )
    }

    private static func track(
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
        let sourceName: String
        if reportedSourceName == "미디어 제어",
           previousTrack?.logicalIdentifier == logicalIdentifier,
           let previousSource = previousTrack?.sourceName,
           previousSource != "미디어 제어" {
            sourceName = previousSource
        } else {
            sourceName = reportedSourceName
        }
        let artworkData: Data?
        let artwork: NSImage?
        let artworkIdentifier: String?
        let artworkIsInherited: Bool
        let accent: MediaAccent
        // The caller only passes a previous snapshot when this diff omitted
        // artworkData. Artwork lifetime is independent of track identity:
        // title/ID updates must not decode the same retained base64 again.
        if reuseArtwork, let previousTrack {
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
            isPlaying: boolean(payload["playing"]),
            duration: max(0, number(payload["durationMicros"]) / 1_000_000),
            elapsedTime: max(0, number(payload["elapsedTimeMicros"]) / 1_000_000),
            timestamp: timestamp,
            playbackRate: max(0, number(payload["playbackRate"])),
            artworkData: artworkData,
            artwork: artwork,
            artworkIsInherited: artworkIsInherited,
            accent: accent
        )
    }

    static func runAdapterSelfTest(resources: MediaRemoteResources? = MediaRemoteResources.locate()) -> Int32 {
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

    private static func nonempty(_ value: String?, fallback: String) -> String {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return fallback
        }
        return value
    }

    private static func nonemptyIdentifier(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        return value
    }

    private static func string(_ value: Any?) -> String? {
        if let string = value as? String { return string }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    private static func decodeArtworkData(_ encoded: String?) -> Data? {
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

    private static let hexDigits: [Character] = [
        "0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "a", "b", "c", "d", "e", "f"
    ]

    private static func artworkDigest(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        var hex = ""
        hex.reserveCapacity(64)
        for byte in digest {
            hex.append(hexDigits[Int(byte >> 4)])
            hex.append(hexDigits[Int(byte & 0x0F)])
        }
        return hex
    }

    private static func displayArtwork(from data: Data) -> NSImage? {
        // Headless diagnostics do not create NSApplication. Constructing an
        // NSImage from a CGImage would make AppKit register a GUI process and
        // abort in restricted shells; the live app still uses the eagerly
        // decoded thumbnail path below.
        guard NSApp != nil else { return NSImage(data: data) }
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

    private static func cachedAccent(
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

    private static func number(_ value: Any?) -> Double {
        if let number = value as? NSNumber { return number.doubleValue }
        if let text = value as? String { return Double(text) ?? 0 }
        return 0
    }

    private static func boolean(_ value: Any?) -> Bool {
        if let number = value as? NSNumber { return number.boolValue }
        if let text = value as? String { return (text as NSString).boolValue }
        return false
    }

    private static func sourceNamespace(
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

    private static func sourceName(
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

        return "미디어 제어"
    }
}
