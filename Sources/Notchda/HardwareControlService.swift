import AppKit
import AudioToolbox
import Combine
import CoreAudio
import CoreGraphics
import Foundation
import IOKit

// MARK: - Unified 5%p Step Policy

/// Policy enforcing 5%p (`0, 5, 10, ..., 100%`) step control across Volume, Display Brightness,
/// and Keyboard Backlight panel manipulations while preserving external non-5% values (e.g. 37.5% from Option+Shift+F12).
enum HardwareStepPolicy {
    static let step: Double = 0.05
    static let stepCount: Int = 20
    /// Absorbs Float32 representation drift around exact 5% steps (e.g. Float(0.35) == 0.3500000238)
    /// without misclassifying genuine non-5% external values such as 37.5% (0.375) or 36% (0.36).
    static let exactStepEpsilon: Double = 0.002

    static func clamp(_ value: Double) -> Double {
        guard value.isFinite else { return 0.0 }
        return min(1.0, max(0.0, value))
    }

    /// Snaps a continuous panel drag/click position to the nearest 5%p step (`0.00, 0.05, ..., 1.00`).
    static func snap(_ value: Double) -> Double {
        let clamped = clamp(value)
        let index = Int((clamped * Double(stepCount)).rounded())
        let bounded = min(stepCount, max(0, index))
        return Double(bounded) * step
    }

    /// Returns the integer step index (`0...20`) for a snapped 5%p value.
    static func stepIndex(forSnapped value: Double) -> Int {
        let clamped = clamp(value)
        return min(stepCount, max(0, Int((clamped * Double(stepCount)).rounded())))
    }

    /// Checks whether `value` sits on an exact 5%p step within Float32 precision tolerance.
    static func isOnExactStep(_ value: Double) -> Bool {
        let clamped = clamp(value)
        let scaled = clamped * Double(stepCount)
        return abs(scaled - scaled.rounded()) <= (exactStepEpsilon * Double(stepCount))
    }

    /// Computes the next 5%p step when stepping up (`direction > 0`) or down (`direction < 0`) from `currentValue`.
    /// - If `currentValue` is an external non-5% value like `37.5%` (`0.375`), stepping up yields `40%` (`0.40`)
    ///   and stepping down yields `35%` (`0.35`).
    /// - If `currentValue` is already at a 5%p step like `35%` (`0.35`), stepping up yields `40%` (`0.40`)
    ///   and stepping down yields `30%` (`0.30`).
    static func steppedValue(from currentValue: Double, direction: Int) -> Double {
        guard direction != 0 else { return snap(currentValue) }
        let clamped = clamp(currentValue)
        let scaled = clamped * Double(stepCount)
        let nearest = scaled.rounded()
        let onExact = abs(scaled - nearest) <= (exactStepEpsilon * Double(stepCount))

        let targetIndex: Int
        if direction > 0 {
            if onExact {
                targetIndex = Int(nearest) + 1
            } else {
                targetIndex = Int(ceil(scaled))
            }
        } else {
            if onExact {
                targetIndex = Int(nearest) - 1
            } else {
                targetIndex = Int(floor(scaled))
            }
        }
        let bounded = min(stepCount, max(0, targetIndex))
        return Double(bounded) * step
    }

    /// Formats a `0.0...1.0` hardware level as a percentage string, preserving non-integer external values like `37.5%`.
    static func formatPercentage(_ value: Double) -> String {
        let pct = clamp(value) * 100.0
        let roundedInt = pct.rounded()
        if abs(pct - roundedInt) < 0.15 {
            return "\(Int(roundedInt))%"
        }
        let oneDecimal = (pct * 10.0).rounded() / 10.0
        if abs(oneDecimal - oneDecimal.rounded()) < 0.05 {
            return "\(Int(oneDecimal.rounded()))%"
        }
        return String(format: "%.1f%%", oneDecimal)
    }
}

// MARK: - Hardware State Models

enum DisplayTargetKind: String, Equatable {
    case builtIn
    case externalControllable
    case externalUnsupported
    case unavailable
}

struct DisplayBrightnessState: Equatable {
    var displayID: CGDirectDisplayID
    var displayName: String
    var kind: DisplayTargetKind
    var brightness: Float // 0.0 ... 1.0
    var isSupported: Bool
    var statusNote: String?
}

struct KeyboardBacklightState: Equatable {
    var keyboardID: UInt64
    var isSupported: Bool
    var brightness: Float // 0.0 ... 1.0
    var isAutoBrightnessEnabled: Bool
    var statusNote: String?
}

enum AudioTransportKind: String, Equatable {
    case builtIn = "내장 오디오"
    case bluetooth = "Bluetooth"
    case usb = "USB"
    case display = "외장 모니터 오디오"
    case airPlay = "AirPlay"
    case virtual = "가상 오디오"
    case unknown = "오디오 출력"
}

struct AudioOutputState: Equatable {
    var deviceID: AudioDeviceID = 0
    var deviceName: String = "시스템 출력"
    var transportKind: AudioTransportKind = .unknown
    var isSupported: Bool
    var isVolumeSettable: Bool = true
    var isMuteSettable: Bool = true
    var volume: Float // 0.0 ... 1.0
    var isMuted: Bool
    var statusNote: String? = nil
}

struct HardwareSliderState: Equatable {
    var isSupported: Bool
    var level: Double
    var isMuted: Bool = false
    var percentageText: String
    var statusText: String
    var hasWriteError: Bool = false

    init(
        isSupported: Bool,
        level: Double,
        isMuted: Bool = false,
        percentageText: String? = nil,
        statusText: String,
        hasWriteError: Bool = false
    ) {
        self.isSupported = isSupported
        self.level = level
        self.isMuted = isMuted
        self.percentageText = percentageText ?? HardwareStepPolicy.formatPercentage(level)
        self.statusText = statusText
        self.hasWriteError = hasWriteError
    }

    var formattedPercent: String { percentageText }
    var lastWriteFailed: Bool { hasWriteError }
}

