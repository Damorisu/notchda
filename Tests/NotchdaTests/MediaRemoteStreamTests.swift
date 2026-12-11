import Foundation
import Testing
@testable import Notchda

@Suite struct MediaRemoteStreamTests {
    @Test func testProcessCallbacksPublishTrackBeforeExit() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let script = directory.appendingPathComponent("fixture.pl")
        try #"""
        $| = 1;
        print STDERR "fixture diagnostics\n";
        print '{"type":"data","diff":false,"payload":{"title":"Fixture","playing":true}}' . "\n";
        select undef, undef, undef, 0.1;
        exit 0;
        """#.write(to: script, atomically: true, encoding: .utf8)
        let resources = MediaRemoteResources(script: script, framework: directory, testClient: nil)
        var events: [String] = []
        let stream = MediaRemoteStream(
            resources: resources,
            onTrack: { _, track in events.append(track?.title ?? "empty") },
            onExit: { _, status in events.append("exit:\(status)") }
        )
        defer { stream.stop() }
        try stream.start()
        #expect(await eventually { events.contains("exit:0") })
        #expect(events == ["Fixture", "exit:0"])
        let outcome = await MediaRemoteProcess.run(resources, ["get"])
        #expect(outcome.status == 0)
        #expect(try NowPlayingService.decodeStreamLine(outcome.output)?.title == "Fixture")
    }
}
