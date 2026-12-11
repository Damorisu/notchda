import AppKit
import Observation
import AudioToolbox
import CoreAudio
import CoreGraphics
import Foundation
import IOKit

// MARK: - Isolated CoreBrightness Keyboard Backlight Adapter

/// Private framework adapter for macOS keyboard backlight (`CoreBrightness.framework` -> `KeyboardBrightnessClient`).
/// Plain IO wrapper; change callbacks may arrive on any thread.
nonisolated final class KeyboardBacklightAdapter {
    private var client: AnyObject?
    private var activeKeyboardID: UInt64 = 1
    private var isSupportedHardware = false
    var onKeyboardBrightnessNotification: (@Sendable () -> Void)?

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

