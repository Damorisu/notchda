import AppKit
import SwiftUI

/// The backdrop stays uniform; only the black overlay fades toward the body edge.
struct IslandGlassBackdrop: NSViewRepresentable {
    var cornerRadius: CGFloat = 28

    func makeNSView(context: Context) -> NSView {
        let arguments = ProcessInfo.processInfo.arguments
        let index = arguments.firstIndex(of: "--glass-backdrop")
        let visual = index.map { arguments.indices.contains($0 + 1) && arguments[$0 + 1] == "visual" } ?? false
        if #available(macOS 26, *), !visual {
            let view = NSGlassEffectView()
            view.style = .regular
            view.appearance = NSAppearance(named: .darkAqua)
            view.cornerRadius = cornerRadius
            view.tintColor = NSColor.black.withAlphaComponent(0.18)
            return view
        }
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if #available(macOS 26, *), let glass = nsView as? NSGlassEffectView {
            glass.cornerRadius = cornerRadius
        }
    }
}

struct IslandBodyBackdrop: View {
    @Environment(\.auditImageRendering) private var auditImageRendering
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    let headerHeight: CGFloat
    let expansion: CGFloat

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                if reduceTransparency {
                    Color(red: 11 / 255, green: 12 / 255, blue: 15 / 255)
                    Color.black.frame(height: headerHeight)
                } else {
                    Group {
                        if auditImageRendering { Color.black.opacity(0.18) }
                        else { IslandGlassBackdrop(cornerRadius: 8 + 20 * expansion) }
                    }
                    .overlay {
                        EllipticalNotchScrim(headerHeight: headerHeight, increasedContrast: contrast == .increased)
                    }
                    .opacity(expansion)
                    Color.black.opacity(1 - expansion)
                    Color.black.frame(height: headerHeight)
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
    func controlForeground(prominent: Bool, reduceTransparency: Bool) -> Color {
        if #available(macOS 26, *), !reduceTransparency {
            return IslandDesignTokens.primaryText
        }
        return prominent ? .black : IslandDesignTokens.primaryText
    }
}

struct IslandInteractionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Feedback(configuration: configuration)
    }

    private struct Feedback: View {
        let configuration: ButtonStyleConfiguration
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

private struct KeyboardNavigationKey: EnvironmentKey {
    static let defaultValue = false
}
extension EnvironmentValues {
    var islandKeyboardNavigation: Bool {
        get { self[KeyboardNavigationKey.self] }
        set { self[KeyboardNavigationKey.self] = newValue }
    }
}

struct IslandKeyboardFocus<S: InsettableShape>: ViewModifier {
    let shape: S
    @FocusState private var focused: Bool
    @Environment(\.islandKeyboardNavigation) private var keyboard
    func body(content: Content) -> some View {
        content.focusable(true, interactions: .activate)
            .focused($focused)
            .focusEffectDisabled(true)
            .overlay { shape.strokeBorder(.white.opacity(focused && keyboard ? 0.65 : 0), lineWidth: 2).padding(-2).allowsHitTesting(false) }
    }
}

/// The scrim is sampled in shell coordinates, with a fourteen point ear feather.
struct EllipticalNotchScrim: View {
    let headerHeight: CGFloat
    let increasedContrast: Bool
    var body: some View {
        Canvas { context, size in
            let key = "\(Int(size.width))-\(Int(size.height))-\(headerHeight)-\(increasedContrast)" as NSString
            let image: CGImage
            if let cached = Self.cache.object(forKey: key) { image = cached }
            else {
                let width = max(1, Int(size.width.rounded(.up)))
                let height = max(1, Int(size.height.rounded(.up)))
                let bodyHeight = max(1, size.height - headerHeight)
                let ay = bodyHeight * (bodyHeight > 240 ? 0.96 : 0.94)
                let ax = size.width * 0.72
                let stops: [Double] = increasedContrast ? [1, 0.78, 0.62, 0.50, 0.44] : [1, 0.62, 0.34, 0.16, 0.06]
                let locations = [0.0, 0.22, 0.48, 0.75, 1.0]
                var pixels = [UInt8](repeating: 0, count: width * height * 4)
                for y in 0..<height {
                    let dy = max(0, CGFloat(y) - headerHeight)
                    let t = min(1, dy / 14)
                    let feather = 1 - t * t * (3 - 2 * t)
                    for x in 0..<width {
                        let d = min(1, hypot((CGFloat(x) - size.width / 2) / ax, dy / ay))
                        let segment = min(3, max(0, (locations.firstIndex(where: { $0 >= d }) ?? 4) - 1))
                        let fraction = (d - locations[segment]) / (locations[segment + 1] - locations[segment])
                        let alpha = stops[segment] + (stops[segment + 1] - stops[segment]) * fraction
                        pixels[(y * width + x) * 4 + 3] = UInt8((max(alpha, feather) * 255).rounded())
                    }
                }
                guard let provider = CGDataProvider(data: Data(pixels) as CFData),
                      let rendered = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                          bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                          provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return }
                image = rendered
                Self.cache.setObject(image, forKey: key)
            }
            context.draw(Image(decorative: image, scale: 1), in: CGRect(origin: .zero, size: size))
        }
    }
    private static let cache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.countLimit = 48
        return cache
    }()
}
