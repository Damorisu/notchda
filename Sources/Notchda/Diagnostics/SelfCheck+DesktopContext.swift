import AppKit
import CryptoKit
import Foundation
import Observation
import os

extension SelfCheck {
    static func checkDesktopContext(failures: inout [String]) {
        let frame = CGRect(x: 0, y: 0, width: 1728, height: 1117)
        let browser = DesktopWindowSnapshot(ownerPID: 20, layer: 0, bounds: CGRect(x: 100, y: 100, width: 900, height: 700))
        let finder = DesktopWindowSnapshot(ownerPID: 10, layer: 0, bounds: CGRect(x: 200, y: 100, width: 700, height: 500))
        let island = DesktopWindowSnapshot(ownerPID: 30, layer: 26, bounds: CGRect(x: 700, y: 0, width: 255, height: 32))
        func desktop(_ windows: [DesktopWindowSnapshot], finderActive: Bool = true) -> Bool {
            DesktopContextProbe.isDesktopActive(
                foregroundPID: finderActive ? 10 : 20,
                foregroundIsFinder: finderActive,
                ownPID: 30,
                screenFrame: frame,
                windows: windows
            )
        }
        expect(desktop([island]), "bare desktop does not keep compact media visible", failures: &failures)
        expect(desktop([browser, island]), "desktop-focused Finder is distinguished from background app windows", failures: &failures)
        expect(!desktop([finder, island]), "Finder file window is an application context", failures: &failures)
        expect(!desktop([browser, island], finderActive: false), "app Space restores compact music", failures: &failures)
        let otherScreen = DesktopWindowSnapshot(ownerPID: 20, layer: 0, bounds: CGRect(x: 1800, y: 100, width: 800, height: 600))
        expect(desktop([otherScreen], finderActive: false), "windows on another screen do not fill the notch display", failures: &failures)
        expect(
            DesktopContextProbe.windowServerFrame(for: CGRect(x: 0, y: 1117, width: 1728, height: 1117), primaryTop: 1117).minY == -1117,
            "desktop detection converts vertically arranged screens to WindowServer coordinates",
            failures: &failures
        )
    }

}
