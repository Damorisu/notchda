import AppKit
import Observation
import AudioToolbox
import CoreAudio
import CoreGraphics
import Foundation
import IOKit

// MARK: - Isolated DisplayServices + IOKit Adapter

/// Private framework adapter for macOS display brightness.
/// Uses `DisplayServices.framework` (Apple Silicon & Intel standard system bridge used by Control Center)
/// with an `IODisplayParameters` fallback when available.
/// Plain IO wrapper; change callbacks may arrive on any thread.
nonisolated final class DisplayBrightnessAdapter {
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
    var onBrightnessNotification: (@Sendable () -> Void)?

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
        var result: Float?
        forEachIOKitService(matching: displayID) { service in
            var value: Float = 0
            guard IODisplayGetFloatParameter(service, 0, kIODisplayBrightnessKey as CFString, &value) == KERN_SUCCESS else {
                return false
            }
            result = value
            return true
        }
        return result
    }

    private func setIOKitBrightness(_ value: Float, displayID: CGDirectDisplayID) -> Bool {
        var succeeded = false
        forEachIOKitService(matching: displayID) { service in
            succeeded = IODisplaySetFloatParameter(service, 0, kIODisplayBrightnessKey as CFString, value) == KERN_SUCCESS
            return succeeded
        }
        return succeeded
    }

    /// Visits only the `IODisplayConnect` services whose vendor and product IDs
    /// belong to `displayID`, so a write never reaches another screen.
    /// `body` returns `true` to stop the iteration.
    private func forEachIOKitService(matching displayID: CGDirectDisplayID, _ body: (io_service_t) -> Bool) {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IODisplayConnect"), &iterator) == KERN_SUCCESS else {
            return
        }
        defer { IOObjectRelease(iterator) }

        let vendor = CGDisplayVendorNumber(displayID)
        let product = CGDisplayModelNumber(displayID)
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            let info = IODisplayCreateInfoDictionary(service, IOOptionBits(kIODisplayOnlyPreferredName))
                .takeRetainedValue() as NSDictionary
            let matches = (info[kDisplayVendorID] as? UInt32) == vendor
                && (info[kDisplayProductID] as? UInt32) == product
            if matches, body(service) { return }
        }
    }
}

