import AVKit
import SwiftUI

struct AudioOutputDeviceList: View {
    let hardware: HardwareControlService

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text("출력 장치").font(.system(size: IslandDesignTokens.bodySize, weight: .semibold))
                Spacer()
                Button { hardware.showsAudioDevices = false } label: {
                    Text("완료").padding(.horizontal, 8).frame(height: 24)
                        .islandControlSurface(Capsule(), role: .standard)
                }
                    .font(.system(size: IslandDesignTokens.labelSize, weight: .semibold))
                    .buttonStyle(IslandInteractionButtonStyle())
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
                            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(IslandInteractionButtonStyle(shape: RoundedRectangle(cornerRadius: 8, style: .continuous)))
                        .qaControl("device-\(device.id)")
                        .accessibilityValue(device.id == hardware.audioState.deviceID ? "선택됨" : "")
                    }
                    if !DiagnosticIsolation.isActive {
                        HStack {
                            Text("AirPlay").font(.system(size: IslandDesignTokens.captionSize))
                                .foregroundStyle(IslandTextStyle.secondary)
                            Spacer()
                            AudioRoutePicker().frame(width: 28, height: 28)
                        }
                    }
                }
            }
            .qaControl("device-list")
            if let error = hardware.deviceSelectionError {
                Text(error).font(.system(size: IslandDesignTokens.captionSize)).foregroundStyle(Color.orange)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .font(.system(size: IslandDesignTokens.bodySize))
        .foregroundStyle(IslandDesignTokens.primaryText)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct AudioRoutePicker: NSViewRepresentable {
    func makeNSView(context: Context) -> AVRoutePickerView { AVRoutePickerView() }
    func updateNSView(_ view: AVRoutePickerView, context: Context) {}
}
