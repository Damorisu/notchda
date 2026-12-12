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
            view.tintColor = NSColor.black.withAlphaComponent(0.65)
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

    var body: some View {
        GeometryReader { proxy in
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
                            Color.clear
                        } else {
                            IslandGlassBackdrop()
                        }
                    }
                        .overlay {
                            LinearGradient(stops: [
                                .init(color: .black, location: 0),
                                .init(color: .black.opacity(0.75), location: 0.25),
                                .init(color: .black.opacity(contrast == .increased ? 0.78 : 0.55), location: 0.5),
                                .init(color: .black.opacity(contrast == .increased ? 0.65 : 0.35), location: 0.75),
                                .init(color: .black.opacity(contrast == .increased ? 0.55 : 0.22), location: 1)
                            ], startPoint: .top, endPoint: .bottom)
                        }
                        .frame(height: max(0, proxy.size.height - headerHeight))
                        .offset(y: headerHeight)
                        .opacity(expansion)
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
                content.background {
                    Color.clear
                        .glassEffect(.regular.interactive(), in: shape)
                        .compositingGroup()
                }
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
