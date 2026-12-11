
nonisolated enum IslandPresentation: Equatable {
    case collapsed
    case expanded

    var usesExpandedLayout: Bool {
        self == .expanded
    }
}