protocol HardwareControlBackend: AnyObject {
    var onExternalChange: (() -> Void)? { get set }
    func readDisplayState(preferredScreen: NSScreen?) -> DisplayBrightnessState
    func setDisplayBrightness(_ value: Float, displayID: CGDirectDisplayID) -> Bool
    func readKeyboardState() -> KeyboardBacklightState
    func setKeyboardBrightness(_ value: Float, keyboardID: UInt64) -> Bool
    func setKeyboardAutoBrightness(_ enabled: Bool, keyboardID: UInt64) -> Bool
    func readAudioState() -> AudioOutputState
    func setAudioVolume(_ value: Float) -> Bool
    func setAudioMuted(_ muted: Bool) -> Bool
}

// MARK: - Isolated DisplayServices + IOKit Adapter

/// Private framework adapter for macOS display brightness.
/// Uses `DisplayServices.framework` (Apple Silicon & Intel standard system bridge used by Control Center)
/// with an `IODisplayParameters` fallback when available.
private final class DisplayBrightnessAdapter {
    typealias GetBrightnessFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    typealias SetBrightnessFn = @convention(c) (CGDirectDisplayID, Float) -> Int32
    typealias CanChangeBrightnessFn = @convention(c) (CGDirectDisplayID) -> Bool
    typealias RegisterNotificationFn = @convention(c) (
        CGDirectDisplayID,
        UnsafeMutableRawPointer?,
        @convention(c) (CFNotificationCenter?, UnsafeMutableRawPointer?, CFNotificationName?, UnsafeRawPointer?, CFDictionary?) -> Void
    ) -> Int32
    typealias UnregisterNotificationFn = @convention(c) (CGDirectDisplayID, UnsafeMutableRawPointer?) -> Void

    private var handle: UnsafeMutableRawPointer?
    private var getBrightnessFn: GetBrightnessFn?
    private var setBrightnessFn: SetBrightnessFn?
    private var canChangeBrightnessFn: CanChangeBrightnessFn?
    private var registerNotificationFn: RegisterNotificationFn?
    private var unregisterNotificationFn: UnregisterNotificationFn?
    private var registeredDisplayIDs = Set<CGDirectDisplayID>()
    var onBrightnessNotification: (() -> Void)?

    init() {
        let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
        guard let dl = dlopen(path, RTLD_LAZY) else { return }
        handle = dl
        if let sym = dlsym(dl, "DisplayServicesGetBrightness") {
            getBrightnessFn = unsafeBitCast(sym, to: GetBrightnessFn.self)
        }
        if let sym = dlsym(dl, "DisplayServicesSetBrightness") {
            setBrightnessFn = unsafeBitCast(sym, to: SetBrightnessFn.self)
        }
        if let sym = dlsym(dl, "DisplayServicesCanChangeBrightness") {
            canChangeBrightnessFn = unsafeBitCast(sym, to: CanChangeBrightnessFn.self)
        }
        if let sym = dlsym(dl, "DisplayServicesRegisterForBrightnessChangeNotifications") {
            registerNotificationFn = unsafeBitCast(sym, to: RegisterNotificationFn.self)
        }
        if let sym = dlsym(dl, "DisplayServicesUnregisterForBrightnessChangeNotifications") {
            unregisterNotificationFn = unsafeBitCast(sym, to: UnregisterNotificationFn.self)
        }
    }

    deinit {
        if let unregisterNotificationFn {
            let observer = Unmanaged.passUnretained(self).toOpaque()
            for id in registeredDisplayIDs {
                unregisterNotificationFn(id, observer)
            }
        }
    }

    func queryState(for screen: NSScreen?) -> DisplayBrightnessState {
        let resolvedScreen = screen ?? NSScreen.main ?? NSScreen.screens.first
        guard let targetScreen = resolvedScreen,
              let screenNumber = targetScreen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return DisplayBrightnessState(
                displayID: CGMainDisplayID(),
                displayName: "디스플레이 없음",
                kind: .unavailable,
                brightness: 0.5,
                isSupported: false,
                statusNote: "연결된 화면을 찾을 수 없음"
            )
        }

        let displayID = CGDirectDisplayID(screenNumber.uint32Value)
        let isBuiltIn = CGDisplayIsBuiltin(displayID) != 0
        let name = targetScreen.localizedName

        if let value = readBrightness(displayID: displayID) {
            registerIfNeeded(displayID: displayID)
            return DisplayBrightnessState(
                displayID: displayID,
                displayName: name,
                kind: isBuiltIn ? .builtIn : .externalControllable,
                brightness: min(1, max(0, value)),
                isSupported: true,
                statusNote: isBuiltIn ? "내장 디스플레이" : "외장 디스플레이"
            )
        }

