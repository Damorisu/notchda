import Foundation
import Testing
@testable import Notchda

@Suite struct MainActorTasksTests {
    @Test func testNotificationsPostedFromBackgroundReachMainActor() async throws {
        let center = NotificationCenter()
        let name = Notification.Name(UUID().uuidString)
        var received = 0
        let observer = observeNotifications(name, on: center) { received += 1 }
        defer { observer.cancel() }
        // Posting repeatedly also allows the observer task to finish registering.
        for _ in 0..<100 {
            await Task.detached { center.post(name: name, object: nil) }.value
            if received > 0 { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(received > 0)
    }
}
