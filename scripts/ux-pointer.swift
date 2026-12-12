import AppKit
import CoreGraphics
import Darwin

let args = Array(CommandLine.arguments.dropFirst())
func fail() -> Never {
    fputs("usage: ux-pointer position | move|down|up|click x y | scroll x y delta\n", stderr)
    exit(2)
}
guard let command = args.first else { fail() }
if command == "position", args.count == 1 {
    guard let point = CGEvent(source: nil)?.location else { exit(1) }
    print("\(point.x) \(point.y)")
    exit(0)
}
if command == "tab", args.count == 1 {
    CGEvent(keyboardEventSource: nil, virtualKey: 48, keyDown: true)?.post(tap: .cghidEventTap)
    usleep(20_000)
    CGEvent(keyboardEventSource: nil, virtualKey: 48, keyDown: false)?.post(tap: .cghidEventTap)
    exit(0)
}
guard args.count >= 3, let x = Double(args[1]), let y = Double(args[2]), x.isFinite, y.isFinite else { fail() }
let point = CGPoint(x: x, y: y)
func post(_ type: CGEventType) {
    CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
}
switch command {
case "move" where args.count == 3: post(.mouseMoved)
case "down" where args.count == 3: post(.leftMouseDown)
case "up" where args.count == 3: post(.leftMouseUp)
case "click" where args.count == 3:
    post(.mouseMoved); usleep(15_000)
    post(.leftMouseDown); usleep(20_000); post(.leftMouseUp)
case "scroll" where args.count == 4:
    guard let delta = Int32(args[3]) else { fail() }
    post(.mouseMoved)
    for _ in 0..<15 {
        CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: delta, wheel2: 0, wheel3: 0)?.post(tap: .cghidEventTap)
        usleep(20_000)
    }
default: fail()
}
