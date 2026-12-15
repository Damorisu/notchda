import SwiftUI

/// One candidate across the tab strip and its nested controls. Presses never
/// write a selection. Only the original Button action can do that.
@Observable
final class IslandPreparation {
    enum Destination: Equatable {
        case tab(IslandExpandedTab)
        case shelf(ShelfSubMode)
        case devices(Bool)
    }

    private(set) var pressed: Destination?
    private(set) var incomingOwner: UUID?
    @ObservationIgnored private var motions = 0
    var isMoving: Bool { motions > 0 }

    var tab: IslandExpandedTab? {
        if case .tab(let tab) = pressed { return tab }
        return nil
    }

    var shelf: ShelfSubMode? {
        if case .shelf(let mode) = pressed { return mode }
        return nil
    }

    var devices: Bool? {
        if case .devices(let show) = pressed { return show }
        return nil
    }

    func press(_ destination: Destination, down: Bool) {
        if down {
            guard !isMoving else { return }
            pressed = destination
        } else if pressed == destination {
            pressed = nil
        }
    }

    func selectionChanged(to destination: Destination) {
        if let pressed, pressed != destination { self.pressed = nil }
    }

    // The tab strip and both nested switches share one incoming tree.
    func reserve(_ owner: UUID) -> Bool {
        guard incomingOwner == nil else { return false }
        incomingOwner = owner
        return true
    }

    func release(_ owner: UUID) {
        if incomingOwner == owner { incomingOwner = nil }
    }

    func beginMotion() {
        motions += 1
        if pressed != nil { pressed = nil }
    }

    func endMotion() { motions -= 1 }
}

/// Observe SwiftUI's native press tracking, including drags out of the button.
/// Keep the original style, release action, keyboard and accessibility behavior.
struct IslandPressStyle<Base: ButtonStyle>: ButtonStyle {
    let base: Base
    let preparation: IslandPreparation
    let destination: IslandPreparation.Destination

    func makeBody(configuration: Configuration) -> some View {
        base.makeBody(configuration: configuration)
            .onChange(of: configuration.isPressed) { _, down in
                preparation.press(destination, down: down)
            }
            .onDisappear {
                if configuration.isPressed { preparation.press(destination, down: false) }
            }
    }
}