        // If target screen is an unsupported external monitor, check whether a built-in display exists as a fallback
        if !isBuiltIn {
            for candidate in NSScreen.screens {
                if let num = candidate.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
                    let candidateID = CGDirectDisplayID(num.uint32Value)
                    if CGDisplayIsBuiltin(candidateID) != 0, let value = readBrightness(displayID: candidateID) {
                        registerIfNeeded(displayID: candidateID)
                        return DisplayBrightnessState(
                            displayID: candidateID,
                            displayName: candidate.localizedName,
                            kind: .builtIn,
                            brightness: min(1, max(0, value)),
                            isSupported: true,
                            statusNote: "내장 화면 제어 (\(name) 미지원)"
                        )
                    }
                }
            }
        }

        return DisplayBrightnessState(
            displayID: displayID,
            displayName: name,
            kind: isBuiltIn ? .unavailable : .externalUnsupported,
            brightness: 0.5,
            isSupported: false,
            statusNote: isBuiltIn ? "밝기 제어 불가" : "외장 모니터 밝기 제어 미지원"
        )
    }

    func readBrightness(displayID: CGDirectDisplayID) -> Float? {
        if let canChange = canChangeBrightnessFn, !canChange(displayID) {
            return readIOKitBrightness(displayID: displayID)
        }
        if let getBrightnessFn {
            var value: Float = 0
            if getBrightnessFn(displayID, &value) == 0, value.isFinite {
                return value
            }
        }
        return readIOKitBrightness(displayID: displayID)
    }

    func setBrightness(_ value: Float, displayID: CGDirectDisplayID) -> Bool {
        let clamped = min(1, max(0, value))
        if let setBrightnessFn, setBrightnessFn(displayID, clamped) == 0 {
            return true
        }
        return setIOKitBrightness(clamped, displayID: displayID)
    }

    private func registerIfNeeded(displayID: CGDirectDisplayID) {
        guard !registeredDisplayIDs.contains(displayID),
              let registerNotificationFn else { return }
        let observer = Unmanaged.passUnretained(self).toOpaque()
        let result = registerNotificationFn(displayID, observer) { _, observerPtr, _, _, _ in
            guard let observerPtr else { return }
            let adapter = Unmanaged<DisplayBrightnessAdapter>.fromOpaque(observerPtr).takeUnretainedValue()
            adapter.onBrightnessNotification?()
        }
        if result == 0 {
            registeredDisplayIDs.insert(displayID)
        }
    }

    private func readIOKitBrightness(displayID: CGDirectDisplayID) -> Float? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IODisplayConnect"), &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var service = IOIteratorNext(iterator)
        while service != 0 {
            var value: Float = 0
            let kr = IODisplayGetFloatParameter(service, 0, kIODisplayBrightnessKey as CFString, &value)
            IOObjectRelease(service)
            if kr == KERN_SUCCESS {
                return value
            }
            service = IOIteratorNext(iterator)
        }
        return nil
    }

    private func setIOKitBrightness(_ value: Float, displayID: CGDirectDisplayID) -> Bool {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IODisplayConnect"), &iterator) == KERN_SUCCESS else {
            return false
        }
        defer { IOObjectRelease(iterator) }

        var succeeded = false
        var service = IOIteratorNext(iterator)
        while service != 0 {
            let kr = IODisplaySetFloatParameter(service, 0, kIODisplayBrightnessKey as CFString, value)
            IOObjectRelease(service)
            if kr == KERN_SUCCESS {
                succeeded = true
            }
            service = IOIteratorNext(iterator)
        }
        return succeeded
    }
}

// MARK: - Isolated CoreBrightness Keyboard Backlight Adapter

/// Private framework adapter for macOS keyboard backlight (`CoreBrightness.framework` -> `KeyboardBrightnessClient`).
private final class KeyboardBacklightAdapter {
    private var client: AnyObject?
    private var activeKeyboardID: UInt64 = 1
    private var isSupportedHardware = false
    var onKeyboardBrightnessNotification: (() -> Void)?

    init() {
        let path = "/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness"
        guard dlopen(path, RTLD_LAZY) != nil,
              let cls = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type else {
            return
        }
        let instance = cls.init()
        client = instance

        for candidateID: UInt64 in [1, 2, 0] {
            if invokeBool(selector: "isKeyboardBuiltIn:", keyboardID: candidateID) == true {
                activeKeyboardID = candidateID
                isSupportedHardware = true
                break
            }
        }
        if !isSupportedHardware {
            if let probe = invokeFloat(selector: "brightnessForKeyboard:", keyboardID: 1), probe >= 0 {
                activeKeyboardID = 1
                isSupportedHardware = true
            }
        }

        if isSupportedHardware {
            registerExternalChangeNotification()
        }
    }

    deinit {
        if let client = client as? NSObject {
            let unregisterSel = NSSelectorFromString("unregisterKeyboardNotificationBlock")
            if client.responds(to: unregisterSel) {
                _ = client.perform(unregisterSel)
            }
        }
    }

    private func registerExternalChangeNotification() {
        guard let client = client as? NSObject else { return }
        let sel = NSSelectorFromString("registerNotificationBlock:")
        guard client.responds(to: sel) else { return }
        let block: @convention(block) (AnyObject?, AnyObject?) -> Void = { [weak self] _, _ in
            self?.onKeyboardBrightnessNotification?()
        }
        typealias RegisterBlockIMP = @convention(c) (AnyObject, Selector, AnyObject) -> Void
        let imp = client.method(for: sel)
        let fn = unsafeBitCast(imp, to: RegisterBlockIMP.self)
        fn(client, sel, unsafeBitCast(block, to: AnyObject.self))
    }

    func queryState() -> KeyboardBacklightState {
        guard isSupportedHardware, client != nil else {
            return KeyboardBacklightState(
                keyboardID: activeKeyboardID,
                isSupported: false,
                brightness: 0,
                isAutoBrightnessEnabled: false,
                statusNote: "키보드 조명 미지원 Mac"
            )
        }
        let brightness = min(1, max(0, invokeFloat(selector: "brightnessForKeyboard:", keyboardID: activeKeyboardID) ?? 0))
        let autoEnabled = invokeBool(selector: "isAutoBrightnessEnabledForKeyboard:", keyboardID: activeKeyboardID) ?? false
        return KeyboardBacklightState(
            keyboardID: activeKeyboardID,
            isSupported: true,
            brightness: brightness,
            isAutoBrightnessEnabled: autoEnabled,
            statusNote: autoEnabled ? "자동 밝기 켜짐" : "수동 조절"
        )
    }

    func setBrightness(_ value: Float, keyboardID: UInt64) -> Bool {
        guard isSupportedHardware, let client = client as? NSObject else { return false }
        let clamped = min(1, max(0, value))
        let sel = NSSelectorFromString("setBrightness:fadeSpeed:commit:forKeyboard:")
        guard client.responds(to: sel) else { return false }

        typealias SetBrightnessIMP = @convention(c) (AnyObject, Selector, Float, Int32, ObjCBool, UInt64) -> ObjCBool
        let imp = client.method(for: sel)
        let fn = unsafeBitCast(imp, to: SetBrightnessIMP.self)
        return fn(client, sel, clamped, 150, true, keyboardID).boolValue
    }

    func setAutoBrightness(_ enabled: Bool, keyboardID: UInt64) -> Bool {
        guard isSupportedHardware, let client = client as? NSObject else { return false }
        let sel = NSSelectorFromString("enableAutoBrightness:forKeyboard:")
        guard client.responds(to: sel) else { return false }

        typealias EnableAutoIMP = @convention(c) (AnyObject, Selector, ObjCBool, UInt64) -> ObjCBool
        let imp = client.method(for: sel)
        let fn = unsafeBitCast(imp, to: EnableAutoIMP.self)
        return fn(client, sel, ObjCBool(enabled), keyboardID).boolValue
    }

