import AppKit
import CryptoKit
import Foundation
import Observation
import os

enum SelfCheck {
    static func run() -> Int32 {
        var failures: [String] = []

        checkGeometry(failures: &failures)
        checkNowPlayingParsing(failures: &failures)
        checkMediaClassificationAndCollapsedPolicy(failures: &failures)
        checkPresentationStabilization(failures: &failures)
        checkHomeTabAndWeeklyCalendar(failures: &failures)
        checkTimerAndCircularDial(failures: &failures)
        checkControlSurfaceInteraction(failures: &failures)
        checkDesktopContext(failures: &failures)
        checkStationaryPanelSpace(failures: &failures)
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
