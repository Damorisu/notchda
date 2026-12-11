import Foundation

enum SelfCheck {
    static func run() -> Int32 {
        var failures: [String] = []

        for scene in ReadmeDemoScene.allCases {
            let events = ReadmeDemo.timeline(scene: scene)
            expect(events.first?.time == 0, "README scene must start immediately", failures: &failures)
            expect(events.allSatisfy { $0.time >= 0 && $0.time < scene.duration }, "README events must fit recording duration", failures: &failures)
            expect(zip(events, events.dropFirst()).allSatisfy { $0.time <= $1.time }, "README timeline must be ordered", failures: &failures)
        }
        checkGeometry(failures: &failures)
        checkNowPlayingParsing(failures: &failures)
        checkMediaClassificationAndCollapsedPolicy(failures: &failures)
        checkPresentationStabilization(failures: &failures)
        checkHomeTabAndWeeklyCalendar(failures: &failures)
        checkTimerAndCircularDial(failures: &failures)
        checkControlSurfaceInteraction(failures: &failures)
        checkDesktopContext(failures: &failures)
        checkStationaryPanelSpace(failures: &failures)
        checkMediaAmbient(failures: &failures)
        checkWaveformMotion(failures: &failures)
        checkQuickSettingsAndAudioOutput(failures: &failures)
        checkClipboardHistoryAndEncryption(failures: &failures)
        checkTabTransitionAndCalendarScroll(failures: &failures)
        checkPanelSpring(failures: &failures)

        if failures.isEmpty {
            print("SELF-CHECK PASSED")
            return 0
        }

        for failure in failures {
            fputs("SELF-CHECK FAILED: \(failure)\n", stderr)
        }
        return 1
    }

    static func expect(
        _ condition: @autoclosure () -> Bool,
        _ message: String,
        failures: inout [String]
    ) {
        if !condition() { failures.append(message) }
    }
}
