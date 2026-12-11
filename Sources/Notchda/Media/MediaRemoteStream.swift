import Foundation

/// Runs one command of the vendored `mediaremote-adapter` Perl script.
nonisolated enum MediaRemoteProcess {
    static let timeout: TimeInterval = 3.5

    struct Outcome: Sendable {
        let status: Int32
        let output: Data
    }

    /// Blocks the calling thread until the command exits or `timeout` passes.
    /// Call it from a serial background queue, never from the main actor.
    static func runBlocking(
        _ resources: MediaRemoteResources,
        _ arguments: [String],
        captureOutput: Bool = false
    ) -> Outcome {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        task.arguments = [resources.script.path, resources.framework.path] + arguments
        let output = captureOutput ? Pipe() : nil
        task.standardOutput = output ?? FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        do {
            try task.run()
        } catch {
            return Outcome(status: -1, output: Data())
        }
        // The calling queue is blocked below, so the watchdog must run elsewhere
        // or a hung adapter would never be terminated.
        let watchdog = DispatchWorkItem { [weak task] in
            if let task, task.isRunning { task.terminate() }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: watchdog)
        let data = output?.fileHandleForReading.readDataToEndOfFile() ?? Data()
        task.waitUntilExit()
        watchdog.cancel()
        return Outcome(status: task.terminationStatus, output: data)
    }

    /// `runBlocking` on a background queue, awaited without blocking the caller.
    static func run(
        _ resources: MediaRemoteResources,
        _ arguments: [String]
    ) async -> Outcome {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: runBlocking(resources, arguments, captureOutput: true))
            }
        }
    }
}

/// One long-running `stream` process. It merges the adapter's newline-delimited
/// JSON diffs into full `NowPlayingTrack` snapshots. Parser state is confined
/// to `queue`; `onTrack` and `onExit` are called on the main queue in order.
nonisolated final class MediaRemoteStream: @unchecked Sendable {
    static let maximumLineBytes = 16 * 1_024 * 1_024

    private let resources: MediaRemoteResources
    private let queue = DispatchQueue(label: "app.notchda.mediaremote.stream", qos: .utility)
    private let process = Process()
    private var lineBuffer = Data()
    private var payload: [String: Any] = [:]
    private var parsedTrack: NowPlayingTrack?
    private var artworkCache = MediaArtworkMemoryCache()
    private let onTrack: @MainActor (MediaRemoteStream, NowPlayingTrack?) -> Void
    private let onExit: @MainActor (MediaRemoteStream, Int32) -> Void

    init(
        resources: MediaRemoteResources,
        onTrack: @escaping @MainActor (MediaRemoteStream, NowPlayingTrack?) -> Void,
        onExit: @escaping @MainActor (MediaRemoteStream, Int32) -> Void
    ) {
        self.resources = resources
        self.onTrack = onTrack
        self.onExit = onExit
    }

    func start() throws {
        let output = Pipe()
        let errors = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [
            resources.script.path,
            resources.framework.path,
            "stream",
            "--debounce=20",
            "--micros"
        ]
        process.standardOutput = output
        process.standardError = errors

        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let self else { return }
            self.queue.async { self.consume(data) }
        }
        errors.fileHandleForReading.readabilityHandler = { handle in
            _ = handle.availableData
        }
        process.terminationHandler = { [weak self] process in
            output.fileHandleForReading.readabilityHandler = nil
            errors.fileHandleForReading.readabilityHandler = nil
            let status = process.terminationStatus
            guard let self else { return }
            self.queue.async {
                DispatchQueue.main.async { self.onExit(self, status) }
            }
        }
        do {
            try process.run()
        } catch {
            output.fileHandleForReading.readabilityHandler = nil
            errors.fileHandleForReading.readabilityHandler = nil
            throw error
        }
    }

    func stop() {
        if process.isRunning { process.terminate() }
    }

    private func consume(_ data: Data) {
        lineBuffer.append(data)
        if lineBuffer.count > Self.maximumLineBytes {
            lineBuffer.removeAll(keepingCapacity: false)
            return
        }

        var parsedAtLeastOneEnvelope = false
        var searchStart = lineBuffer.startIndex
        while let newline = lineBuffer[searchStart...].firstIndex(of: 0x0A) {
            let line = Data(lineBuffer[searchStart..<newline])
            searchStart = lineBuffer.index(after: newline)
            guard !line.isEmpty,
                  let envelope = try? NowPlayingService.decodeEnvelope(line)
            else {
                // A malformed line must not tear down a healthy long-running
                // stream. The next MediaRemote notification can still recover.
                continue
            }
            payload = NowPlayingService.applying(envelope, to: payload)
            // Chrome sometimes emits a full next-item snapshot before its
            // artwork field. Keep the last decoded image until the artwork
            // revision arrives.
            let canReuseArtwork = !envelope.payload.keys.contains("artworkData")
            let parsed = payload.isEmpty ? nil : NowPlayingService.track(
                from: payload,
                previousSnapshot: parsedTrack,
                reuseArtwork: canReuseArtwork
            )
            parsedTrack = parsed.map { artworkCache.resolve($0) }
            parsedAtLeastOneEnvelope = true
        }
        if searchStart > lineBuffer.startIndex {
            lineBuffer.removeSubrange(..<searchStart)
        }

        guard parsedAtLeastOneEnvelope else { return }
        // One pipe read can carry title, artwork and playback diffs together.
        // Publish only the final merged snapshot to avoid an old-art flash.
        let latestTrack = parsedTrack
        DispatchQueue.main.async { self.onTrack(self, latestTrack) }
    }
}
