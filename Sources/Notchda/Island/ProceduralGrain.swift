import AppKit
import SwiftUI

/// A deterministic tile allocated once, independent of animation and timer ticks.
struct ProceduralGrain: View {
    private static let tile: NSImage = {
        let image = NSImage(size: NSSize(width: 64, height: 64))
        image.lockFocus()
        var seed: UInt32 = 0x31415926
        for y in 0..<64 {
            for x in 0..<64 {
                seed = 1664525 &* seed &+ 1013904223
                NSColor(white: CGFloat(seed >> 24) / 255, alpha: 1).setFill()
                NSRect(x: x, y: y, width: 1, height: 1).fill()
            }
        }
        image.unlockFocus()
        return image
    }()

    var body: some View { Image(nsImage: Self.tile).resizable(resizingMode: .tile).allowsHitTesting(false) }
}

