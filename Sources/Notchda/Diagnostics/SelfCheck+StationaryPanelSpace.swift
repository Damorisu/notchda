import AppKit
import CryptoKit
import Foundation
import Observation
import os

extension SelfCheck {
    static func checkStationaryPanelSpace(failures: inout [String]) {
        var creationCount = 0
        var placements: [CGWindowID] = []
        var destroyed: [UInt64] = []
        var memberships: [UInt64]? = [91]
        let space = StationaryPanelSpace(backend: .init(
            create: { creationCount += 1; return 91 },
            placeWindow: { window, _ in placements.append(window) },
            windowSpaces: { _ in memberships },
            destroy: { destroyed.append($0) }
        ))
        expect(!space.attach(windowNumber: -1) && creationCount == 0, "invalid panel IDs never create a Space", failures: &failures)
        expect(space.attach(windowNumber: 45), "panel belongs exclusively to the independent Space", failures: &failures)
        expect(space.attach(windowNumber: 45) && creationCount == 1, "Space transitions reuse one independent Space", failures: &failures)
        expect(placements == [45, 45], "only the supplied panel is attached", failures: &failures)
        memberships = [91, 7]
        expect(!space.attach(windowNumber: 45), "a remaining desktop copy is reported as a failure", failures: &failures)
        memberships = nil
        expect(!space.attach(windowNumber: 45), "unavailable membership is not reported as success", failures: &failures)
        space.stop()
        space.stop()
        expect(destroyed == [91] && space.identifier == nil, "shutdown destroys the private Space exactly once", failures: &failures)
        expect(!StationaryPanelSpace(backend: nil).attach(windowNumber: 45), "missing private APIs preserve the AppKit fallback", failures: &failures)
    }

}
