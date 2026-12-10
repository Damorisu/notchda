import AppKit
import Combine
import Foundation

enum NotchTimerPhase: String, Codable, Equatable {
    case idle
    case running
    case paused
    case completed
}

struct PersistedTimerState: Codable, Equatable {
    var phase: NotchTimerPhase
    var totalDuration: TimeInterval
    var targetEndDate: Date?
    var pausedRemaining: TimeInterval?
    var runID: UUID
    var completionFiredForRunID: UUID?
}

final class TimerService: ObservableObject {
    enum Preset: Int, CaseIterable, Identifiable {
        case oneMin = 60
        case threeMin = 180
        case fiveMin = 300
        case tenMin = 600
        case fifteenMin = 900
        case twentyFiveMin = 1500

        var id: Int { rawValue }
        var seconds: TimeInterval { TimeInterval(rawValue) }
        var title: String { "\(rawValue / 60)분" }
    }

    enum DialStepMode: Equatable {
        case fineOneSecond
        case standardFifteenSeconds
        case fastOneMinute

        var stepSeconds: TimeInterval {
            switch self {
            case .fineOneSecond:
                return 1
            case .standardFifteenSeconds:
                return 15
            case .fastOneMinute:
                return 60
            }
        }
    }

    static let presets: [TimeInterval] = [60, 180, 300, 600, 900, 1500]
    static let dialSecondsPerRevolution: TimeInterval = 60 * 60
    static let dialMinSeconds: TimeInterval = 5
    static let dialMaxSeconds: TimeInterval = 60 * 60
    static let maxAllowedSeconds: TimeInterval = 60 * 60 * 12
    static let defaultDuration: TimeInterval = 5 * 60

    @Published private(set) var phase: NotchTimerPhase = .idle
    @Published private(set) var totalDuration: TimeInterval = TimerService.defaultDuration
    @Published private(set) var remainingSeconds: TimeInterval = TimerService.defaultDuration
    @Published private(set) var completionCount: Int = 0
    @Published var title: String = "타이머"
    @Published var customMinutesInput: Int = 5
    @Published var customSecondsInput: Int = 0

    // Circular dial & inline time editing state
    @Published private(set) var isDraggingDial: Bool = false
    @Published private(set) var dialDraftSeconds: TimeInterval?
    @Published private(set) var isEditingTimeText: Bool = false
    @Published var timeInputText: String = "05:00"
    @Published private(set) var timeInputError: String?

    private var dialAccumulatedRawSeconds: TimeInterval = TimerService.defaultDuration
    private var previousDialAngleRadians: Double?

    var customMinutes: Int {
        get { customMinutesInput }
        set { customMinutesInput = newValue }
    }

    var customSeconds: Int {
        get { customSecondsInput }
        set { customSecondsInput = newValue }
    }

    var isVisibleInCollapsedNotch: Bool {
        isActive
    }

    /// True while the user is actively dragging the circular dial or editing the inline time field.
    /// Used by `NotchPanelController` to suppress hover-exit auto-collapse.
    var isUserInteracting: Bool {
        isDraggingDial || isEditingTimeText
    }

    private let defaults: UserDefaults
    private let persistenceKey: String
    private let nowProvider: () -> Date
    private let uptimeProvider: () -> TimeInterval
    private let soundEffectRunner: () -> Void

    private var targetEndDate: Date?
    private var targetEndUptime: TimeInterval?
    private var runID = UUID()
    private var completionFiredForRunID: UUID?
    private var ticker: Timer?
    private var wakeObserver: NSObjectProtocol?

