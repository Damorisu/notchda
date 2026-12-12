import SwiftUI

private struct KeyboardNavigationKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var keyboardNavigation: Bool {
        get { self[KeyboardNavigationKey.self] }
        set { self[KeyboardNavigationKey.self] = newValue }
    }
}

struct KeyboardFocusRing<S: InsettableShape>: ViewModifier {
    let shape: S
    @FocusState private var focused: Bool
    @Environment(\.keyboardNavigation) private var keyboardNavigation

    func body(content: Content) -> some View {
        content.focused($focused).focusEffectDisabled()
            .overlay {
                if focused && keyboardNavigation {
                    shape.strokeBorder(IslandDesignTokens.emphasizedBorder, lineWidth: 1)
                        .allowsHitTesting(false)
                }
            }
    }
}
