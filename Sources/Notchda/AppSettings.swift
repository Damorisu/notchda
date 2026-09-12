import Combine
import Foundation

final class AppSettings: ObservableObject {
    private enum Key {
        static let screenPolicy = "notchda.screenPolicy"
        static let autoCollapseDelay = "notchda.autoCollapseDelay"
        static let reduceMotion = "notchda.reduceMotion"
    }

    private let defaults: UserDefaults

    @Published var screenPolicy: ScreenPolicy {
        didSet { defaults.set(screenPolicy.rawValue, forKey: Key.screenPolicy) }
    }

    @Published var autoCollapseDelay: Double {
        didSet { defaults.set(autoCollapseDelay, forKey: Key.autoCollapseDelay) }
    }

    @Published var reduceMotion: Bool {
        didSet { defaults.set(reduceMotion, forKey: Key.reduceMotion) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.screenPolicy: ScreenPolicy.notchedDisplay.rawValue,
            Key.autoCollapseDelay: 0.32,
            Key.reduceMotion: false
        ])

        screenPolicy = ScreenPolicy(rawValue: defaults.string(forKey: Key.screenPolicy) ?? "") ?? .notchedDisplay
        let delay = defaults.double(forKey: Key.autoCollapseDelay)
        autoCollapseDelay = (delay >= 0.2 && delay <= 1.5) ? delay : 0.32
        reduceMotion = defaults.bool(forKey: Key.reduceMotion)
    }
}
