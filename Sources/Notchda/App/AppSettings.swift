import Foundation
import Observation

@Observable
final class AppSettings {
    static let shared = AppSettings()

    private enum Key {
        static let reactsToAudio = "notchda.reactsToAudio"
        static let visualizationStyle = "notchda.visualizationStyle"
        static let screenPolicy = "notchda.screenPolicy"
        static let autoCollapseDelay = "notchda.autoCollapseDelay"
        static let reduceMotion = "notchda.reduceMotion"
        static let sourceOrnamentPolicies = "notchda.sourceOrnamentPolicies"
        static let timerSoundEnabled = "notchda.timerSoundEnabled"
        static let clipboardHistoryEnabled = "notchda.clipboardHistoryEnabled"
        static let clipboardHistoryPaused = "notchda.clipboardHistoryPaused"
        static let clipboardMaxItems = "notchda.clipboardMaxItems"
        static let clipboardRetentionDays = "notchda.clipboardRetentionDays"
        static let clipboardExcludedBundleIDs = "notchda.clipboardExcludedBundleIDs"
        static let weatherEnabled = "notchda.weatherEnabled"
        static let weatherManualCity = "notchda.weatherManualCity"
        static let calendarEnabled = "notchda.calendarEnabled"
    }

    static let defaultExcludedClipboardBundleIDs: [String] = [
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.bitwarden.desktop",
        "com.apple.keychainaccess",
        "com.apple.Passwords",
        "org.keepassxc.keepassxc",
        "com.dashlane.dashlanepck"
    ]

    private let defaults: UserDefaults

    var visualizationStyle: AudioVisualizationStyle {
        didSet { defaults.set(visualizationStyle.rawValue, forKey: Key.visualizationStyle) }
    }

    var reactsToAudio: Bool {
        didSet { defaults.set(reactsToAudio, forKey: Key.reactsToAudio) }
    }

    var screenPolicy: ScreenPolicy {
        didSet { defaults.set(screenPolicy.rawValue, forKey: Key.screenPolicy) }
    }

    var autoCollapseDelay: Double {
        didSet { defaults.set(autoCollapseDelay, forKey: Key.autoCollapseDelay) }
    }

    var reduceMotion: Bool {
        didSet { defaults.set(reduceMotion, forKey: Key.reduceMotion) }
    }

    var sourceOrnamentPolicies: [String: MediaSourceOrnamentPolicy] {
        didSet {
            let raw = sourceOrnamentPolicies.mapValues(\.rawValue)
            defaults.set(raw, forKey: Key.sourceOrnamentPolicies)
        }
    }

    var timerSoundEnabled: Bool {
        didSet { defaults.set(timerSoundEnabled, forKey: Key.timerSoundEnabled) }
    }

    var clipboardHistoryEnabled: Bool {
        didSet { defaults.set(clipboardHistoryEnabled, forKey: Key.clipboardHistoryEnabled) }
    }

    var clipboardHistoryPaused: Bool {
        didSet { defaults.set(clipboardHistoryPaused, forKey: Key.clipboardHistoryPaused) }
    }

    var clipboardMaxItems: Int {
        didSet {
            let clamped = min(max(clipboardMaxItems, 20), 500)
            if clamped != clipboardMaxItems {
                clipboardMaxItems = clamped
                return
            }
            defaults.set(clipboardMaxItems, forKey: Key.clipboardMaxItems)
        }
    }

    var clipboardRetentionDays: Int {
        didSet {
            let clamped = min(max(clipboardRetentionDays, 1), 90)
            if clamped != clipboardRetentionDays {
                clipboardRetentionDays = clamped
                return
            }
            defaults.set(clipboardRetentionDays, forKey: Key.clipboardRetentionDays)
        }
    }

    var clipboardExcludedBundleIDs: [String] {
        didSet { defaults.set(clipboardExcludedBundleIDs, forKey: Key.clipboardExcludedBundleIDs) }
    }

    var weatherEnabled: Bool {
        didSet { defaults.set(weatherEnabled, forKey: Key.weatherEnabled) }
    }

    var weatherManualCity: String {
        didSet { defaults.set(weatherManualCity, forKey: Key.weatherManualCity) }
    }

