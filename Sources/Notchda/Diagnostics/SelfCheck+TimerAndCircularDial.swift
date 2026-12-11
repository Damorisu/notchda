import AppKit
import CryptoKit
import Foundation
import Observation
import os

extension SelfCheck {
    static func checkTimerAndCircularDial(failures: inout [String]) {
        let suiteName = "com.notchda.selfcheck.timer.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            failures.append("timer UserDefaults suite creation")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var simulatedNow = Date(timeIntervalSince1970: 1_700_000_000)
        var simulatedUptime: TimeInterval = 10_000
        var soundFireCount = 0
        let persistenceKey = "test.timer.state"

        let timer = TimerService(
            defaults: defaults,
            persistenceKey: persistenceKey,
            nowProvider: { simulatedNow },
            uptimeProvider: { simulatedUptime },
            soundEffectRunner: { soundFireCount += 1 },
            observeWorkspaceWake: false
        )

        expect(timer.phase == .idle, "timer starts idle", failures: &failures)
        expect(timer.formattedDialReadout == "05:00", "fresh timer defaults to five minutes", failures: &failures)
        timer.applyConfiguredDuration(5)
        let restoredIdle = TimerService(
            defaults: defaults,
            persistenceKey: persistenceKey,
            soundEffectRunner: {},
            observeWorkspaceWake: false
        )
        expect(restoredIdle.formattedDialReadout == "05:00", "idle five-second draft does not become launch default", failures: &failures)
        timer.start(duration: 5)
        timer.pause()
        let restoredPaused = TimerService(
            defaults: defaults,
            persistenceKey: persistenceKey,
            nowProvider: { simulatedNow },
            uptimeProvider: { simulatedUptime },
            soundEffectRunner: {},
            observeWorkspaceWake: false
        )
        expect(restoredPaused.phase == .paused && restoredPaused.remainingSeconds == 5, "real short paused timer survives relaunch", failures: &failures)
        restoredPaused.cancel()
        timer.start(duration: 15)
        expect(timer.phase == .running, "timer enters running state", failures: &failures)
        expect(!timer.isInFinalTenSeconds, "15s remaining is not in final 10s", failures: &failures)
        expect(
            timer.resolvedCollapsedActivity(musicOrnamentEligible: false) == .timerNormal,
            "normal running timer uses timerNormal activity",
            failures: &failures
        )
        expect(
            timer.resolvedCollapsedActivity(musicOrnamentEligible: true) == .musicAndTimer,
            "music + normal running timer uses musicAndTimer activity",
            failures: &failures
        )

        // Advance to 9.4 seconds left -> ceiling is 10s -> final 10s emphasis active!
        simulatedNow.addTimeInterval(5.6)
        simulatedUptime += 5.6
        timer.tick()
        expect(timer.displayCeilingSeconds == 10, "ceiling at 9.4s is 10s", failures: &failures)
        expect(timer.isInFinalTenSeconds, "10s ceiling triggers final 10s emphasis", failures: &failures)
        expect(
            timer.resolvedCollapsedActivity(musicOrnamentEligible: true) == .timerUrgent,
            "final 10s prioritizes timerUrgent activity",
            failures: &failures
        )

        // Pause during final 10s -> urgent pulse must stop
        timer.pause()
        expect(timer.phase == .paused, "timer pauses cleanly", failures: &failures)
        expect(!timer.isInFinalTenSeconds, "paused timer suppresses final-10s pulsing", failures: &failures)

        // Resume and simulate sleep/wake jump past expiration
        timer.resume()
        expect(timer.phase == .running && timer.isInFinalTenSeconds, "resumed timer restores urgent state", failures: &failures)
        simulatedNow.addTimeInterval(12.0) // Wall clock advanced during sleep
        simulatedUptime += 0.2             // Uptime barely moved during sleep
        timer.handleSystemWake()

        expect(timer.phase == .completed, "timer completes after sleep/wake past targetEndDate", failures: &failures)
        expect(timer.remainingSeconds == 0, "completed timer has 0 remaining", failures: &failures)
        expect(soundFireCount == 1, "completion sound fires exactly once", failures: &failures)

        // Subsequent ticks must not re-fire completion sound
        timer.tick()
        expect(soundFireCount == 1, "completion does not re-fire on extra ticks", failures: &failures)

        // Relaunch persistence check: start a 30s timer, advance 10s, re-instantiate TimerService
        timer.start(duration: 30)
        simulatedNow.addTimeInterval(10)
        simulatedUptime += 10
        let restoredTimer = TimerService(
            defaults: defaults,
            persistenceKey: persistenceKey,
            nowProvider: { simulatedNow },
            uptimeProvider: { simulatedUptime },
            soundEffectRunner: { soundFireCount += 1 },
            observeWorkspaceWake: false
        )
        expect(
            restoredTimer.phase == .running && restoredTimer.displayCeilingSeconds == 20,
            "relaunched TimerService restores running countdown from targetEndDate",
            failures: &failures
        )
        restoredTimer.cancel()
        expect(restoredTimer.phase == .idle, "cancelled timer returns to idle", failures: &failures)

        // Circular dial angle delta & 0°/360° boundary clamping tests
        let cwDeltaAcrossZero = TimerService.signedAngleDeltaRadians(from: 6.10, to: 0.15)
        expect(cwDeltaAcrossZero > 0 && cwDeltaAcrossZero < 0.5, "clockwise drag across 0 rad yields positive small delta", failures: &failures)
        let ccwDeltaAcrossZero = TimerService.signedAngleDeltaRadians(from: 0.15, to: 6.10)
        expect(ccwDeltaAcrossZero < 0 && ccwDeltaAcrossZero > -0.5, "counter-clockwise drag across 0 rad yields negative small delta", failures: &failures)

        // Dragging counter-clockwise past minimum clamps at dialMinSeconds (5s) instead of wrapping to 60m
        let clampedMin = TimerService.durationAfterDialAngleDelta(
            currentDuration: 20,
            previousAngleRadians: 1.0,
            currentAngleRadians: 0.0
        )
        expect(clampedMin == TimerService.dialMinSeconds, "counter-clockwise dial drag clamps at minimum without wrapping to 60m", failures: &failures)

        // Dragging clockwise past maximum clamps at dialMaxSeconds (3600s) instead of wrapping to 0
        let clampedMax = TimerService.durationAfterDialAngleDelta(
            currentDuration: 3580,
            previousAngleRadians: 0.0,
            currentAngleRadians: 1.0
        )
        expect(clampedMax == TimerService.dialMaxSeconds, "clockwise dial drag clamps at 60m without wrapping to 0", failures: &failures)

        // Active timer dial drag uses draft duration until release and sets isUserInteracting
        restoredTimer.start(duration: 300)
        restoredTimer.beginDialInteraction(initialAngleRadians: 0)
        expect(restoredTimer.isUserInteracting, "dial interaction sets isUserInteracting", failures: &failures)
        restoredTimer.updateDialInteraction(currentAngleRadians: .pi / 3) // +10 minutes
        expect(restoredTimer.phase == .running && restoredTimer.remainingSeconds == 300, "active timer does not restart mid-drag", failures: &failures)
        restoredTimer.endDialInteraction(commit: true)
        expect(!restoredTimer.isUserInteracting, "ending dial interaction clears isUserInteracting", failures: &failures)
        expect(abs(restoredTimer.remainingSeconds - 900) < 1.0, "releasing dial commits new duration to running timer", failures: &failures)

        // Inline center time input parsing & commit/cancel
        if let secs1 = TimerService.parseTimeInput("07:30") {
            expect(secs1 == 450, "parseTimeInput parses mm:ss", failures: &failures)
        } else {
            failures.append("parseTimeInput 07:30 failed")
        }
        if let secs2 = TimerService.parseTimeInput("12") {
            expect(secs2 == 720, "parseTimeInput parses minutes-only as minutes", failures: &failures)
        } else {
            failures.append("parseTimeInput 12 failed")
        }
        expect(TimerService.parseTimeInput("12:75") == nil, "parseTimeInput rejects seconds >= 60", failures: &failures)
        expect(TimerService.parseTimeInput("0:00") == nil, "parseTimeInput rejects 0:00", failures: &failures)
        for input in ["\(Int.max)", "\(Int.max)m", "\(Int.max):00", "\(Int.max):00:00"] {
            expect(TimerService.parseTimeInput(input) == nil, "parseTimeInput rejects overflowing duration \(input)", failures: &failures)
        }

        restoredTimer.beginTimeTextEditing()
        expect(restoredTimer.isEditingTimeText && restoredTimer.isUserInteracting, "beginTimeTextEditing enters editing mode", failures: &failures)
        restoredTimer.timeInputText = "bad-input"
        expect(!restoredTimer.commitTimeTextEditing(), "invalid time input is rejected on commit", failures: &failures)
        expect(restoredTimer.timeInputError != nil && restoredTimer.isEditingTimeText, "invalid time input keeps editor open with error", failures: &failures)
        restoredTimer.timeInputText = "04:15"
        expect(restoredTimer.commitTimeTextEditing(), "valid time input commits cleanly", failures: &failures)
        expect(!restoredTimer.isEditingTimeText && abs(restoredTimer.remainingSeconds - 255) < 1.0, "committed time updates timer duration", failures: &failures)
        restoredTimer.cancel()
    }

}
