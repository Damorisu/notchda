import Foundation

// Small structured-concurrency replacements for `DispatchWorkItem`, repeating
// `Timer`s and block-based notification observers. Each returns a `Task` that
// the owner cancels; `Task` is `Sendable`, so a nonisolated `deinit` may cancel it.

/// Runs `action` on the main actor after `delay` unless cancelled first.
@discardableResult
func runAfter(_ delay: TimeInterval, _ action: @escaping @MainActor () -> Void) -> Task<Void, Never> {
    Task { @MainActor in
        try? await Task.sleep(for: .seconds(delay))
        guard !Task.isCancelled else { return }
        action()
    }
}

/// Runs `action` on the main actor every `interval` until cancelled.
func runEvery(_ interval: TimeInterval, _ action: @escaping @MainActor () -> Void) -> Task<Void, Never> {
    Task { @MainActor in
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(interval))
            guard !Task.isCancelled else { return }
            action()
        }
    }
}

/// Calls `action` on the main actor for every `name` posted on `center` until cancelled.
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