    var calendarEnabled: Bool {
        didSet { defaults.set(calendarEnabled, forKey: Key.calendarEnabled) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.visualizationStyle: AudioVisualizationStyle.mirrorPeak.rawValue,
            Key.reactsToAudio: false,
            Key.screenPolicy: ScreenPolicy.notchedDisplay.rawValue,
            Key.autoCollapseDelay: 0.32,
            Key.reduceMotion: false,
            Key.timerSoundEnabled: true,
            Key.clipboardHistoryEnabled: false,
            Key.clipboardHistoryPaused: false,
            Key.clipboardMaxItems: 200,
            Key.clipboardRetentionDays: 7,
            Key.clipboardExcludedBundleIDs: Self.defaultExcludedClipboardBundleIDs,
            Key.weatherEnabled: true,
            Key.weatherManualCity: "",
            Key.calendarEnabled: true
        ])

        visualizationStyle = AudioVisualizationStyle(rawValue: defaults.string(forKey: Key.visualizationStyle) ?? "") ?? .mirrorPeak
        reactsToAudio = defaults.bool(forKey: Key.reactsToAudio)
        screenPolicy = ScreenPolicy(rawValue: defaults.string(forKey: Key.screenPolicy) ?? "") ?? .notchedDisplay
        let delay = defaults.double(forKey: Key.autoCollapseDelay)
        autoCollapseDelay = (delay >= 0.2 && delay <= 1.5) ? delay : 0.32
        reduceMotion = defaults.bool(forKey: Key.reduceMotion)

        if let rawPolicies = defaults.dictionary(forKey: Key.sourceOrnamentPolicies) as? [String: String] {
            var parsed: [String: MediaSourceOrnamentPolicy] = [:]
            for (key, value) in rawPolicies {
                if let policy = MediaSourceOrnamentPolicy(rawValue: value) {
                    parsed[key] = policy
                }
            }
            sourceOrnamentPolicies = parsed
        } else {
            sourceOrnamentPolicies = [:]
        }

        timerSoundEnabled = defaults.bool(forKey: Key.timerSoundEnabled)
        clipboardHistoryEnabled = defaults.bool(forKey: Key.clipboardHistoryEnabled)
        clipboardHistoryPaused = defaults.bool(forKey: Key.clipboardHistoryPaused)

        let storedMaxItems = defaults.integer(forKey: Key.clipboardMaxItems)
        clipboardMaxItems = (storedMaxItems >= 20 && storedMaxItems <= 500) ? storedMaxItems : 200

        let storedDays = defaults.integer(forKey: Key.clipboardRetentionDays)
        clipboardRetentionDays = (storedDays >= 1 && storedDays <= 90) ? storedDays : 7

        if let excluded = defaults.stringArray(forKey: Key.clipboardExcludedBundleIDs) {
            clipboardExcludedBundleIDs = excluded
        } else {
            clipboardExcludedBundleIDs = Self.defaultExcludedClipboardBundleIDs
        }

        weatherEnabled = defaults.bool(forKey: Key.weatherEnabled)
        weatherManualCity = defaults.string(forKey: Key.weatherManualCity) ?? ""
        calendarEnabled = defaults.bool(forKey: Key.calendarEnabled)
    }

    func ornamentPolicy(forSourceKey sourceKey: String) -> MediaSourceOrnamentPolicy {
        guard !sourceKey.isEmpty else { return .automatic }
        return sourceOrnamentPolicies[sourceKey] ?? .automatic
    }

    func ornamentPolicy(for sourceKey: String) -> MediaSourceOrnamentPolicy {
        ornamentPolicy(forSourceKey: sourceKey)
    }

    func setOrnamentPolicy(_ policy: MediaSourceOrnamentPolicy, forSourceKey sourceKey: String) {
        guard !sourceKey.isEmpty else { return }
        if policy == .automatic {
            sourceOrnamentPolicies.removeValue(forKey: sourceKey)
        } else {
            sourceOrnamentPolicies[sourceKey] = policy
        }
    }

    func setOrnamentPolicy(_ policy: MediaSourceOrnamentPolicy, for sourceKey: String) {
        setOrnamentPolicy(policy, forSourceKey: sourceKey)
    }
}
