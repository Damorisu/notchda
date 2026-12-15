import AVKit
import SwiftUI

struct AudioOutputDeviceList: View {
    let hardware: HardwareControlService
    let preparation: IslandPreparation

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text("출력 장치").font(.system(size: IslandDesignTokens.bodySize, weight: .semibold))
                Spacer()
                Button { hardware.showsAudioDevices = false } label: {
                    Text("완료").padding(.horizontal, 8).frame(height: 24)
                        .background(Capsule().fill(.black.opacity(0.48)))
                        .background(Capsule().fill(.white.opacity(0.12)))
                        .overlay {
                            Image(decorative: VerticalGradientTexture.controlRim, scale: 1)
                                .resizable().interpolation(.high)
                                .mask { Capsule().stroke(.white, lineWidth: 0.75) }
                                .allowsHitTesting(false)
                        }
                }
                    .font(.system(size: IslandDesignTokens.labelSize, weight: .semibold))
                    .buttonStyle(IslandPressStyle(base: AudioOutputDeviceButtonStyle(shape: Capsule()),
                        preparation: preparation, destination: .devices(false)))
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
                        .buttonStyle(AudioOutputDeviceButtonStyle(shape: RoundedRectangle(cornerRadius: 8, style: .continuous)))
                        .qaControl("device-\(device.id)")
                        .accessibilityValue(device.id == hardware.audioState.deviceID ? "선택됨" : "")
                    }
                    if !DiagnosticIsolation.isActive {
                        HStack {
                            Text("AirPlay").font(.system(size: IslandDesignTokens.captionSize))
                                .foregroundStyle(IslandTextStyle.secondary)
                            Spacer()
                            AudioRoutePicker(requested: hardware.showsAudioDevices).frame(width: 28, height: 28)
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
        .modifier(AudioOutputDeviceCard())
    }
}

struct AudioRoutePicker: NSViewRepresentable {
    @Environment(\.islandTabActive) private var tabActive
    let requested: Bool
    var makePicker: (NSRect) -> NSView = { AVRoutePickerView(frame: $0) }

    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) {
        // Retain the picker through the outgoing fade, but never discover
        // routes for a press that is cancelled before the button action.
        guard requested, tabActive, view.subviews.isEmpty else { return }
        let picker = makePicker(view.bounds)
        picker.autoresizingMask = [.width, .height]
        view.addSubview(picker)
    }
}

private struct AudioOutputDeviceButtonStyle<S: InsettableShape>: ButtonStyle {
    let shape: S
    func makeBody(configuration: Configuration) -> some View {
        Feedback(configuration: configuration, shape: shape)
    }

    private struct Feedback: View {
        let configuration: ButtonStyleConfiguration
        let shape: S
        @State private var hovered = false
        @Environment(\.isFocused) private var focused
        @Environment(\.keyboardNavigation) private var keyboard
        @Environment(\.isEnabled) private var enabled
        @Environment(\.interactionPreview) private var preview
        @Environment(\.islandReduceMotion) private var reduceMotion
        var body: some View {
            let down = configuration.isPressed || preview == .pressed
            let active = enabled && (hovered || preview == .hovered || down)
            configuration.label
                .overlay {
                    shape.fill(.white.opacity(active ? (down ? 0.20 : 0.11) : 0))
                        .overlay(shape.stroke(.white.opacity(active ? 0.28 : 0), lineWidth: 0.75))
                        .allowsHitTesting(false)
                }
                .overlay { shape.stroke(.white.opacity(focused && keyboard ? 0.65 : 0), lineWidth: 2).allowsHitTesting(false) }
                .scaleEffect(reduceMotion ? 1 : down ? 0.955 : 1)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovered)
                .frame(minWidth: 28, minHeight: 28)
                .contentShape(shape)
                .focusEffectDisabled(true)
                .onHover { hovered = $0 }
                .pointingHandCursor()
        }
    }
}

private struct AudioOutputDeviceCard: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: IslandDesignTokens.cardRadius, style: .continuous)
        let fill = Color.black.opacity(0.42)
        let stroke = IslandDesignTokens.hairline
        content.background(shape.fill(reduceTransparency ? Color(red: 24 / 255, green: 26 / 255, blue: 31 / 255) : contrast == .increased ? .black.opacity(0.60) : fill))
            .overlay {
                Image(decorative: VerticalGradientTexture.outputCardRim, scale: 1)
                    .resizable().interpolation(.high)
                    .mask { shape.strokeBorder(.white, lineWidth: 0.5) }
                    .allowsHitTesting(false)
            }
            .overlay(shape.strokeBorder(reduceTransparency ? .white.opacity(0.18) : contrast == .increased ? .white.opacity(0.42) : stroke,
                lineWidth: reduceTransparency || contrast == .increased ? 1 : 0.5))
    }
}
