import Foundation
import Observation

// The owner cancels each returned Task; nonisolated deinit may also cancel it.
@discardableResult
func runAfter(_ delay: TimeInterval, _ action: @escaping @MainActor () -> Void) -> Task<Void, Never> {
    Task { @MainActor in
        try? await Task.sleep(for: .seconds(delay))
        guard !Task.isCancelled else { return }
        action()
    }
}

func runEvery(_ interval: TimeInterval, _ action: @escaping @MainActor () -> Void) -> Task<Void, Never> {
    Task { @MainActor in
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(interval))
            guard !Task.isCancelled else { return }
            action()
        }
    }
}

func observeNotifications(
    _ name: Notification.Name,
    on center: NotificationCenter = .default,
    object: (any AnyObject & Sendable)? = nil,
    _ action: @escaping @MainActor () -> Void
) -> Task<Void, Never> {
    Task { @MainActor in
        for await _ in center.notifications(named: name, object: object).map({ _ in () }) {
            action()
        }
    }
}

func observeNotifications<T: Sendable>(
    _ name: Notification.Name,
    on center: NotificationCenter = .default,
    object: (any AnyObject & Sendable)? = nil,
    transform: @escaping @Sendable (Notification) -> T?,
    _ action: @escaping @MainActor (T) -> Void
) -> Task<Void, Never> {
    Task { @MainActor in
        for await value in center.notifications(named: name, object: object).compactMap({ transform($0) }) {
            action(value)
        }
    }
}

/// Re-reads `value` after any observable property it touched changes and
/// passes the result to `onChange` (deduplicated). Stops when the returned
/// loop is released.
final class ObservationLoop {
    fileprivate var track: (@MainActor (ObservationLoop) -> Void)?
}

func observe<Value: Equatable>(
    _ value: @escaping @MainActor () -> Value,
    initial: Bool = true,
    _ onChange: @escaping @MainActor (Value) -> Void
) -> ObservationLoop {
    let loop = ObservationLoop()
    var last: Value?
    var isFirst = true
    loop.track = { loop in
        let current = withObservationTracking {
            value()
        } onChange: { [weak loop] in
            Task { @MainActor in
                guard let loop else { return }
                loop.track?(loop)
            }
        }
        let shouldReport = isFirst ? initial : current != last
        isFirst = false
        last = current
        if shouldReport { onChange(current) }
    }
    loop.track?(loop)
    return loop
}
