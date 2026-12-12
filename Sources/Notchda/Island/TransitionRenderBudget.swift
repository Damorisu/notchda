import QuartzCore

/// Reserve alternate procedural frames for shell layout during its spring tail.
/// The existing presentation stays visible; timers resume their normal rate immediately.
enum TransitionRenderBudget {
    static let enabled: Bool = {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "--transition-throttle"),
              arguments.indices.contains(index + 1) else { return true }
        return arguments[index + 1] != "off"
    }()
    private static var until = 0.0
    static func begin() { until = CACurrentMediaTime() + 0.8 }
    static func shouldRender(last: inout Double) -> Bool {
        let now = CACurrentMediaTime()
        if enabled && now < until && now - last < 1.0 / 15.0 { return false }
        last = now
        return true
    }
}
