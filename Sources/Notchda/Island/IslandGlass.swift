import AppKit
import SwiftUI

/// The backdrop stays uniform; only the black overlay fades toward the body edge.
struct IslandGlassBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let options = GlassBackdropOptions.parse(ProcessInfo.processInfo.arguments,
                                                 diagnostic: DiagnosticIsolation.isActive)
        if #available(macOS 26, *), options.glass {
            let view = NSGlassEffectView()
            view.style = .regular
            view.tintColor = NSColor.black.withAlphaComponent(0.50)
            return view
        }
        let view = NSVisualEffectView()
        view.material = options.material
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        if options.tint > 0 {
            let tint = NSView(frame: view.bounds)
            tint.autoresizingMask = [.width, .height]
            tint.wantsLayer = true
            tint.layer?.backgroundColor = NSColor.black.withAlphaComponent(options.tint).cgColor
            view.addSubview(tint)
        }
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
            ZStack(alignment: .top) {
                Group {
                    if auditImageRendering { Color.black.opacity(0.50) }
                    else { IslandGlassBackdrop() }
                }
                .overlay { ProceduralGrain().opacity(0.035).blendMode(.overlay) }
                .mask(alignment: .top) {
                    VStack(spacing: 0) {
                        Color.black.opacity(continuous ? 1 : 0).frame(height: continuous ? 0 : headerHeight)
                        Color.black
                    }
                }
                VStack(spacing: 0) {
                    Color.black.frame(height: headerHeight)
                    Image(decorative: NotchGradient.lutImage, scale: 1)
                        .resizable().interpolation(.high)
                }
                .opacity(continuous ? 1 : 0)
                Image(decorative: contrast == .increased ? VerticalGradientTexture.mediaHigh : VerticalGradientTexture.media, scale: 1)
                    .resizable().interpolation(.high)
                .frame(height: max(0, proxy.size.height - headerHeight))
                .offset(y: headerHeight)
                .opacity(continuous ? 0 : expansion)
                Color.black.mask(alignment: .top) {
                    VStack(spacing: 0) {
                        Color.black.frame(height: headerHeight)
                        Color.black.opacity(reduceTransparency ? 1 : 1 - expansion)
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

private struct IslandControlGlass<S: Shape>: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    let shape: S
    let fill: Color
    let interactive: Bool

    func body(content: Content) -> some View {
        Group {
            if #available(macOS 26, *), !reduceTransparency {
                content.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
            } else {
                content.background(shape.fill(fill))
            }
        }
        .overlay(shape.stroke(contrast == .increased ? Color.white.opacity(0.45) : .clear, lineWidth: 1))
    }
}

private struct IslandControlGroup: ViewModifier {
    let spacing: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if #available(macOS 26, *), !reduceTransparency {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

extension View {
    func islandControlGlass<S: Shape>(_ shape: S, fill: Color = IslandDesignTokens.controlFill, interactive: Bool = true) -> some View {
        modifier(IslandControlGlass(shape: shape, fill: fill, interactive: interactive))
    }

    func islandControlGroup(spacing: CGFloat = IslandDesignTokens.spacing) -> some View {
        modifier(IslandControlGroup(spacing: spacing))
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
    var deviceFeedback = false
    @Environment(\.outputDeviceSurface) private var outputDeviceSurface

    init(focusShape: S) { self.focusShape = focusShape }
    init(shape: S) { focusShape = shape; deviceFeedback = true }
    @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        if deviceFeedback || outputDeviceSurface {
            DeviceFeedback(configuration: configuration, shape: focusShape)
        } else {
            Feedback(configuration: configuration, focusShape: focusShape)
        }
    }
    private struct DeviceFeedback: View {
        let configuration: ButtonStyleConfiguration
        let shape: S
        @State private var hovered = false
        @Environment(\.isFocused) private var focused
        @Environment(\.keyboardNavigation) private var keyboard
        @Environment(\.isEnabled) private var enabled
        @Environment(\.interactionPreview) private var preview
        @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
        @Environment(\.outputDeviceReduceMotion) private var reduceMotion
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
                .scaleEffect(systemReduceMotion || reduceMotion ? 1 : down ? 0.955 : 1)
                .animation(systemReduceMotion || reduceMotion ? nil : .easeOut(duration: 0.12), value: hovered)
                .frame(minWidth: 28, minHeight: 28)
                .contentShape(shape)
                .focusEffectDisabled(true)
                .onHover { hovered = $0 }
                .pointingHandCursor()
        }
    }

    private struct Feedback: View {
        let configuration: ButtonStyleConfiguration
        let focusShape: S
        @Environment(\.isFocused) private var focused
        @Environment(\.keyboardNavigation) private var keyboardNavigation
        @Environment(\.islandReduceMotion) private var reduceMotion
        @State private var hovered = false
        @Environment(\.isEnabled) private var enabled
        @Environment(\.interactionPreview) private var preview

        var body: some View {
            let down = configuration.isPressed || preview == .pressed
            configuration.label
                .frame(minWidth: 28, minHeight: 28)
                .contentShape(Rectangle())
                .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(enabled && (hovered || preview == .hovered || down) ? (down ? 0.10 : 0.07) : 0)))
                .scaleEffect(reduceMotion ? 1 : down ? 0.96 : 1)
                .brightness(down ? 0.04 : 0)
                .animation(reduceMotion ? IslandDesignTokens.reduceMotionAnimation : IslandDesignTokens.controlPressSpring, value: down)
                .animation(reduceMotion ? IslandDesignTokens.reduceMotionAnimation : IslandDesignTokens.controlPressSpring, value: hovered)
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
    static let lutSampleCount = 4096
    static let lutSamples: [UInt16] = (0..<lutSampleCount).map {
        UInt16((opacity(at: CGFloat($0) / CGFloat(lutSampleCount - 1)) * 65535).rounded())
    }
    static let lutImage: CGImage = {
        let pixels: [UInt16] = lutSamples.flatMap { [0, 0, 0, $0] }
        let data = pixels.withUnsafeBytes { Data($0) }
        return CGImage(width: 1, height: lutSampleCount, bitsPerComponent: 16, bitsPerPixel: 64,
            bytesPerRow: 8, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue).union(.byteOrder16Little),
            provider: CGDataProvider(data: data as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    }()

    static func opacity(at progress: CGFloat) -> CGFloat {
        let t = min(1, max(0, progress))
        return 1 - 0.9 * t * t * t * (t * (t * 6 - 15) + 10)
    }
}

enum IslandControlRole { case prominent, selected, standard }
extension View {
    func islandControlSurface<S: Shape>(_ shape: S, role: IslandControlRole) -> some View {
        self.background {
            if role != .prominent { shape.fill(.black.opacity(0.48)) }
        }
        .background(shape.fill(role == .prominent ? .white.opacity(0.92) : role == .selected ? .white.opacity(0.22) : .white.opacity(0.12)))
        .overlay {
            Image(decorative: VerticalGradientTexture.controlRim, scale: 1)
                .resizable().interpolation(.high)
                .mask { shape.stroke(.white, lineWidth: 0.75) }
                .allowsHitTesting(false)
        }
        .overlay(shape.stroke(.white.opacity(role == .selected ? 0.38 : 0), lineWidth: 0.75))
    }
}

enum IslandTextStyle: ShapeStyle {
    case secondary, tertiary
    func color(_ contrast: ColorSchemeContrast) -> Color {
        .white.opacity(contrast == .increased ? (self == .secondary ? 0.88 : 0.80) : (self == .secondary ? 0.78 : 0.66))
    }
    func resolve(in environment: EnvironmentValues) -> Color {
        color(environment.colorSchemeContrast)
    }
}

private struct OutputDeviceSurfaceKey: EnvironmentKey { static let defaultValue = false }
private struct OutputDeviceReduceMotionKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var outputDeviceSurface: Bool {
        get { self[OutputDeviceSurfaceKey.self] }
        set { self[OutputDeviceSurfaceKey.self] = newValue }
    }
    var outputDeviceReduceMotion: Bool {
        get { self[OutputDeviceReduceMotionKey.self] }
        set { self[OutputDeviceReduceMotionKey.self] = newValue }
    }
}

nonisolated struct GlassBackdropOptions {
    static let materials: [String: NSVisualEffectView.Material] = [
        "hudWindow": .hudWindow, "popover": .popover, "menu": .menu, "sidebar": .sidebar,
        "underWindowBackground": .underWindowBackground, "fullScreenUI": .fullScreenUI,
        "headerView": .headerView, "windowBackground": .windowBackground,
        "contentBackground": .contentBackground, "sheet": .sheet, "titlebar": .titlebar
    ]
    var glass = false
    var material: NSVisualEffectView.Material = .menu
    var tint: Double = 0
    static func parse(_ arguments: [String], diagnostic: Bool) -> Self {
        guard diagnostic else { return Self() }
        func value(_ key: String) -> String? {
            guard let i = arguments.firstIndex(of: key), arguments.indices.contains(i + 1) else { return nil }
            return arguments[i + 1]
        }
        var options = Self()
        options.glass = value("--glass-backdrop") == "glass"
        if let name = value("--glass-material"), let material = materials[name] { options.material = material }
        if let text = value("--glass-tint"), let tint = Double(text), tint.isFinite, (0...1).contains(tint) { options.tint = tint }
        return options
    }
}

/// Immutable premultiplied textures stretch in the compositor as the shell resizes.
nonisolated enum VerticalGradientTexture {
    static let media = image(white: 0, stops: [(0, 1), (0.22, 0.68), (0.52, 0.42), (0.80, 0.24), (1, 0.14)])
    static let mediaHigh = image(white: 0, stops: [(0, 1), (0.22, 0.68), (0.52, 0.62), (0.80, 0.54), (1, 0.48)])
    static let rim = image(white: 1, stops: [(0, 0), (1, 1)])
    static let controlRim = image(white: 1, stops: [(0, 0.28), (1, 0.06)])
    static let outputCardRim = image(white: 1, stops: [(0, 0.30), (1, 0.05)])
    static let ambientMask = image(white: 0, stops: [(0, 1), (0.5, 0.55), (1, 0.22)])

    private static func image(white: Double, stops: [(Double, Double)]) -> CGImage {
        let height = 4096
        let pixels: [UInt16] = (0..<height).flatMap { row in
            let t = Double(row) / Double(height - 1)
            let upper = stops.firstIndex { $0.0 >= t } ?? stops.count - 1
            let lower = max(0, upper - 1)
            let span = stops[upper].0 - stops[lower].0
            let f = span > 0 ? (t - stops[lower].0) / span : 0
            let alpha = stops[lower].1 + f * (stops[upper].1 - stops[lower].1)
            let a = UInt16((alpha * 65535).rounded())
            let c = UInt16((white * alpha * 65535).rounded())
            return [c, c, c, a]
        }
        let data = pixels.withUnsafeBytes { Data($0) }
        return CGImage(width: 1, height: height, bitsPerComponent: 16, bitsPerPixel: 64,
            bytesPerRow: 8, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue).union(.byteOrder16Little),
            provider: CGDataProvider(data: data as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    }
}
