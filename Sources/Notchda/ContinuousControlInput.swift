import Combine
import Foundation

/// Coalesces hardware IO to display cadence while the visual fill follows every drag sample.
/// Finishing a drag always sends its final value; values are never snapped to a grid.
final class ContinuousControlInput: ObservableObject {
    private let now: () -> TimeInterval
    private let interval: TimeInterval = 1.0 / 60.0
    private var lastWriteTime: TimeInterval = -.infinity
    private var lastWrittenValue: Double?
    private var pending: (value: Double, write: (Double) -> Void)?
    private var scheduledWrite: Task<Void, Never>?

    init(now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.now = now
    }

    deinit { scheduledWrite?.cancel() }

    func submit(_ value: Double, write: @escaping (Double) -> Void) {
        pending = (HardwareLevelPolicy.clamp(value), write)
        let elapsed = now() - lastWriteTime
        if elapsed >= interval {
            flush()
        } else if scheduledWrite == nil {
            scheduledWrite = runAfter(max(0, interval - elapsed)) { [weak self] in self?.flush() }
        }
    }

    func finish() {
        flush()
        // A new interaction can retry a previously rejected hardware value.
        lastWrittenValue = nil
    }

    private func flush() {
        scheduledWrite?.cancel()
        scheduledWrite = nil
        guard let next = pending else { return }
        pending = nil
        if let lastWrittenValue, HardwareLevelPolicy.valuesMatch(lastWrittenValue, next.value) { return }
        lastWriteTime = now()
        lastWrittenValue = next.value
        next.write(next.value)
    }
}
