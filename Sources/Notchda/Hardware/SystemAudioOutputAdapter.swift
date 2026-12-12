import AudioToolbox
import CoreAudio
import Foundation

// MARK: - CoreAudio System Output Adapter with Real Property Listeners

/// Observes CoreAudio default output device changes (`kAudioHardwarePropertyDefaultOutputDevice`),
/// virtual main volume (`kAudioHardwareServiceDeviceProperty_VirtualMainVolume`), per-channel volume scalar
/// (`kAudioDevicePropertyVolumeScalar`), mute (`kAudioDevicePropertyMute`), data source, and alive status.
/// Automatically unregisters listeners from the previous output device and binds to the new one on device switch.
/// CoreAudio calls the listener blocks on `listenerQueue`; `stateLock` guards
/// the registration state, so the adapter is safe to use from any thread.
nonisolated final class SystemAudioOutputAdapter: @unchecked Sendable {
    var onAudioChangeNotification: (@Sendable () -> Void)?

    private let listenerQueue = DispatchQueue(label: "com.notchda.coreaudio.listener", qos: .userInteractive)
    private let stateLock = NSLock()
    private var observedDeviceID: AudioDeviceID = kAudioObjectUnknown
    private var registeredSystemAddresses: [AudioObjectPropertyAddress] = []
    private var registeredDeviceAddresses: [AudioObjectPropertyAddress] = []

    private var systemListenerBlock: AudioObjectPropertyListenerBlock = { _, _ in }
    private var deviceListenerBlock: AudioObjectPropertyListenerBlock = { _, _ in }

    init() {
        systemListenerBlock = { [weak self] _, _ in
            guard let self else { return }
            self.rebindToCurrentDefaultDevice()
            self.onAudioChangeNotification?()
        }
        deviceListenerBlock = { [weak self] _, _ in
            self?.onAudioChangeNotification?()
        }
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

    func outputDevices() -> [AudioOutputDevice] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        guard size > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        let status = ids.withUnsafeMutableBytes {
            AudioObjectGetPropertyData(system, &address, 0, nil, &size, $0.baseAddress!)
        }
        guard status == noErr else { return [] }
        return ids.compactMap { id in
            var streams = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
            var bytes: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &bytes) == noErr,
                  bytes > 0 else { return nil }
            return AudioOutputDevice(id: id, name: readDeviceName(deviceID: id) ?? "시스템 오디오",
                                     kind: readTransportKind(deviceID: id))
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func selectOutputDevice(_ id: AudioDeviceID) -> Bool {
        guard outputDevices().contains(where: { $0.id == id }) else { return false }
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device = id
        return AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
            UInt32(MemoryLayout<AudioDeviceID>.size), &device) == noErr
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
            var source: UInt32 = 0
            var sourceSize = UInt32(MemoryLayout<UInt32>.size)
            var sourceAddress = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDataSource,
                mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
            if AudioObjectGetPropertyData(deviceID, &sourceAddress, 0, nil, &sourceSize, &source) == noErr,
               source == 0x6864706e { return .headphones }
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
