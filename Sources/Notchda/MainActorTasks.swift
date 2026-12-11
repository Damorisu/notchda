import Foundation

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