    private func invokeFloat(selector name: String, keyboardID: UInt64) -> Float? {
        guard let client = client as? NSObject else { return nil }
        let sel = NSSelectorFromString(name)
        guard client.responds(to: sel) else { return nil }
        typealias FloatIMP = @convention(c) (AnyObject, Selector, UInt64) -> Float
        let imp = client.method(for: sel)
        let fn = unsafeBitCast(imp, to: FloatIMP.self)
        let value = fn(client, sel, keyboardID)
        return value.isFinite ? value : nil
    }

    private func invokeBool(selector name: String, keyboardID: UInt64) -> Bool? {
        guard let client = client as? NSObject else { return nil }
        let sel = NSSelectorFromString(name)
        guard client.responds(to: sel) else { return nil }
        typealias BoolIMP = @convention(c) (AnyObject, Selector, UInt64) -> ObjCBool
        let imp = client.method(for: sel)
        let fn = unsafeBitCast(imp, to: BoolIMP.self)
        return fn(client, sel, keyboardID).boolValue
    }
}

// MARK: - CoreAudio System Output Adapter with Real Property Listeners

/// Observes CoreAudio default output device changes (`kAudioHardwarePropertyDefaultOutputDevice`),
/// virtual main volume (`kAudioHardwareServiceDeviceProperty_VirtualMainVolume`), per-channel volume scalar
/// (`kAudioDevicePropertyVolumeScalar`), mute (`kAudioDevicePropertyMute`), data source, and alive status.
/// Automatically unregisters listeners from the previous output device and binds to the new one on device switch.
private final class SystemAudioOutputAdapter {
    var onAudioChangeNotification: (() -> Void)?

    private let listenerQueue = DispatchQueue(label: "com.notchda.coreaudio.listener", qos: .userInteractive)
    private let stateLock = NSLock()
    private var observedDeviceID: AudioDeviceID = kAudioObjectUnknown
    private var registeredSystemAddresses: [AudioObjectPropertyAddress] = []
    private var registeredDeviceAddresses: [AudioObjectPropertyAddress] = []

