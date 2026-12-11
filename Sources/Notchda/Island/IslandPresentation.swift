import AppKit
import Foundation

nonisolated enum IslandPresentation: Equatable {
    case collapsed
    case expanded

    var usesExpandedLayout: Bool {
        self == .expanded
    }
}

