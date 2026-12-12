import Observation
import os
import Testing
@testable import Notchda

struct AudioOutputDeviceTests {
    @Test func selectionAndExternalChangesStayInMock() {
        let backend = VisualAuditHardwareBackend()
        let service = HardwareControlService(backend: backend, observeSystemNotifications: false)
        service.start()
        let volume = service.audioState.volume
        service.selectAudioDevice(2)
        #expect(service.audioState.deviceID == 2)
        #expect(service.audioState.volume == volume)
        backend.rejectsDeviceSelection = true
        service.selectAudioDevice(3)
        #expect(service.audioState.deviceID == 2)
        #expect(service.deviceSelectionError != nil)
        backend.devices.removeLast()
        backend.onExternalChange?()
        #expect(service.audioDevices.count == 2)
        backend.audio.deviceID = 1
        backend.onExternalChange?()
        #expect(service.audioState.deviceID == 1)
        let changed = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking { _ = service.audioDevices } onChange: { changed.withLock { $0 = true } }
        service.refreshFromSystem()
        #expect(!changed.withLock { $0 })
    }
}