    private lazy var systemListenerBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
        guard let self else { return }
        self.rebindToCurrentDefaultDevice()
        self.onAudioChangeNotification?()
    }

    private lazy var deviceListenerBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
        guard let self else { return }
        self.onAudioChangeNotification?()
    }

    init() {
        registerSystemListeners()
        rebindToCurrentDefaultDevice()
    }

    deinit {
        unregisterDeviceListeners()
        unregisterSystemListeners()
    }

    private func registerSystemListeners() {
        let systemObject = AudioObjectID(kAudioObjectSystemObject)
        let candidates: [AudioObjectPropertyAddress] = [
            AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            ),
            AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDevices,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            ),
        ]

        stateLock.lock()
        defer { stateLock.unlock() }

        for var addr in candidates {
            if AudioObjectHasProperty(systemObject, &addr) {
                let status = AudioObjectAddPropertyListenerBlock(
                    systemObject,
                    &addr,
                    listenerQueue,
                    systemListenerBlock
                )
                if status == noErr {
                    registeredSystemAddresses.append(addr)
                }
            }
        }
    }

    private func unregisterSystemListeners() {
        let systemObject = AudioObjectID(kAudioObjectSystemObject)
        stateLock.lock()
        let addresses = registeredSystemAddresses
        registeredSystemAddresses.removeAll()
        stateLock.unlock()

        for var addr in addresses {
            _ = AudioObjectRemovePropertyListenerBlock(
                systemObject,
                &addr,
                listenerQueue,
                systemListenerBlock
            )
        }
    }

    private func rebindToCurrentDefaultDevice() {
        let currentDeviceID = defaultOutputDeviceID() ?? kAudioObjectUnknown
        stateLock.lock()
        let previousDeviceID = observedDeviceID
        if previousDeviceID == currentDeviceID {
            stateLock.unlock()
            return
        }
        let previousAddresses = registeredDeviceAddresses
        registeredDeviceAddresses.removeAll()
        observedDeviceID = currentDeviceID
        stateLock.unlock()

        if previousDeviceID != kAudioObjectUnknown {
            for var addr in previousAddresses {
                _ = AudioObjectRemovePropertyListenerBlock(
                    previousDeviceID,
                    &addr,
                    listenerQueue,
                    deviceListenerBlock
                )
            }
        }

        guard currentDeviceID != kAudioObjectUnknown else { return }

        let candidates: [AudioObjectPropertyAddress] = [
            AudioObjectPropertyAddress(
                mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            ),
            AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            ),
            AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: 1
            ),
            AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: 2
            ),
            AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            ),
            AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: 1
            ),
            AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: 2
            ),
            AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDataSource,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            ),
            AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceIsAlive,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            ),
        ]

        var newlyRegistered: [AudioObjectPropertyAddress] = []
        for var addr in candidates {
            if AudioObjectHasProperty(currentDeviceID, &addr) {
                let status = AudioObjectAddPropertyListenerBlock(
                    currentDeviceID,
                    &addr,
                    listenerQueue,
                    deviceListenerBlock
                )
                if status == noErr {
                    newlyRegistered.append(addr)
                }
            }
        }

        stateLock.lock()
        if observedDeviceID == currentDeviceID {
            registeredDeviceAddresses = newlyRegistered
        } else {
            // Another rebind raced ahead; clean up our registrations
            stateLock.unlock()
            for var addr in newlyRegistered {
                _ = AudioObjectRemovePropertyListenerBlock(
                    currentDeviceID,
                    &addr,
                    listenerQueue,
                    deviceListenerBlock
                )
            }
            return
        }
        stateLock.unlock()
    }

    private func unregisterDeviceListeners() {
        stateLock.lock()
        let deviceID = observedDeviceID
        let addresses = registeredDeviceAddresses
        observedDeviceID = kAudioObjectUnknown
        registeredDeviceAddresses.removeAll()
        stateLock.unlock()

        guard deviceID != kAudioObjectUnknown else { return }
        for var addr in addresses {
            _ = AudioObjectRemovePropertyListenerBlock(
                deviceID,
                &addr,
                listenerQueue,
                deviceListenerBlock
            )
        }
    }

    func queryState() -> AudioOutputState {
        rebindToCurrentDefaultDevice()
        guard let deviceID = defaultOutputDeviceID() else {
            return AudioOutputState(
                deviceID: 0,
                deviceName: "출력 장치 없음",
                transportKind: .unknown,
                isSupported: false,
                isVolumeSettable: false,
                isMuteSettable: false,
                volume: 0,
                isMuted: true,
                statusNote: "오디오 출력 장치를 찾을 수 없음"
            )
        }

        let name = readDeviceName(deviceID: deviceID) ?? "시스템 오디오"
        let transport = readTransportKind(deviceID: deviceID)
        let volumeInfo = readVolumeInfo(deviceID: deviceID)
        let muteInfo = readMuteInfo(deviceID: deviceID)

        if let volume = volumeInfo.value {
            let clampedVolume = min(1, max(0, volume))
            let isMuted = muteInfo.value ?? (clampedVolume <= 0.001)
            let canControl = volumeInfo.isSettable
            let note: String
            if !canControl {
                note = "\(name) · 고정 출력 (음량 제어 미지원)"
            } else if isMuted {
                note = "\(name) · 음소거"
            } else {
                note = "\(name) (\(transport.rawValue))"
            }
            return AudioOutputState(
                deviceID: deviceID,
                deviceName: name,
                transportKind: transport,
                isSupported: canControl,
                isVolumeSettable: volumeInfo.isSettable,
                isMuteSettable: muteInfo.isSettable,
                volume: clampedVolume,
                isMuted: isMuted,
                statusNote: note
            )
        }

        return AudioOutputState(
            deviceID: deviceID,
            deviceName: name,
            transportKind: transport,
            isSupported: false,
            isVolumeSettable: false,
            isMuteSettable: muteInfo.isSettable,
            volume: 1.0,
            isMuted: muteInfo.value ?? false,
            statusNote: "\(name) · Mac에서 음량 제어 미지원"
        )
    }

    func setVolume(_ value: Float) -> Bool {
        guard let deviceID = defaultOutputDeviceID() else { return false }
        var clamped = min(1, max(0, value))

        // 1. Prefer VirtualMainVolume when available and settable
        var virtualAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &virtualAddress) {
            var isSettable: DarwinBoolean = false
            let settableStatus = AudioObjectIsPropertySettable(deviceID, &virtualAddress, &isSettable)
            if settableStatus == noErr && isSettable.boolValue {
                let status = AudioObjectSetPropertyData(
                    deviceID,
                    &virtualAddress,
                    0,
                    nil,
                    UInt32(MemoryLayout<Float32>.size),
                    &clamped
                )
                if status == noErr {
                    if clamped > 0.001 {
                        _ = setMuted(false)
                    }
                    return true
                }
            }
        }

        // 2. Fallback to per-channel / main VolumeScalar
        var wroteAnyChannel = false
        for element: UInt32 in [kAudioObjectPropertyElementMain, 1, 2] {
            var scalarAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: element
            )
            guard AudioObjectHasProperty(deviceID, &scalarAddr) else { continue }
            var settable: DarwinBoolean = false
            guard AudioObjectIsPropertySettable(deviceID, &scalarAddr, &settable) == noErr,
                  settable.boolValue else { continue }
            let status = AudioObjectSetPropertyData(
                deviceID,
                &scalarAddr,
                0,
                nil,
                UInt32(MemoryLayout<Float32>.size),
                &clamped
            )
            if status == noErr {
                wroteAnyChannel = true
            }
        }

        if wroteAnyChannel, clamped > 0.001 {
            _ = setMuted(false)
        }
        return wroteAnyChannel
    }

    func setMuted(_ muted: Bool) -> Bool {
        guard let deviceID = defaultOutputDeviceID() else { return false }
        var muteVal: UInt32 = muted ? 1 : 0
        var wroteAny = false

        for element: UInt32 in [kAudioObjectPropertyElementMain, 1, 2] {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: element
            )
            guard AudioObjectHasProperty(deviceID, &address) else { continue }
            var settable: DarwinBoolean = false
            guard AudioObjectIsPropertySettable(deviceID, &address, &settable) == noErr,
                  settable.boolValue else { continue }
            let status = AudioObjectSetPropertyData(
                deviceID,
                &address,
                0,
                nil,
                UInt32(MemoryLayout<UInt32>.size),
                &muteVal
            )
            if status == noErr {
                wroteAny = true
                if element == kAudioObjectPropertyElementMain {
                    break
                }
            }
        }
        return wroteAny
    }

    private func defaultOutputDeviceID() -> AudioDeviceID? {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        guard status == noErr, deviceID != kAudioObjectUnknown else { return nil }
        return deviceID
    }

    private func readDeviceName(deviceID: AudioDeviceID) -> String? {
        var name: CFString = "" as CFString
        var size = UInt32(MemoryLayout<CFString>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &address) else { return nil }
        let status = withUnsafeMutablePointer(to: &name) { ptr in
            AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, ptr)
        }
        guard status == noErr else { return nil }
        let str = (name as String).trimmingCharacters(in: .whitespacesAndNewlines)
        return str.isEmpty ? nil : str
    }

    private func readTransportKind(deviceID: AudioDeviceID) -> AudioTransportKind {
        var transport: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &address),
              AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &transport) == noErr else {
            return .unknown
        }
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn:
            return .builtIn
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            return .bluetooth
        case kAudioDeviceTransportTypeUSB:
            return .usb
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort:
            return .display
        case kAudioDeviceTransportTypeAirPlay:
            return .airPlay
        case kAudioDeviceTransportTypeVirtual:
            return .virtual
        default:
            return .unknown
        }
    }

    private func readVolumeInfo(deviceID: AudioDeviceID) -> (value: Float?, isSettable: Bool) {
        var virtualAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &virtualAddress) {
            var volume: Float32 = 0
            var size = UInt32(MemoryLayout<Float32>.size)
            var settable: DarwinBoolean = true
            _ = AudioObjectIsPropertySettable(deviceID, &virtualAddress, &settable)
            if AudioObjectGetPropertyData(deviceID, &virtualAddress, 0, nil, &size, &volume) == noErr,
               volume.isFinite {
                return (volume, settable.boolValue)
            }
        }

        // Fallback to VolumeScalar across Main, Ch 1, Ch 2
        var channelValues: [Float] = []
        var anySettable = false
        for element: UInt32 in [kAudioObjectPropertyElementMain, 1, 2] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: element
            )
            guard AudioObjectHasProperty(deviceID, &addr) else { continue }
            var scalar: Float32 = 0
            var size = UInt32(MemoryLayout<Float32>.size)
            var settable: DarwinBoolean = false
            if AudioObjectIsPropertySettable(deviceID, &addr, &settable) == noErr, settable.boolValue {
                anySettable = true
            }
            if AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &scalar) == noErr,
               scalar.isFinite {
                channelValues.append(scalar)
                if element == kAudioObjectPropertyElementMain {
                    break
                }
            }
        }

        guard !channelValues.isEmpty else { return (nil, false) }
        let average = channelValues.reduce(0, +) / Float(channelValues.count)
        return (average, anySettable)
    }

    private func readMuteInfo(deviceID: AudioDeviceID) -> (value: Bool?, isSettable: Bool) {
        for element: UInt32 in [kAudioObjectPropertyElementMain, 1, 2] {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: element
            )
            guard AudioObjectHasProperty(deviceID, &address) else { continue }
            var muted: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            var settable: DarwinBoolean = false
            _ = AudioObjectIsPropertySettable(deviceID, &address, &settable)
            if AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &muted) == noErr {
                return (muted != 0, settable.boolValue)
            }
        }
        return (nil, false)
    }
}

