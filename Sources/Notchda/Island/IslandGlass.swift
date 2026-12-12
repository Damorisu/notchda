import AppKit
import SwiftUI

/// Native blur remains a single layer beneath the distance scrim.
struct IslandGlassBackdrop: NSViewRepresentable {
    var cornerRadius: CGFloat = 28

    func makeNSView(context: Context) -> NSView { makeBackdrop() }

    func makeBackdrop() -> NSView {
        let arguments = ProcessInfo.processInfo.arguments
        let index = arguments.firstIndex(of: "--glass-backdrop")
        let glass = index.map { arguments.indices.contains($0 + 1) && arguments[$0 + 1] == "glass" } ?? false
        if #available(macOS 26, *), glass {
            let view = NSGlassEffectView()
            view.style = .clear
            view.appearance = NSAppearance(named: .darkAqua)
            view.cornerRadius = cornerRadius
            view.tintColor = NSColor.black.withAlphaComponent(0.08)
            return view
        }
        let view = NSVisualEffectView()
        view.material = .popover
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
    @Environment(\.islandReduceTransparency) private var reduceTransparency
    @Environment(\.islandContrast) private var contrast
    let headerHeight: CGFloat
    let expansion: CGFloat
    var hasPhysicalNotch = true

    var body: some View {
        GeometryReader { proxy in
            let shoulderInset = (hasPhysicalNotch ? 8.0 : 12.0) + (IslandShape.expandedShoulderInset - (hasPhysicalNotch ? 8.0 : 12.0)) * expansion
            ZStack(alignment: .top) {
                if reduceTransparency {
                    Color(red: 11 / 255, green: 12 / 255, blue: 15 / 255)
                    Color.black.frame(height: headerHeight)
                } else {
                    Group {
                        if auditImageRendering { Color.black.opacity(0.38) }
                        else { IslandGlassBackdrop(cornerRadius: (hasPhysicalNotch ? 12 : 19) + (hasPhysicalNotch ? 16 : 9) * expansion) }
                    }
                    .padding(.horizontal, shoulderInset)
                    .overlay {
                        EllipticalNotchScrim(headerHeight: headerHeight, hasPhysicalNotch: hasPhysicalNotch, increasedContrast: contrast == .increased, shoulderInset: shoulderInset)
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
    @Environment(\.islandReduceTransparency) private var reduceTransparency
    @Environment(\.islandContrast) private var contrast
    let shape: S
    let fill: Color

    func body(content: Content) -> some View {
        content.background {
            shape.fill(fill)
                .overlay(shape.stroke(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom), lineWidth: contrast == .increased ? 1 : 0.75))
        }
        .overlay(shape.stroke(contrast == .increased ? Color.white.opacity(0.50) : .clear, lineWidth: 1))
    }
}


extension View {
    func islandControlGlass<S: Shape>(_ shape: S, fill: Color = IslandDesignTokens.controlFill) -> some View {
        modifier(IslandControlGlass(shape: shape, fill: fill))
    }

    func islandControlGroup() -> some View {
        self
    }
}

extension View {
    func controlForeground(prominent: Bool, reduceTransparency: Bool) -> Color {
        return prominent ? .black : IslandDesignTokens.primaryText
    }
}

struct IslandInteractionButtonStyle<S: Shape>: ButtonStyle {
    let shape: S
    var minHitSize = CGSize(width: 28, height: 28)
    var prominent = false
    func makeBody(configuration: Configuration) -> some View {
        Feedback(configuration: configuration, shape: shape, minHitSize: minHitSize, prominent: prominent)
    }
    private struct Feedback: View {
        let configuration: ButtonStyleConfiguration
        let shape: S
        let minHitSize: CGSize
        let prominent: Bool
        @State private var hovered = false
        @Environment(\.isFocused) private var focused
        @Environment(\.islandKeyboardNavigation) private var keyboard
        @Environment(\.isEnabled) private var enabled
        @Environment(\.interactionPreview) private var preview
        @Environment(\.islandSystemReduceMotion) private var systemReduceMotion
        @Environment(\.islandReduceMotion) private var reduceMotion
        var body: some View {
            let down = configuration.isPressed || preview == .pressed
            configuration.label
                .overlay {
                    let active = enabled && (hovered || preview == .hovered || down)
                    shape.fill((prominent ? Color.black : .white).opacity(active ? (down ? (prominent ? 0.18 : 0.20) : (prominent ? 0.08 : 0.11)) : 0))
                        .overlay(shape.stroke(.white.opacity(active && !prominent ? 0.28 : 0), lineWidth: 0.75))
                        .allowsHitTesting(false)
                }
                .overlay { shape.stroke(.white.opacity(focused && keyboard ? 0.65 : 0), lineWidth: 2).allowsHitTesting(false) }
                .scaleEffect(systemReduceMotion || reduceMotion ? 1 : down ? 0.955 : prominent && hovered ? 1.015 : 1)
                .animation(systemReduceMotion || reduceMotion ? nil : .easeOut(duration: 0.12), value: hovered)
                .frame(minWidth: minHitSize.width, minHeight: minHitSize.height)
                .contentShape(shape)
                .focusEffectDisabled(true)
                .onHover { hovered = $0 }
                .pointingHandCursor()
        }
    }
}
extension IslandInteractionButtonStyle where S == Capsule {
    init() { shape = Capsule() }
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
    var cornerRadius: CGFloat = 10
    @Environment(\.islandSystemReduceMotion) private var systemReduceMotion
    @Environment(\.islandReduceMotion) private var reduceMotion
    @Environment(\.interactionPreview) private var preview
    @State private var hovered = false
    @GestureState private var pressed = false

    func body(content: Content) -> some View {
        content
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.white.opacity(hovered || preview == .hovered ? 0.09 : 0))
                    .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(.white.opacity(hovered || preview == .hovered ? 0.24 : 0), lineWidth: 0.75))
                    .allowsHitTesting(false)
            }
            .scaleEffect(pressed && !systemReduceMotion && !reduceMotion ? 0.96 : 1)
            .brightness(pressed ? 0.04 : 0)
            .animation(systemReduceMotion || reduceMotion ? nil : .easeOut(duration: 0.12), value: hovered)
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
    var interactions: FocusInteractions = .activate
    @FocusState private var focused: Bool
    @Environment(\.islandKeyboardNavigation) private var keyboard
    func body(content: Content) -> some View {
        content.focusable(true, interactions: interactions)
            .focused($focused)
            .focusEffectDisabled(true)
            .overlay {
                if focused && keyboard {
                    shape.strokeBorder(.black.opacity(0.45), lineWidth: 3.5)
                        .overlay(shape.strokeBorder(.white.opacity(0.85), lineWidth: 2))
                        .padding(-2).allowsHitTesting(false)
                }
            }
    }
}

/// The scrim is sampled in shell coordinates, with an eighteen point ear feather.
struct EllipticalNotchScrim: View {
    let headerHeight: CGFloat
    var hasPhysicalNotch = true
    let increasedContrast: Bool
    var shoulderInset: CGFloat = 16
    var body: some View {
        Canvas { context, size in
            let key = "\(Int(size.width))-\(Int(size.height))-\(headerHeight)-\(hasPhysicalNotch)-\(increasedContrast)-\(shoulderInset)" as NSString
            let image: CGImage
            if let cached = Self.cache.object(forKey: key) { image = cached }
            else {
                let width = max(1, Int(size.width.rounded(.up)))
                let height = max(1, Int(size.height.rounded(.up)))
                let bodyHeight = max(1, size.height - headerHeight)
                let ay = bodyHeight * 0.92
                let ax = max(1, size.width - shoulderInset * 2) * 0.68
                var pixels = [UInt8](repeating: 0, count: width * height * 4)
                for y in 0..<height {
                    let dy = max(0, CGFloat(y) - (hasPhysicalNotch ? headerHeight : headerHeight * 0.5))
                    let t = min(1, max(0, CGFloat(y) - headerHeight) / 18)
                    let feather = 1 - t * t * (3 - 2 * t)
                    for x in 0..<width {
                        let d = min(1, hypot((CGFloat(x) - size.width / 2) / ax, dy / ay))
                        let alpha = NotchGlassFalloff.alpha(distance: d, increasedContrast: increasedContrast)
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

private struct IslandReduceMotionKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var islandReduceMotion: Bool {
        get { self[IslandReduceMotionKey.self] }
        set { self[IslandReduceMotionKey.self] = newValue }
    }
}

enum IslandControlRole { case prominent, selected, standard, subtle }
extension View {
    func islandControlSurface<S: Shape>(_ shape: S, role: IslandControlRole) -> some View {
        self.background {
            if role != .prominent { shape.fill(.black.opacity(0.48)) }
        }
        .islandControlGlass(shape, fill: role == .prominent ? .white.opacity(0.92) : role == .selected ? .white.opacity(0.22) : role == .subtle ? .white.opacity(0.06) : .white.opacity(0.12))
        .overlay(shape.stroke(.white.opacity(role == .selected ? 0.38 : 0), lineWidth: 0.75))
    }
}

enum IslandTextStyle: ShapeStyle {
    case secondary, tertiary
    func resolve(in environment: EnvironmentValues) -> Color {
        .white.opacity((environment.islandAuditAccessibility.increasedContrast ?? (environment.colorSchemeContrast == .increased)) ? (self == .secondary ? 0.88 : 0.80) : (self == .secondary ? 0.78 : 0.66))
    }
}

nonisolated struct IslandAuditAccessibility: Sendable {
    var reduceTransparency: Bool?
    var reduceMotion: Bool?
    var increasedContrast: Bool?
}
nonisolated private struct IslandAuditAccessibilityKey: EnvironmentKey {
    static let defaultValue: IslandAuditAccessibility = {
        let args = CommandLine.arguments
        guard args.contains("--qa-scene"), let index = args.firstIndex(of: "--accessibility"), args.indices.contains(index + 1) else { return IslandAuditAccessibility() }
        return IslandAuditAccessibility(reduceTransparency: args[index + 1] == "opaque", increasedContrast: args[index + 1] == "contrast")
    }()
}
extension EnvironmentValues {
    nonisolated var islandAuditAccessibility: IslandAuditAccessibility {
        get { self[IslandAuditAccessibilityKey.self] }
        set { self[IslandAuditAccessibilityKey.self] = newValue }
    }
}

extension EnvironmentValues {
    nonisolated var islandReduceTransparency: Bool {
        islandAuditAccessibility.reduceTransparency ?? accessibilityReduceTransparency
    }
    nonisolated var islandSystemReduceMotion: Bool {
        islandAuditAccessibility.reduceMotion ?? accessibilityReduceMotion
    }
    nonisolated var islandContrast: ColorSchemeContrast {
        islandAuditAccessibility.increasedContrast.map { $0 ? .increased : .standard } ?? colorSchemeContrast
    }
}

nonisolated enum NotchGlassFalloff {
    private static let locations = [0.0, 0.22, 0.48, 0.75, 1.0]
    private static let normal = [1.0, 0.50, 0.22, 0.08, 0.00]
    private static let increased = [1.0, 0.78, 0.62, 0.50, 0.44]
    static func alpha(distance: Double, increasedContrast: Bool) -> Double {
        let d = min(1, max(0, distance))
        let stops = increasedContrast ? increased : normal
        let segment = min(3, max(0, (locations.firstIndex(where: { $0 >= d }) ?? 4) - 1))
        let fraction = (d - locations[segment]) / (locations[segment + 1] - locations[segment])
        return stops[segment] + (stops[segment + 1] - stops[segment]) * fraction
    }
}
