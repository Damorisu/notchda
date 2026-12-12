import Foundation
import Testing
@testable import Notchda

@Suite struct MediaFlickerTests {
    @Test func mockStreamGapPreservesPixelsAndCompactWings() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let script = directory.appendingPathComponent("fixture.pl")
        try #"""
        $| = 1;
        print '{"type":"data","diff":false,"payload":{"title":"A","playing":true,"isMusicApp":true,"mediaType":"music"}}' . "\n";
        my $directory = __FILE__;
        $directory =~ s{/[^/]+$}{};
        while (!-e "$directory/advance") { select undef, undef, undef, 0.01; }
        print '{"type":"data","diff":false,"payload":{}}' . "\n";
        while (!-e "$directory/resume") { select undef, undef, undef, 0.01; }
        print '{"type":"data","diff":false,"payload":{"title":"B","playing":true,"isMusicApp":true,"mediaType":"music"}}' . "\n";
        while (1) { select undef, undef, undef, 0.1; }
        """#.write(to: script, atomically: true, encoding: .utf8)
        let service = NowPlayingService(resources: MediaRemoteResources(script: script, framework: directory), autoStart: false)
        defer { service.stop() }
        service.start()
        try #require(await eventually { service.track?.title == "A" })
        let revision = service.trackRevision
        try Data().write(to: directory.appendingPathComponent("advance"))
        // Observe the raw-session gap before allowing the fixture to resume.
        // A fixed sleep here can cross the real absence deadline under load.
        try #require(await eventually { service.activeItemIdentifier == nil })
        #expect(service.track?.title == "A")
        #expect(service.trackRevision == revision)
        #expect(service.showsCompactMusicOrnament)
        try Data().write(to: directory.appendingPathComponent("resume"))
        #expect(await eventually { service.track?.title == "B" })
        #expect(service.showsCompactMusicOrnament)
    }

    @Test(arguments: [true, false]) func skipPauseFeedbackRetainsWingsThenAppliesRealPause(next: Bool) async throws {
        let current = try #require(NowPlayingService.track(from: ["title": "A", "playing": true, "isMusicApp": true, "mediaType": "music"]))
        let coordinator = MediaPresentationCoordinator(quietInterval: 0.01, maximumInterval: 0.02, absenceInterval: 0.12)
        let service = NowPlayingService(resources: nil, autoStart: false, presentationCoordinator: coordinator)
        service.applySnapshotForTesting(current)
        coordinator.reset(to: current)
        if next { service.nextTrack() } else { service.previousTrack() }
        coordinator.receive(current.settingPlayback(false))
        #expect(service.showsCompactMusicOrnament)
        #expect(await eventually { service.track?.isPlaying == false })
        #expect(!service.showsCompactMusicOrnament)
    }

    @Test func persistentEmptyStreamClearsWithoutExtendingDeadline() async throws {
        let current = try #require(NowPlayingService.track(from: ["title": "A", "playing": true]))
        let coordinator = MediaPresentationCoordinator(quietInterval: 0.01, maximumInterval: 0.02, absenceInterval: 0.08)
        coordinator.reset(to: current)
        coordinator.receive(nil)
        coordinator.receive(nil)
        #expect(await eventually { coordinator.committedTrack == nil })
    }
}