final class LiveHardwareControlBackend: HardwareControlBackend {
    var onExternalChange: (() -> Void)?
    private let displayAdapter = DisplayBrightnessAdapter()
    private let keyboardAdapter = KeyboardBacklightAdapter()
    private let audioAdapter = SystemAudioOutputAdapter()

    init() {
        displayAdapter.onBrightnessNotification = { [weak self] in
            self?.onExternalChange?()
        }
        keyboardAdapter.onKeyboardBrightnessNotification = { [weak self] in
            self?.onExternalChange?()
        }
        audioAdapter.onAudioChangeNotification = { [weak self] in
            self?.onExternalChange?()
        }
    }

    func readDisplayState(preferredScreen: NSScreen?) -> DisplayBrightnessState {
        displayAdapter.queryState(for: preferredScreen)
    }

    func setDisplayBrightness(_ value: Float, displayID: CGDirectDisplayID) -> Bool {
        displayAdapter.setBrightness(value, displayID: displayID)
    }

    func readKeyboardState() -> KeyboardBacklightState {
        keyboardAdapter.queryState()
    }

    func setKeyboardBrightness(_ value: Float, keyboardID: UInt64) -> Bool {
        keyboardAdapter.setBrightness(value, keyboardID: keyboardID)
    }

    func setKeyboardAutoBrightness(_ enabled: Bool, keyboardID: UInt64) -> Bool {
        keyboardAdapter.setAutoBrightness(enabled, keyboardID: keyboardID)
    }

    func readAudioState() -> AudioOutputState {
        audioAdapter.queryState()
    }

    func setAudioVolume(_ value: Float) -> Bool {
        audioAdapter.setVolume(value)
    }

    func setAudioMuted(_ muted: Bool) -> Bool {
        audioAdapter.setMuted(muted)
    }
}

// MARK: - Observable HardwareControlService

final class HardwareControlService: ObservableObject {
    @Published private(set) var displayState = DisplayBrightnessState(
        displayID: CGMainDisplayID(),
        displayName: "내장 디스플레이",
        kind: .builtIn,
        brightness: 0.5,
        isSupported: false,
        statusNote: nil
    )
    @Published private(set) var keyboardState = KeyboardBacklightState(
        keyboardID: 1,
        isSupported: false,
        brightness: 0,
        isAutoBrightnessEnabled: false,
        statusNote: nil
    )
    @Published private(set) var audioState = AudioOutputState(
        isSupported: false,
        volume: 0.5,
        isMuted: false
    )

    /// Tracks the most recent panel-requested value separately from the confirmed hardware state.
    @Published private(set) var lastRequestedDisplayValue: Double?
    @Published private(set) var lastRequestedKeyboardValue: Double?
    @Published private(set) var lastRequestedAudioValue: Double?

    /// Tracks write failure messages when a hardware write is rejected.
    @Published private(set) var displayWriteError: String?
    @Published private(set) var keyboardWriteError: String?
    @Published private(set) var audioWriteError: String?

    /// Total backend write invocations (used for deterministic duplicate-step suppression verification).
    private(set) var displayWriteCount: Int = 0
    private(set) var keyboardWriteCount: Int = 0
    private(set) var audioWriteCount: Int = 0

    var displayBrightness: HardwareSliderState {
        HardwareSliderState(
            isSupported: displayState.isSupported,
            level: Double(displayState.brightness),
            isMuted: false,
            percentageText: HardwareStepPolicy.formatPercentage(Double(displayState.brightness)),
            statusText: displayWriteError ?? displayState.statusNote ?? displayState.displayName,
            hasWriteError: displayWriteError != nil
        )
    }

    var keyboardBacklight: HardwareSliderState {
        HardwareSliderState(
            isSupported: keyboardState.isSupported,
            level: Double(keyboardState.brightness),
            isMuted: false,
            percentageText: HardwareStepPolicy.formatPercentage(Double(keyboardState.brightness)),
            statusText: keyboardWriteError ?? keyboardState.statusNote ?? (keyboardState.isSupported ? "키보드 조명" : "미지원"),
            hasWriteError: keyboardWriteError != nil
        )
    }

    var audioOutput: HardwareSliderState {
        let defaultStatus: String
        if let err = audioWriteError {
            defaultStatus = err
        } else if let note = audioState.statusNote, !note.isEmpty {
            defaultStatus = note
        } else if !audioState.isSupported {
            defaultStatus = "오디오 출력 제어 불가"
        } else if audioState.isMuted {
            defaultStatus = "음소거"
        } else {
            defaultStatus = audioState.deviceName
        }
        return HardwareSliderState(
            isSupported: audioState.isSupported && audioState.isVolumeSettable,
            level: Double(audioState.volume),
            isMuted: audioState.isMuted,
            percentageText: audioState.isMuted ? "음소거" : HardwareStepPolicy.formatPercentage(Double(audioState.volume)),
            statusText: defaultStatus,
            hasWriteError: audioWriteError != nil
        )
    }

