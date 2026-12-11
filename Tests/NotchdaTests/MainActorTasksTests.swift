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

extension MainActorTasksTests {
    @Test func testObservationReregistersAndDeduplicates() async throws {
        let settings = AppSettings(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        var values: [Bool] = []
        let loop = observe({ settings.reduceMotion }, initial: false) { values.append($0) }
        let original = settings.reduceMotion
        settings.reduceMotion = !original
        for _ in 0..<100 where values.isEmpty { try await Task.sleep(for: .milliseconds(1)) }
        #expect(values == [!original])
        settings.reduceMotion = !original
        for _ in 0..<5 { await Task.yield() }
        #expect(values == [!original])
        settings.reduceMotion = original
        for _ in 0..<100 where values.count < 2 { try await Task.sleep(for: .milliseconds(1)) }
        #expect(values == [!original, original])
        withExtendedLifetime(loop) {}
    }

    @Test func testObservationReleaseStopsPendingCallback() async {
        let settings = AppSettings(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        var received = 0
        var loop: ObservationLoop? = observe({ settings.reduceMotion }) { _ in received += 1 }
        weak let releasedLoop = loop
        #expect(received == 1)
        settings.reduceMotion.toggle()
        loop = nil
        #expect(releasedLoop == nil)
        for _ in 0..<5 { await Task.yield() }
        #expect(received == 1)
    }
}
