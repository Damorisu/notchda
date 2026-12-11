import Foundation

/// Polls `condition` until it holds or `timeout` passes, yielding to the main
/// actor in between so scheduled work can run.
func eventually(timeout: TimeInterval = 1, _ condition: () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition() {
        guard Date() < deadline else { return false }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return true
}
