import Foundation
import Testing
@testable import Notchda

@Suite struct TimerServiceTests {
    @Test func fineDialSnapping() {
        #expect(TimerService.quantizeDialDuration(308, stepMode: .fineFiveSeconds) == 310)
    }

    @Test func testLaunchUsesFiveMinutesInsteadOfRestoringAnIdleFiveSecondDraft() throws {
        let suiteName = "com.notchda.xctest.timer-default.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let original = TimerService(defaults: defaults, persistenceKey: "timer", soundEffectRunner: {}, observeWorkspaceWake: false)
        #expect(original.formattedDialReadout == "05:00")
        original.applyConfiguredDuration(5)

        let restored = TimerService(defaults: defaults, persistenceKey: "timer", soundEffectRunner: {}, observeWorkspaceWake: false)
        #expect(restored.phase == .idle)
        #expect(restored.totalDuration == 300)
        #expect(restored.remainingSeconds == 300)
        #expect(restored.timeInputText == "05:00")
    }

    @Test func testRelaunchPreservesARealFiveSecondCountdownAndPausedTimer() throws {
        let suiteName = "com.notchda.xctest.timer-resume.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func makeTimer() -> TimerService {
            TimerService(
                defaults: defaults,
                persistenceKey: "timer",
                nowProvider: { now },
                uptimeProvider: { 10_000 },
                soundEffectRunner: {},
                observeWorkspaceWake: false
            )
        }

        let original = makeTimer()
        original.start(duration: 5)
        let running = makeTimer()
        #expect(running.phase == .running)
        #expect(running.remainingSeconds == 5)
        original.pause()
        let paused = makeTimer()
        #expect(paused.phase == .paused)
        #expect(paused.remainingSeconds == 5)
        original.cancel()
        running.cancel()
        paused.cancel()
    }

    @Test func testFinalTenSecondsAndWakeCompletion() throws {
        let suiteName = "com.notchda.xctest.timer.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var now = Date(timeIntervalSince1970: 1_700_000_000)
        var uptime: TimeInterval = 5_000
        var soundFires = 0

        let timer = TimerService(
            defaults: defaults,
            persistenceKey: "timer.test",
            nowProvider: { now },
            uptimeProvider: { uptime },
            soundEffectRunner: { soundFires += 1 },
            observeWorkspaceWake: false
        )

        timer.start(duration: 12)
        #expect(!timer.isInFinalTenSeconds)

        now.addTimeInterval(2.5)
        uptime += 2.5
        timer.tick()
        #expect(timer.displayCeilingSeconds == 10)
        #expect(timer.isInFinalTenSeconds)

        timer.pause()
        #expect(!timer.isInFinalTenSeconds)

        timer.resume()
        now.addTimeInterval(15)
        uptime += 0.1
        timer.handleSystemWake()
        #expect(timer.phase == .completed)
        #expect(soundFires == 1)
    }

    @Test func testCircularDialBoundaryClampingAndInlineTimeInput() throws {
        let suiteName = "com.notchda.xctest.timerdial.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let timer = TimerService(
            defaults: defaults,
            persistenceKey: "timer.dial.test",
            observeWorkspaceWake: false
        )

        // Signed angle delta across 0 / 2π boundary does not jump by ~2π
        let cwDelta = TimerService.signedAngleDeltaRadians(from: 6.20, to: 0.10)
        #expect(cwDelta > 0)
        #expect(cwDelta < 0.3)

        let ccwDelta = TimerService.signedAngleDeltaRadians(from: 0.10, to: 6.20)
        #expect(ccwDelta < 0)
        #expect(ccwDelta > -0.3)

        // Clamping at minimum (5s) and maximum (3600s) prevents wrap-around
        #expect(TimerService.durationAfterDialAngleDelta(
            currentDuration: 20,
            previousAngleRadians: 1.0,
            currentAngleRadians: 0.0
        ) == TimerService.dialMinSeconds)
        #expect(TimerService.durationAfterDialAngleDelta(
            currentDuration: 3580,
            previousAngleRadians: 0.0,
            currentAngleRadians: 1.0
        ) == TimerService.dialMaxSeconds)

        // Inline center time input parsing & commit
        #expect(TimerService.parseTimeInput("05:45") == 345)
        #expect(TimerService.parseTimeInput("10") == 600)
        #expect(TimerService.parseTimeInput("08:75") == nil)
        for input in ["\(Int.max)", "\(Int.max)m", "\(Int.max):00", "\(Int.max):00:00"] {
            #expect(TimerService.parseTimeInput(input) == nil, "\(input)")
        }

        timer.beginTimeTextEditing()
        #expect(timer.isEditingTimeText)
        #expect(timer.isUserInteracting)
        timer.timeInputText = "invalid"
        #expect(!timer.commitTimeTextEditing())
        #expect(timer.timeInputError != nil)
        timer.timeInputText = "03:30"
        #expect(timer.commitTimeTextEditing())
        #expect(!timer.isEditingTimeText)
        #expect(abs(timer.totalDuration - 210) <= 0.5)
    }
}
