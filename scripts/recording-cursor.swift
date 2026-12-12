import CoreGraphics
import Foundation

let arguments = CommandLine.arguments
if arguments.count == 3, let x = Double(arguments[1]), let y = Double(arguments[2]) {
    CGWarpMouseCursorPosition(CGPoint(x: x, y: y))
} else if let position = CGEvent(source: nil)?.location {
    print("\(position.x) \(position.y)")
    let display = CGMainDisplayID()
    let bounds = CGDisplayBounds(display)
    CGWarpMouseCursorPosition(CGPoint(x: bounds.maxX - 2, y: bounds.maxY - 2))
} else {
    exit(1)
}
