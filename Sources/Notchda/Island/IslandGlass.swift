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
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    let headerHeight: CGFloat
    let expansion: CGFloat

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                Color.black
                if !reduceTransparency {
                    IslandGlassBackdrop()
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