    private let backend: HardwareControlBackend
    private weak var preferredScreen: NSScreen?
    private var observers: [NSObjectProtocol] = []
    private var isWritingDisplay = false
    private var isWritingKeyboard = false
    private var isWritingAudio = false

    private var lastDisplayWriteTimestamp: TimeInterval = 0
    private var lastKeyboardWriteTimestamp: TimeInterval = 0
    private var lastAudioWriteTimestamp: TimeInterval = 0
    private let staleCallbackSuppressionWindow: TimeInterval = 0.08

    init(backend: HardwareControlBackend = LiveHardwareControlBackend(), observeSystemNotifications: Bool = true) {
        self.backend = backend
        self.backend.onExternalChange = { [weak self] in
            if Thread.isMainThread {
                self?.handleExternalNotification()
            } else {
                DispatchQueue.main.async { [weak self] in
                    self?.handleExternalNotification()
                }
            }
        }

        if observeSystemNotifications {
            let screenObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.refreshFromSystem()
            }
            let wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.refreshFromSystem()
            }
            observers = [screenObserver, wakeObserver]
        }
    }

    deinit {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    func start(preferredScreen: NSScreen? = nil) {
        if let preferredScreen {
            self.preferredScreen = preferredScreen
        }
        refreshFromSystem()
    }

    func updatePreferredScreen(_ screen: NSScreen?) {
        preferredScreen = screen
        refreshFromSystem()
    }

    /// Reads current hardware values without writing back or snapping external values (e.g. 37.5% stays 37.5%).
    func refreshFromSystem() {
        if !isWritingDisplay {
            let latestDisplay = backend.readDisplayState(preferredScreen: preferredScreen)
            displayState = latestDisplay
            lastRequestedDisplayValue = nil
        }
        if !isWritingKeyboard {
            let latestKeyboard = backend.readKeyboardState()
            keyboardState = latestKeyboard
            lastRequestedKeyboardValue = nil
        }
        if !isWritingAudio {
            let latestAudio = backend.readAudioState()
            audioState = latestAudio
            lastRequestedAudioValue = nil
        }
    }

    private func handleExternalNotification() {
        let now = ProcessInfo.processInfo.systemUptime
        if !isWritingDisplay {
            let latestDisplay = backend.readDisplayState(preferredScreen: preferredScreen)
            if now - lastDisplayWriteTimestamp >= staleCallbackSuppressionWindow
                || latestDisplay.displayID != displayState.displayID
                || abs(Double(latestDisplay.brightness) - (lastRequestedDisplayValue ?? Double(displayState.brightness))) <= 0.01 {
                displayState = latestDisplay
                displayWriteError = nil
                lastRequestedDisplayValue = nil
            }
        }
        if !isWritingKeyboard {
            let latestKeyboard = backend.readKeyboardState()
            if now - lastKeyboardWriteTimestamp >= staleCallbackSuppressionWindow
                || abs(Double(latestKeyboard.brightness) - (lastRequestedKeyboardValue ?? Double(keyboardState.brightness))) <= 0.01 {
                keyboardState = latestKeyboard
                keyboardWriteError = nil
                lastRequestedKeyboardValue = nil
            }
        }
        if !isWritingAudio {
            let latestAudio = backend.readAudioState()
            if now - lastAudioWriteTimestamp >= staleCallbackSuppressionWindow
                || latestAudio.deviceID != audioState.deviceID
                || latestAudio.isMuted != audioState.isMuted
                || abs(Double(latestAudio.volume) - (lastRequestedAudioValue ?? Double(audioState.volume))) <= 0.01 {
                audioState = latestAudio
                audioWriteError = nil
                lastRequestedAudioValue = nil
            }
        }
    }

    // MARK: - Display Brightness (5%p Step Control)

    func setDisplayBrightness(_ value: Float) {
        setDisplayBrightness(Double(value))
    }

    func setDisplayBrightness(_ value: Double) {
        guard displayState.isSupported else { return }
        let snapped = HardwareStepPolicy.snap(value)
        applyDisplayBrightnessStep(snapped)
    }

    func stepDisplayBrightness(by direction: Int) {
        guard displayState.isSupported, direction != 0 else { return }
        let target = HardwareStepPolicy.steppedValue(from: Double(displayState.brightness), direction: direction)
        applyDisplayBrightnessStep(target)
    }

    private func applyDisplayBrightnessStep(_ snapped: Double) {
        guard displayState.isSupported else { return }
        let targetStepIndex = HardwareStepPolicy.stepIndex(forSnapped: snapped)

        // Suppress duplicate writes within the same 5%p step
        if let lastReq = lastRequestedDisplayValue,
           HardwareStepPolicy.stepIndex(forSnapped: lastReq) == targetStepIndex,
           displayWriteError == nil {
            return
        }
        if HardwareStepPolicy.isOnExactStep(Double(displayState.brightness)),
           HardwareStepPolicy.stepIndex(forSnapped: Double(displayState.brightness)) == targetStepIndex,
           displayWriteError == nil {
            lastRequestedDisplayValue = snapped
            return
        }

        lastRequestedDisplayValue = snapped
        lastDisplayWriteTimestamp = ProcessInfo.processInfo.systemUptime
        isWritingDisplay = true
        defer { isWritingDisplay = false }

        displayWriteCount += 1
        let targetFloat = Float(snapped)
        let ok = backend.setDisplayBrightness(targetFloat, displayID: displayState.displayID)
        let readback = backend.readDisplayState(preferredScreen: preferredScreen)

        if ok {
            displayWriteError = nil
            displayState = readback
            // If driver commits asynchronously, reflect the confirmed snapped target while keeping readback metadata
            if abs(readback.brightness - targetFloat) > 0.06 {
                displayState.brightness = targetFloat
            }
        } else {
            displayWriteError = "화면 밝기 변경 실패"
            displayState = readback
            lastRequestedDisplayValue = nil
        }
    }

    // MARK: - Keyboard Backlight (5%p Step Control)

    func setKeyboardBrightness(_ value: Float) {
        setKeyboardBacklight(Double(value))
    }

    func setKeyboardBacklight(_ value: Double) {
        guard keyboardState.isSupported else { return }
        let snapped = HardwareStepPolicy.snap(value)
        applyKeyboardBrightnessStep(snapped)
    }

    func stepKeyboardBacklight(by direction: Int) {
        guard keyboardState.isSupported, direction != 0 else { return }
        let target = HardwareStepPolicy.steppedValue(from: Double(keyboardState.brightness), direction: direction)
        applyKeyboardBrightnessStep(target)
    }

    private func applyKeyboardBrightnessStep(_ snapped: Double) {
        guard keyboardState.isSupported else { return }
        let targetStepIndex = HardwareStepPolicy.stepIndex(forSnapped: snapped)

        if let lastReq = lastRequestedKeyboardValue,
           HardwareStepPolicy.stepIndex(forSnapped: lastReq) == targetStepIndex,
           keyboardWriteError == nil {
            return
        }
        if HardwareStepPolicy.isOnExactStep(Double(keyboardState.brightness)),
           HardwareStepPolicy.stepIndex(forSnapped: Double(keyboardState.brightness)) == targetStepIndex,
           keyboardWriteError == nil {
            lastRequestedKeyboardValue = snapped
            return
        }

        lastRequestedKeyboardValue = snapped
        lastKeyboardWriteTimestamp = ProcessInfo.processInfo.systemUptime
        isWritingKeyboard = true
        defer { isWritingKeyboard = false }

        keyboardWriteCount += 1
        let targetFloat = Float(snapped)
        let ok = backend.setKeyboardBrightness(targetFloat, keyboardID: keyboardState.keyboardID)
        let readback = backend.readKeyboardState()

        if ok {
            keyboardWriteError = nil
            keyboardState = readback
            if abs(readback.brightness - targetFloat) > 0.06 {
                keyboardState.brightness = targetFloat
            }
        } else {
            keyboardWriteError = "키보드 조명 변경 실패"
            keyboardState = readback
            lastRequestedKeyboardValue = nil
        }
    }

    func toggleKeyboardAutoBrightness() {
        guard keyboardState.isSupported else { return }
        let target = !keyboardState.isAutoBrightnessEnabled
        if backend.setKeyboardAutoBrightness(target, keyboardID: keyboardState.keyboardID) {
            keyboardWriteError = nil
            keyboardState = backend.readKeyboardState()
        } else {
            keyboardWriteError = "자동 조명 전환 실패"
            keyboardState = backend.readKeyboardState()
        }
    }

    func stepKeyboardBrightness(by direction: Int) {
        stepKeyboardBacklight(by: direction)
    }

    static func quantizeToFivePercentStep(_ value: Double) -> Double {
        HardwareStepPolicy.snap(value)
    }

    static func nextFivePercentStep(from currentValue: Double, direction: Int) -> Double {
        HardwareStepPolicy.steppedValue(from: currentValue, direction: direction)
    }

    // MARK: - Audio Output Volume (5%p Step Control)

    func setAudioVolume(_ value: Float) {
        setAudioVolume(Double(value))
    }

    func setAudioVolume(_ value: Double) {
        guard audioState.isSupported, audioState.isVolumeSettable else { return }
        let snapped = HardwareStepPolicy.snap(value)
        applyAudioVolumeStep(snapped)
    }

    func stepAudioVolume(by direction: Int) {
        guard audioState.isSupported, audioState.isVolumeSettable, direction != 0 else { return }
        let effectiveCurrent = (audioState.isMuted && direction > 0 && audioState.volume <= 0.001)
            ? 0.0
            : Double(audioState.volume)
        let target = HardwareStepPolicy.steppedValue(from: effectiveCurrent, direction: direction)
        applyAudioVolumeStep(target)
    }

    private func applyAudioVolumeStep(_ snapped: Double) {
        guard audioState.isSupported, audioState.isVolumeSettable else { return }
        let targetStepIndex = HardwareStepPolicy.stepIndex(forSnapped: snapped)
        let willUnmute = snapped > 0.001 && audioState.isMuted

        if !willUnmute,
           let lastReq = lastRequestedAudioValue,
           HardwareStepPolicy.stepIndex(forSnapped: lastReq) == targetStepIndex,
           audioWriteError == nil {
            return
        }
        if !willUnmute,
           HardwareStepPolicy.isOnExactStep(Double(audioState.volume)),
           HardwareStepPolicy.stepIndex(forSnapped: Double(audioState.volume)) == targetStepIndex,
           audioWriteError == nil {
            lastRequestedAudioValue = snapped
            return
        }

        lastRequestedAudioValue = snapped
        lastAudioWriteTimestamp = ProcessInfo.processInfo.systemUptime
        isWritingAudio = true
        defer { isWritingAudio = false }

        audioWriteCount += 1
        let targetFloat = Float(snapped)
        let ok = backend.setAudioVolume(targetFloat)
        let readback = backend.readAudioState()

        if ok {
            audioWriteError = nil
            audioState = readback
            if abs(readback.volume - targetFloat) > 0.06 {
                audioState.volume = targetFloat
            }
            if targetFloat > 0.001 {
                audioState.isMuted = false
            }
        } else {
            audioWriteError = "음량 변경 실패"
            audioState = readback
            lastRequestedAudioValue = nil
        }
    }

    func toggleAudioMute() {
        guard audioState.isSupported else { return }
        let nextMuted = !audioState.isMuted
        isWritingAudio = true
        defer { isWritingAudio = false }
        lastAudioWriteTimestamp = ProcessInfo.processInfo.systemUptime

        if backend.setAudioMuted(nextMuted) {
            audioWriteError = nil
            let readback = backend.readAudioState()
            audioState = readback
            audioState.isMuted = nextMuted
        } else {
            audioWriteError = "음소거 변경 실패"
            audioState = backend.readAudioState()
        }
    }

    func openDisplaySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    func openKeyboardSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    func openSoundSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}
