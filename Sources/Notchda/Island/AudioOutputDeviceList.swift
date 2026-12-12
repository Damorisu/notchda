import AVKit
import SwiftUI

struct AudioOutputDeviceList: View {
    let hardware: HardwareControlService
    let allowsRoutePicker: Bool

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("출력 장치").font(.headline)
                Spacer()
                Button("완료") { hardware.showsAudioDevices = false }
            }
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(hardware.audioDevices) { device in
                        Button { hardware.selectAudioDevice(device.id) } label: {
                            HStack {
                                Image(systemName: device.symbol).frame(width: 24)
                                Text(device.name).lineLimit(1)
                                Spacer()
                                if device.id == hardware.audioState.deviceID {
                                    Image(systemName: "checkmark")
                                }
                            }
                            .padding(8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityValue(device.id == hardware.audioState.deviceID ? "선택됨" : "")
                    }
                    if allowsRoutePicker && !DiagnosticIsolation.isActive {
                        HStack {
                            Text("AirPlay").font(.caption)
                            Spacer()
                            AudioRoutePicker().frame(width: 28, height: 28)
                        }
                    }
                }
            }
            if let error = hardware.deviceSelectionError {
                Text(error).font(.caption).foregroundStyle(.red)
            }
        }
        .foregroundStyle(IslandDesignTokens.primaryText)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct AudioRoutePicker: NSViewRepresentable {
    func makeNSView(context: Context) -> AVRoutePickerView { AVRoutePickerView() }
    func updateNSView(_ view: AVRoutePickerView, context: Context) {}
}
