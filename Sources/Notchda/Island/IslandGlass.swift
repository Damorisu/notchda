import AppKit
import SwiftUI

/// The backdrop stays uniform; only the black overlay fades toward the body edge.
struct IslandGlassBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let arguments = ProcessInfo.processInfo.arguments
        let index = arguments.firstIndex(of: "--glass-backdrop")
        let visual = index.map { arguments.indices.contains($0 + 1) && arguments[$0 + 1] == "visual" } ?? false
        if #available(macOS 26, *), !visual {
            let view = NSGlassEffectView()
            view.style = .regular
            view.tintColor = NSColor.black.withAlphaComponent(0.50)
            return view
        }
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

struct IslandBodyBackdrop: View {
    @Environment(\.auditImageRendering) private var auditImageRendering
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    let headerHeight: CGFloat
    let expansion: CGFloat
    var continuous = false

    var body: some View {
        GeometryReader { proxy in
            if continuous {
                continuousBackdrop
            } else {
                ZStack(alignment: .top) {
                    Color.black
                        .mask(alignment: .top) {
                            VStack(spacing: 0) {
                                Color.black.frame(height: headerHeight)
                                Color.black.opacity(reduceTransparency ? 1 : 1 - expansion)
                            }
                        }
                    if !reduceTransparency {
                        Group {
                            if auditImageRendering {
                                Color.black.opacity(0.50)
                            } else {
                                IslandGlassBackdrop()
                            }
                        }
                            .overlay {
                                LinearGradient(stops: [
                                    .init(color: .black, location: 0),
                                    .init(color: .black.opacity(0.68), location: 0.22),
                                    .init(color: .black.opacity(contrast == .increased ? 0.62 : 0.42), location: 0.52),
                                    .init(color: .black.opacity(contrast == .increased ? 0.54 : 0.24), location: 0.80),
                                    .init(color: .black.opacity(contrast == .increased ? 0.48 : 0.14), location: 1)
                                ], startPoint: .top, endPoint: .bottom)
                            }
                             .overlay { ProceduralGrain().opacity(0.035).blendMode(.overlay) }
                            .frame(height: max(0, proxy.size.height - headerHeight))
                            .offset(y: headerHeight)
                            .opacity(expansion)
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }

    private var continuousBackdrop: some View {
        ZStack {
            if !reduceTransparency {
                Group {
                    if auditImageRendering { Color.black.opacity(0.50) }
                    else { IslandGlassBackdrop() }
                }
                .overlay { ProceduralGrain().opacity(0.035).blendMode(.overlay) }
            }
            Canvas { context, canvas in
                context.withCGContext { cg in
                    var callbacks = CGFunctionCallbacks(version: 0, evaluate: { _, input, output in
                        output[0] = 0; output[1] = 0; output[2] = 0
                        output[3] = NotchGradient.opacity(at: input[0])
                    }, releaseInfo: nil)
                    let function = CGFunction(info: nil, domainDimension: 1, domain: [0, 1],
                        rangeDimension: 4, range: [0, 1, 0, 1, 0, 1, 0, 1], callbacks: &callbacks)!
                    let shading = CGShading(axialSpace: CGColorSpaceCreateDeviceRGB(),
                        start: CGPoint(x: 0, y: headerHeight), end: CGPoint(x: 0, y: canvas.height), function: function,
                        extendStart: true, extendEnd: true)!
                    cg.drawShading(shading)
                }
            }
            if reduceTransparency { Color.black }
            Color.black.opacity(1 - expansion)
        }
    }
}

private struct IslandControlGlass<S: Shape>: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    let shape: S
    let fill: Color

    func body(content: Content) -> some View {
        Group {
            if #available(macOS 26, *), !reduceTransparency {
                content.glassEffect(.regular, in: shape)
            } else {
                content.background(shape.fill(fill))
            }
        }
        .overlay(shape.stroke(contrast == .increased ? Color.white.opacity(0.45) : .clear, lineWidth: 1))
    }
}

private struct IslandControlGroup: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if #available(macOS 26, *), !reduceTransparency {
            GlassEffectContainer(spacing: 8) { content }
        } else {
            content
        }
    }
}

extension View {
    func islandControlGlass<S: Shape>(_ shape: S, fill: Color = IslandDesignTokens.controlFill) -> some View {
        modifier(IslandControlGlass(shape: shape, fill: fill))
    }

    func islandControlGroup() -> some View {
        modifier(IslandControlGroup())
    }
}

extension View {
    func controlForeground(prominent: Bool) -> Color {
        if #available(macOS 26, *), !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
            return IslandDesignTokens.primaryText
        }
        return prominent ? .black : IslandDesignTokens.primaryText
    }
}

struct IslandInteractionButtonStyle<S: InsettableShape>: ButtonStyle {
    let focusShape: S

    init(focusShape: S) { self.focusShape = focusShape }
    func makeBody(configuration: Configuration) -> some View {
        Feedback(configuration: configuration, focusShape: focusShape)
    }

    private struct Feedback: View {
        let configuration: ButtonStyleConfiguration
        let focusShape: S
        @Environment(\.isFocused) private var focused
        @Environment(\.keyboardNavigation) private var keyboardNavigation
        @State private var hovered = false
        @Environment(\.isEnabled) private var enabled
        @Environment(\.interactionPreview) private var preview

        var body: some View {
            let down = configuration.isPressed || preview == .pressed
            configuration.label
                .frame(minWidth: 28, minHeight: 28)
                .contentShape(Rectangle())
                .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(enabled && (hovered || preview == .hovered || down) ? (down ? 0.10 : 0.07) : 0)))
                .scaleEffect(down ? 0.96 : 1)
                .brightness(down ? 0.04 : 0)
                .animation(.easeOut(duration: 0.12), value: hovered)
                .onHover { hovered = $0 }
                .focusEffectDisabled()
                .overlay {
                    if focused && keyboardNavigation {
                        focusShape.strokeBorder(IslandDesignTokens.emphasizedBorder, lineWidth: 1)
                            .allowsHitTesting(false)
                    }
                }
                .pointingHandCursor()
        }
    }

}

enum InteractionPreview {
    case none, hovered, pressed
}

private struct InteractionPreviewKey: EnvironmentKey {
    static let defaultValue = InteractionPreview.none
}
extension EnvironmentValues {
    var interactionPreview: InteractionPreview {
        get { self[InteractionPreviewKey.self] }
        set { self[InteractionPreviewKey.self] = newValue }
    }
}

/// Feedback for rows that preserve double-click and drag-to-export gestures.
struct IslandRowFeedback: ViewModifier {
    @State private var hovered = false
    @GestureState private var pressed = false

    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(hovered ? 0.07 : 0)))
            .scaleEffect(pressed ? 0.96 : 1)
            .brightness(pressed ? 0.04 : 0)
            .animation(.easeOut(duration: 0.12), value: hovered)
            .onHover { hovered = $0 }
            .simultaneousGesture(DragGesture(minimumDistance: 0).updating($pressed) { _, state, _ in state = true })
            .pointingHandCursor()
    }
}

extension IslandInteractionButtonStyle where S == Capsule {
    init() { focusShape = Capsule() }
}

/// A C2-continuous fade: constant black through the header, with no interior stops.
nonisolated enum NotchGradient {
    static func opacity(at progress: CGFloat) -> CGFloat {
        let t = min(1, max(0, progress))
        return 1 - 0.9 * t * t * t * (t * (t * 6 - 15) + 10)
    }
}