    init(
        defaults: UserDefaults = .standard,
        persistenceKey: String = "notchda.timer.persistedState.v1",
        nowProvider: @escaping () -> Date = { Date() },
        uptimeProvider: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        soundEffectRunner: @escaping () -> Void = {
            if AppSettings.shared.timerSoundEnabled {
                if let sound = NSSound(named: NSSound.Name("Glass")) {
                    sound.play()
                } else {
                    NSSound.beep()
                }
            }
        },
        observeWorkspaceWake: Bool = true
    ) {
        self.defaults = defaults
        self.persistenceKey = persistenceKey
        self.nowProvider = nowProvider
        self.uptimeProvider = uptimeProvider
        self.soundEffectRunner = soundEffectRunner

        restorePersistedState()

        if observeWorkspaceWake {
            wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.handleSystemWake()
                }
            }
        }
    }

    deinit {
        ticker?.invalidate()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
    }

    var isActive: Bool {
        switch phase {
        case .running, .paused, .completed:
            return true
        case .idle:
            return false
        }
    }

    /// Effective seconds shown in the circular dial and center readout (respects in-flight dial drag).
    var effectiveDialSeconds: TimeInterval {
        if let draft = dialDraftSeconds, isDraggingDial {
            return draft
        }
        switch phase {
        case .idle:
            return totalDuration
        case .running, .paused:
            return remainingSeconds
        case .completed:
            return 0
        }
    }

    /// Normalized 0...1 fraction around the 60-minute dial ring.
    var dialNormalizedFraction: Double {
        let clamped = max(0, min(effectiveDialSeconds, Self.dialSecondsPerRevolution))
        return clamped / Self.dialSecondsPerRevolution
    }

    var displayCeilingSeconds: Int {
        if let draft = dialDraftSeconds, isDraggingDial {
            return max(0, Int(ceil(draft)))
        }
        switch phase {
        case .idle:
            return max(0, Int(ceil(totalDuration)))
        case .running, .paused:
            return max(0, Int(ceil(remainingSeconds - 0.0001)))
        case .completed:
            return 0
        }
    }

    /// True when the timer is actively counting down in its final 10 seconds (1...10s).
    /// Paused timers deliberately return false so urgent pulsing stops while paused.
    var isInFinalTenSeconds: Bool {
        guard phase == .running else { return false }
        let whole = max(0, Int(ceil(remainingSeconds - 0.0001)))
        return whole >= 1 && whole <= 10
    }

    /// True when the collapsed notch should use the urgent timer layout (final 10s or just completed).
    var showsUrgentCollapsedPresentation: Bool {
        isInFinalTenSeconds || phase == .completed
    }

    var formattedRemaining: String {
        Self.formatDuration(seconds: displayCeilingSeconds)
    }

    var formattedDialReadout: String {
        formattedRemaining
    }

    var configuredDuration: TimeInterval {
        totalDuration
    }

    var compactBadgeText: String {
        switch phase {
        case .completed:
            return "완료"
        case .idle, .running, .paused:
            let sec = max(0, Int(ceil((phase == .idle ? totalDuration : remainingSeconds) - 0.0001)))
            if isInFinalTenSeconds {
                return "\(sec)초"
            }
            return Self.formatCompactDuration(seconds: sec)
        }
    }

    var progress: Double {
        guard totalDuration > 0 else { return 0 }
        switch phase {
        case .idle:
            return 0
        case .running, .paused:
            return min(1, max(0, 1 - (remainingSeconds / totalDuration)))
        case .completed:
            return 1
        }
    }

    // MARK: - Circular Dial Manipulation

    /// Computes shortest signed angular delta in radians in `[-pi, +pi]`.
    /// Prevents discontinuities across the `0° / 360°` (`-pi / +pi`) wrap boundary.
    static func signedAngleDeltaRadians(from previousAngle: Double, to currentAngle: Double) -> Double {
        let diff = currentAngle - previousAngle
        return atan2(sin(diff), cos(diff))
    }

    /// Computes the next dial duration from an incremental angle change without wrapping across 0m <-> 60m.
    static func durationAfterDialAngleDelta(
        currentDuration: TimeInterval,
        previousAngleRadians: Double,
        currentAngleRadians: Double,
        secondsPerRevolution: TimeInterval = TimerService.dialSecondsPerRevolution,
        minSeconds: TimeInterval = TimerService.dialMinSeconds,
        maxSeconds: TimeInterval = TimerService.dialMaxSeconds
    ) -> TimeInterval {
        let deltaRadians = signedAngleDeltaRadians(from: previousAngleRadians, to: currentAngleRadians)
        // Guard against impossible single-sample jumps (> 150 degrees in one frame)
        let clampedDeltaRadians = max(-Double.pi * 0.75, min(Double.pi * 0.75, deltaRadians))
        let deltaSeconds = (clampedDeltaRadians / (2.0 * Double.pi)) * secondsPerRevolution
        return max(minSeconds, min(maxSeconds, currentDuration + deltaSeconds))
    }

    static func quantizeDialDuration(
        _ rawSeconds: TimeInterval,
        stepMode: DialStepMode,
        minSeconds: TimeInterval = TimerService.dialMinSeconds,
        maxSeconds: TimeInterval = TimerService.dialMaxSeconds
    ) -> TimeInterval {
        let step = stepMode.stepSeconds
        let snapped: TimeInterval
        if step <= 1 {
            snapped = round(rawSeconds)
        } else if rawSeconds < 60 && stepMode == .standardFifteenSeconds {
            // Under 1 minute, allow 5-second granularity even in standard mode
            snapped = (rawSeconds / 5.0).rounded() * 5.0
        } else {
            snapped = (rawSeconds / step).rounded() * step
        }
        return max(minSeconds, min(maxSeconds, snapped))
    }

    func beginDialInteraction(initialAngleRadians: Double) {
        if isEditingTimeText {
            cancelTimeTextEditing()
        }
        let startingSeconds: TimeInterval
        switch phase {
        case .idle:
            startingSeconds = totalDuration
        case .running, .paused:
            startingSeconds = max(Self.dialMinSeconds, remainingSeconds)
        case .completed:
            startingSeconds = totalDuration
        }
        let clampedStart = max(Self.dialMinSeconds, min(Self.dialMaxSeconds, startingSeconds))
        isDraggingDial = true
        dialAccumulatedRawSeconds = clampedStart
        dialDraftSeconds = clampedStart
        previousDialAngleRadians = initialAngleRadians
    }

    func updateDialInteraction(currentAngleRadians: Double, stepMode: DialStepMode = .standardFifteenSeconds) {
        guard isDraggingDial else {
            beginDialInteraction(initialAngleRadians: currentAngleRadians)
            return
        }
        guard let previousAngle = previousDialAngleRadians else {
            previousDialAngleRadians = currentAngleRadians
            return
        }

        let nextRaw = Self.durationAfterDialAngleDelta(
            currentDuration: dialAccumulatedRawSeconds,
            previousAngleRadians: previousAngle,
            currentAngleRadians: currentAngleRadians
        )
        previousDialAngleRadians = currentAngleRadians
        dialAccumulatedRawSeconds = nextRaw

        let quantized = Self.quantizeDialDuration(nextRaw, stepMode: stepMode)
        dialDraftSeconds = quantized
        syncInputs(from: quantized)
        if phase == .idle {
            totalDuration = quantized
            remainingSeconds = quantized
        }
    }

    func endDialInteraction(commit: Bool = true) {
        let finalized = dialDraftSeconds
        isDraggingDial = false
        dialDraftSeconds = nil
        previousDialAngleRadians = nil

        guard commit, let seconds = finalized else { return }
        applyConfiguredDuration(seconds, startIfIdle: false)
    }

    func beginDialInteraction(atAngleRadians: Double) {
        beginDialInteraction(initialAngleRadians: atAngleRadians)
    }

    func updateDialInteraction(toAngleRadians: Double, stepMode: DialStepMode = .standardFifteenSeconds) {
        updateDialInteraction(currentAngleRadians: toAngleRadians, stepMode: stepMode)
    }

    func stepDuration(by deltaSeconds: TimeInterval) {
        let base = effectiveDialSeconds
        let next = max(Self.dialMinSeconds, min(Self.maxAllowedSeconds, base + deltaSeconds))
        applyConfiguredDuration(next, startIfIdle: false)
    }

    func stepDuration(by steps: Int) {
        guard steps != 0 else { return }
        let base = effectiveDialSeconds
        let stepSize: TimeInterval = base < 60 ? 5 : 15
        stepDuration(by: TimeInterval(steps) * stepSize)
    }

    // MARK: - Inline Center Time Input (mm:ss / m:ss)

    /// Parses `"mm:ss"`, `"m:ss"`, `"hh:mm:ss"`, `"10m"`, `"45s"`, or plain minutes `"5"` into seconds.
    static func parseTimeInput(_ rawInput: String) -> TimeInterval? {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return nil }

        if trimmed.contains(":") {
            let parts = trimmed.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count == 2 || parts.count == 3 else { return nil }
            if parts.count == 2 {
                guard let minutes = Int(parts[0]),
                      let seconds = Int(parts[1]),
                      minutes >= 0,
                      (0..<60).contains(seconds) else {
                    return nil
                }
                let total = TimeInterval(minutes * 60 + seconds)
                guard total >= 1 && total <= maxAllowedSeconds else { return nil }
                return total
            } else {
                guard let hours = Int(parts[0]),
                      let minutes = Int(parts[1]),
                      let seconds = Int(parts[2]),
                      hours >= 0,
                      (0..<60).contains(minutes),
                      (0..<60).contains(seconds) else {
                    return nil
                }
                let total = TimeInterval(hours * 3600 + minutes * 60 + seconds)
                guard total >= 1 && total <= maxAllowedSeconds else { return nil }
                return total
            }
        }

        if trimmed.hasSuffix("s") || trimmed.hasSuffix("초") {
            let numberPart = trimmed.replacingOccurrences(of: "초", with: "").dropLast(trimmed.hasSuffix("s") ? 1 : 0)
            guard let secs = Int(numberPart.trimmingCharacters(in: .whitespaces)),
                  secs >= 1,
                  TimeInterval(secs) <= maxAllowedSeconds else {
                return nil
            }
            return TimeInterval(secs)
        }

        if trimmed.hasSuffix("m") || trimmed.hasSuffix("분") {
            let numberPart = trimmed.replacingOccurrences(of: "분", with: "").dropLast(trimmed.hasSuffix("m") ? 1 : 0)
            guard let mins = Int(numberPart.trimmingCharacters(in: .whitespaces)),
                  mins >= 1,
                  TimeInterval(mins * 60) <= maxAllowedSeconds else {
                return nil
            }
            return TimeInterval(mins * 60)
        }

        if let minutesOnly = Int(trimmed), minutesOnly >= 1 {
            let total = TimeInterval(minutesOnly * 60)
            guard total <= maxAllowedSeconds else { return nil }
            return total
        }

        return nil
    }

    func beginTimeTextEditing() {
        if isDraggingDial {
            endDialInteraction(commit: false)
        }
        timeInputText = Self.formatDuration(seconds: displayCeilingSeconds)
        timeInputError = nil
        isEditingTimeText = true
    }

    @discardableResult
    func commitTimeTextEditing(startImmediately: Bool = false) -> Bool {
        guard let parsed = Self.parseTimeInput(timeInputText) else {
            timeInputError = "mm:ss 형식으로 입력 (예: 05:30)"
            return false
        }
        timeInputError = nil
        isEditingTimeText = false
        applyConfiguredDuration(parsed, startIfIdle: startImmediately)
        return true
    }

    func cancelTimeTextEditing() {
        timeInputError = nil
        isEditingTimeText = false
    }

    /// Unified setter for dial, inline text input, and presets.
    /// Safely updates idle, paused, running, or completed timers without duplicate alerts.
    func applyConfiguredDuration(_ seconds: TimeInterval, startIfIdle: Bool = false) {
        let clamped = max(1, min(seconds, Self.maxAllowedSeconds))
        syncInputs(from: clamped)

        switch phase {
        case .idle:
            totalDuration = clamped
            remainingSeconds = clamped
            if startIfIdle {
                start(duration: clamped)
            } else {
                persistState()
            }
        case .running:
            // Seamlessly re-anchor the active countdown to the newly configured duration
            // with a fresh runID so completion never double-fires.
            totalDuration = max(totalDuration, clamped)
            remainingSeconds = clamped
            let now = nowProvider()
            let uptime = uptimeProvider()
            runID = UUID()
            completionFiredForRunID = nil
            targetEndDate = now.addingTimeInterval(clamped)
            targetEndUptime = uptime + clamped
            persistState()
            scheduleTickerIfNeeded()
        case .paused:
            totalDuration = max(totalDuration, clamped)
            remainingSeconds = clamped
            runID = UUID()
            completionFiredForRunID = nil
            persistState()
        case .completed:
            stopTicker()
            totalDuration = clamped
            remainingSeconds = clamped
            targetEndDate = nil
            targetEndUptime = nil
            completionFiredForRunID = nil
            if startIfIdle {
                start(duration: clamped)
            } else {
                phase = .idle
                persistState()
            }
        }
    }

    private func syncInputs(from seconds: TimeInterval) {
        let whole = max(0, Int(seconds.rounded()))
        customMinutesInput = whole / 60
        customSecondsInput = whole % 60
        if !isEditingTimeText {
            timeInputText = Self.formatDuration(seconds: whole)
        }
    }

    // MARK: - Presets & Lifecycle

    func selectPreset(seconds: TimeInterval, startImmediately: Bool = true) {
        if isEditingTimeText {
            cancelTimeTextEditing()
        }
        let clamped = max(1, min(seconds, Self.maxAllowedSeconds))
        totalDuration = clamped
        syncInputs(from: clamped)
        if startImmediately {
            start(duration: clamped)
        } else {
            applyConfiguredDuration(clamped, startIfIdle: false)
        }
    }

    func startFromCustomInput() {
        let total = TimeInterval(max(0, customMinutesInput) * 60 + max(0, min(59, customSecondsInput)))
        guard total >= 1 else { return }
        start(duration: total)
    }

    func start(seconds: TimeInterval, title: String = "타이머") {
        self.title = title
        start(duration: seconds)
    }

    func startCustom(minutes: Int, seconds: Int = 0) {
        customMinutesInput = max(0, minutes)
        customSecondsInput = max(0, min(59, seconds))
        title = "타이머"
        startFromCustomInput()
    }

    func dismissCompleted() {
        acknowledgeCompletion()
    }

    func startConfigured() {
        start()
    }

    func start(duration: TimeInterval? = nil) {
        if isEditingTimeText {
            _ = commitTimeTextEditing(startImmediately: false)
        }
        let resolvedDuration = max(1, min(duration ?? totalDuration, Self.maxAllowedSeconds))
        totalDuration = resolvedDuration
        remainingSeconds = resolvedDuration
        syncInputs(from: resolvedDuration)

        let now = nowProvider()
        let uptime = uptimeProvider()
        runID = UUID()
        completionFiredForRunID = nil
        targetEndDate = now.addingTimeInterval(resolvedDuration)
        targetEndUptime = uptime + resolvedDuration
        phase = .running
        persistState()
        scheduleTickerIfNeeded()
    }

    func pause() {
        guard phase == .running else { return }
        refreshRemainingTime()
        if phase == .completed {
            return
        }
        targetEndDate = nil
        targetEndUptime = nil
        phase = .paused
        stopTicker()
        persistState()
    }

    func resume() {
        guard phase == .paused else { return }
        let remaining = max(0.1, remainingSeconds)
        let now = nowProvider()
        let uptime = uptimeProvider()
        targetEndDate = now.addingTimeInterval(remaining)
        targetEndUptime = uptime + remaining
        phase = .running
        persistState()
        scheduleTickerIfNeeded()
    }

    func togglePauseResume() {
        switch phase {
        case .running:
            pause()
        case .paused:
            resume()
        case .completed:
            restart()
        case .idle:
            start(duration: totalDuration)
        }
    }

    func cancel() {
        stopTicker()
        isDraggingDial = false
        dialDraftSeconds = nil
        previousDialAngleRadians = nil
        phase = .idle
        targetEndDate = nil
        targetEndUptime = nil
        remainingSeconds = totalDuration
        completionFiredForRunID = nil
        syncInputs(from: totalDuration)
        persistState()
    }

    func restart() {
        start(duration: totalDuration)
    }

    func acknowledgeCompletion() {
        guard phase == .completed else { return }
        cancel()
    }

    func tick() {
        refreshRemainingTime()
    }

    func handleSystemWake() {
        guard phase == .running, let targetEndDate else { return }
        let now = nowProvider()
        let wallRemaining = targetEndDate.timeIntervalSince(now)
        targetEndUptime = uptimeProvider() + wallRemaining
        refreshRemainingTime()
    }

    func resolvedCollapsedActivity(musicOrnamentEligible: Bool) -> CollapsedNotchActivity {
        switch phase {
        case .idle:
            return musicOrnamentEligible ? .music : .none
        case .running:
            if isInFinalTenSeconds {
                return .timerUrgent
            }
            return musicOrnamentEligible ? .musicAndTimer : .timerNormal
        case .paused:
            return musicOrnamentEligible ? .musicAndTimer : .timerNormal
        case .completed:
            return .timerUrgent
        }
    }

    // MARK: - Private

    private func refreshRemainingTime() {
        guard phase == .running else { return }
        let now = nowProvider()
        let wallRemaining = targetEndDate?.timeIntervalSince(now) ?? 0
        let monotonicRemaining: TimeInterval
        if let targetEndUptime {
            monotonicRemaining = targetEndUptime - uptimeProvider()
        } else {
            monotonicRemaining = wallRemaining
        }

        // Prefer monotonic clock during continuous wake unless wall-clock jumped (e.g. sleep/wake)
        let effectiveRemaining: TimeInterval
        if abs(wallRemaining - monotonicRemaining) > 1.5 {
            effectiveRemaining = wallRemaining
            targetEndUptime = uptimeProvider() + wallRemaining
        } else {
            effectiveRemaining = monotonicRemaining
        }

        if effectiveRemaining <= 0 {
            remainingSeconds = 0
            targetEndDate = nil
            targetEndUptime = nil
            phase = .completed
            stopTicker()
            fireCompletionIfNeeded()
            persistState()
        } else {
            remainingSeconds = effectiveRemaining
        }
    }

    private func fireCompletionIfNeeded() {
        guard completionFiredForRunID != runID else { return }
        completionFiredForRunID = runID
        completionCount += 1
        soundEffectRunner()
    }

    private func scheduleTickerIfNeeded() {
        stopTicker()
        guard phase == .running else { return }
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshRemainingTime()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
    }

    private func persistState() {
        let state = PersistedTimerState(
            phase: phase,
            totalDuration: totalDuration,
            targetEndDate: targetEndDate,
            pausedRemaining: phase == .paused ? remainingSeconds : nil,
            runID: runID,
            completionFiredForRunID: completionFiredForRunID
        )
        if let data = try? JSONEncoder().encode(state) {
            defaults.set(data, forKey: persistenceKey)
        }
    }

    private func restorePersistedState() {
        guard let data = defaults.data(forKey: persistenceKey),
              let state = try? JSONDecoder().decode(PersistedTimerState.self, from: data),
              state.totalDuration.isFinite, state.totalDuration >= 1,
              state.totalDuration <= Self.maxAllowedSeconds else {
            return
        }

        // An idle draft is not a countdown to resume. Every new launch starts at
        // five minutes, while running/paused timers keep their actual remaining time.
        guard state.phase != .idle else {
            syncInputs(from: Self.defaultDuration)
            persistState()
            return
        }

        totalDuration = max(1, state.totalDuration)
        syncInputs(from: totalDuration)
        runID = state.runID
        completionFiredForRunID = state.completionFiredForRunID

        switch state.phase {
        case .idle:
            phase = .idle
            remainingSeconds = totalDuration
        case .paused:
            let paused = max(0.1, min(totalDuration, state.pausedRemaining ?? totalDuration))
            remainingSeconds = paused
            phase = .paused
        case .completed:
            remainingSeconds = 0
            phase = .completed
        case .running:
            if let endDate = state.targetEndDate {
                let remaining = endDate.timeIntervalSince(nowProvider())
                if remaining <= 0 {
                    remainingSeconds = 0
                    phase = .completed
                    fireCompletionIfNeeded()
                    persistState()
                } else {
                    remainingSeconds = remaining
                    targetEndDate = endDate
                    targetEndUptime = uptimeProvider() + remaining
                    phase = .running
                    scheduleTickerIfNeeded()
                }
            } else {
                phase = .idle
                remainingSeconds = totalDuration
            }
        }
    }

    static func formatDuration(seconds: Int) -> String {
        let clamped = max(0, seconds)
        let hours = clamped / 3600
        let minutes = (clamped % 3600) / 60
        let secs = clamped % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }

    static func formatCompactDuration(seconds: Int) -> String {
        let clamped = max(0, seconds)
        let hours = clamped / 3600
        let minutes = (clamped % 3600) / 60
        let secs = clamped % 60
        if hours > 0 {
            return String(format: "%dh%02dm", hours, minutes)
        }
        return String(format: "%d:%02d", minutes, secs)
    }
}
