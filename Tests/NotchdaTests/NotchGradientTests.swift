import Foundation
import Testing
@testable import Notchda

@Suite struct NotchGradientTests {
    @Test func blackHeaderAndSoftEndpoint() {
        #expect(NotchGradient.opacity(at: -1) == 1)
        #expect(NotchGradient.opacity(at: 0) == 1)
        #expect(abs(NotchGradient.opacity(at: 0.5) - 0.55) < 1e-12)
        #expect(abs(NotchGradient.opacity(at: 1) - 0.10) < 1e-12)
        #expect(NotchGradient.opacity(at: 2) == NotchGradient.opacity(at: 1))
        // A constant header meets the fade with zero slope and curvature.
        let epsilon: CGFloat = 0.0001
        #expect(abs(NotchGradient.opacity(at: epsilon) - 1) < 1e-10)
        #expect(abs(NotchGradient.opacity(at: 1 - epsilon) - 0.10) < 1e-10)
    }

    @Test func fadeNeverPausesOrReversesInsideBody() {
        for sample in 1...999 {
            let t = CGFloat(sample) / 1000
            #expect(NotchGradient.opacity(at: t) < NotchGradient.opacity(at: t - 0.001))
        }
    }
}
