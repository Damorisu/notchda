import AppKit

/// Ownership is fixed at the start of a gesture, including its inertial tail.
/// Reaching a document edge never transfers the gesture to the panel.
struct PanelScrollOwnership {
    private var internalOwner = false

    mutating func yieldsToContent(
        phase: NSEvent.Phase,
        momentumPhase: NSEvent.Phase,
        pointerInScrollableContent: Bool,
        modalContentOpen: Bool
    ) -> Bool {
        let starts = phase.contains(.began) || phase.contains(.mayBegin)
        let wheel = phase.isEmpty && momentumPhase.isEmpty
        if starts || wheel {
            internalOwner = pointerInScrollableContent || modalContentOpen
        } else if modalContentOpen {
            internalOwner = true
        }
        return internalOwner
    }

    static func ownsScrolling(_ view: NSView?) -> Bool {
        var ancestor = view
        while let current = ancestor {
            if current is NSScrollView || current is ScrollWheelStepView.ScrollWheelCatcherView {
                return true
            }
            ancestor = current.superview
        }
        return false
    }
}
