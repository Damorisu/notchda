import Testing
@testable import Notchda

@Test func keyInputConditions() {
    for mask in 0..<8 {
        #expect(PanelKeyPolicy.allows(textInput: mask & 1 != 0, timerEditing: mask & 2 != 0, keyboardNavigation: mask & 4 != 0) == (mask != 0))
    }
}
