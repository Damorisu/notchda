import Foundation
import CoreAudio
import Accelerate

/// The callback owns DSP state; fixed-size music features cross threads under one lock.
nonisolated final class CapturedAudioBands: @unchecked Sendable {
    private let lock = NSLock()
    private var values = [Double](repeating: 0, count: 6)
    private var features: AudioFeatureSnapshot?
    private var updatedAt: TimeInterval = 0
    func publish(_ bands: [Double]) {
        lock.withLock { values = bands; updatedAt = ProcessInfo.processInfo.systemUptime }
    }
    func publish(_ features: AudioFeatureSnapshot) {
        lock.withLock {
            self.features = features
            values[0] = features.low; values[1] = features.lowMid; values[2] = features.mid
            values[3] = features.highMid; values[4] = features.high; values[5] = features.air
            updatedAt = ProcessInfo.processInfo.systemUptime
        }
    }
    func featureSnapshot() -> AudioFeatureSnapshot? {
        lock.withLock { ProcessInfo.processInfo.systemUptime - updatedAt < 0.25 ? features : nil }
    }
    func snapshot() -> [Double] {
        lock.withLock {
            ProcessInfo.processInfo.systemUptime - updatedAt < 0.25 ? values : [Double](repeating: 0, count: 6)
        }
    }
}

@available(macOS 14.2, *)
nonisolated final class ProcessAudioCapture: @unchecked Sendable {
    let bands = CapturedAudioBands()
    private var tap: AudioObjectID = 0
    private var aggregate: AudioObjectID = 0
    private var ioProc: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "com.notchda.audio.bands", qos: .userInitiated)

    private let lifecycleQueue = DispatchQueue(label: "com.notchda.audio.lifecycle", qos: .userInitiated)
    private let generationLock = NSLock()
    private var generation = 0
    func startAsync(bundleID: String, completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        let token = generationLock.withLock { generation += 1; return generation }
        lifecycleQueue.async { [self] in
            guard generationLock.withLock({ generation == token }) else { return }
            let started = start(bundleID: bundleID)
            guard generationLock.withLock({ generation == token }) else { stop(); return }
            Task { @MainActor in
                guard self.generationLock.withLock({ self.generation == token }) else { return }
                completion(started)
            }
        }
    }
    func stopAsync() {
        generationLock.withLock { generation += 1 }
        lifecycleQueue.async { [self] in stop() }
    }
    private func start(bundleID: String) -> Bool {
        guard !DiagnosticIsolation.isActive else { return false }
        stop()
        let processes = processObjects()
        let own = processes.filter { uintProperty($0, kAudioProcessPropertyPID) == UInt32(ProcessInfo.processInfo.processIdentifier) }
        let selected = processes.filter {
            let identifier = stringProperty($0, kAudioProcessPropertyBundleID)
            return AudioProcessTarget.matches(identifier, source: bundleID)
                && uintProperty($0, kAudioProcessPropertyIsRunningOutput) != 0 && !own.contains($0)
        }
        let description = selected.isEmpty
            ? CATapDescription(stereoGlobalTapButExcludeProcesses: own)
            : CATapDescription(stereoMixdownOfProcesses: selected)
        description.isPrivate = true
        description.muteBehavior = .unmuted
        guard AudioHardwareCreateProcessTap(description, &tap) == noErr else { stop(); return false }
        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout.size(ofValue: format))
        var address = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(tap, &address, 0, nil, &size, &format) == noErr,
              format.mFormatID == kAudioFormatLinearPCM,
              format.mFormatFlags & kAudioFormatFlagIsFloat != 0, format.mBitsPerChannel == 32,
              format.mSampleRate > 0 else { stop(); return false }
        let properties: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Notchda Audio Bands",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString,
                                               kAudioSubTapDriftCompensationKey: true]]
        ]
        guard AudioHardwareCreateAggregateDevice(properties as CFDictionary, &aggregate) == noErr else { stop(); return false }
        let analyzer = QueueAudioAnalyzer(sampleRate: format.mSampleRate, output: bands)
        guard AudioDeviceCreateIOProcIDWithBlock(&ioProc, aggregate, queue, { _, input, _, _, _ in
            analyzer.consume(input)
        }) == noErr, let ioProc, AudioDeviceStart(aggregate, ioProc) == noErr else { stop(); return false }
        return true
    }

    private func stop() {
        if let ioProc, aggregate != 0 {
            AudioDeviceStop(aggregate, ioProc)
            AudioDeviceDestroyIOProcID(aggregate, ioProc)
        }
        ioProc = nil
        if aggregate != 0 { AudioHardwareDestroyAggregateDevice(aggregate); aggregate = 0 }
        if tap != 0 { AudioHardwareDestroyProcessTap(tap); tap = 0 }
    }

    private func processObjects() -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return [] }
        guard size >= MemoryLayout<AudioObjectID>.size else { return [] }
        var result = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        let status = result.withUnsafeMutableBytes {
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, $0.baseAddress!)
        }
        return status == noErr ? result : []
    }

    private func uintProperty(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32 {
        var value: UInt32 = 0
        var size: UInt32 = 4
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        _ = AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value)
        return value
    }
    private func stringProperty(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String {
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else { return "" }
        return value?.takeRetainedValue() as String? ?? ""
    }
}

/// Core Audio invokes this object exclusively on the supplied serial queue.
nonisolated private final class QueueAudioAnalyzer: @unchecked Sendable {
    private let analyzer = AudioBandAnalyzer()
    private var mono: [Float] = []
    private let sampleRate: Double
    private let output: CapturedAudioBands
    init(sampleRate: Double, output: CapturedAudioBands) { self.sampleRate = sampleRate; self.output = output }
    func consume(_ input: UnsafePointer<AudioBufferList>) {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        guard let first = buffers.first, first.mData != nil else { return }
        let frameCount = Int(first.mDataByteSize) / MemoryLayout<Float>.size / max(1, Int(first.mNumberChannels))
        guard frameCount > 0 else { return }
        let totalChannels = max(1, buffers.reduce(0) { $0 + Int($1.mNumberChannels) })
        if mono.count != frameCount { mono = [Float](repeating: 0, count: frameCount) }
        else { mono.withUnsafeMutableBufferPointer { $0.initialize(repeating: 0) } }
        for buffer in buffers {
            guard let data = buffer.mData else { continue }
            let channels = max(1, Int(buffer.mNumberChannels))
            let availableFrames = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size / channels
            let samples = data.assumingMemoryBound(to: Float.self)
            let frames = min(frameCount, availableFrames)
            mono.withUnsafeMutableBufferPointer { output in
                for channel in 0..<channels {
                    vDSP_vadd(samples + channel, vDSP_Stride(channels), output.baseAddress!, 1,
                              output.baseAddress!, 1, vDSP_Length(frames))
                }
            }
        }
        var scale = 1 / Float(totalChannels)
        vDSP_vsmul(mono, 1, &scale, &mono, 1, vDSP_Length(frameCount))
        if let features = analyzer.consumeFeatures(mono, sampleRate: sampleRate) { output.publish(features) }
    }
}
