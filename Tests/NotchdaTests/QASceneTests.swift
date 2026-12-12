import AppKit
import Testing
@testable import Notchda

struct QASceneTests {
    @Test func parsesScenesAndDefaults() {
        for scene in QASceneOptions.scenes {
            let options = QASceneOptions.parse(["Notchda", "--qa-scene", scene])
            #expect(options?.scene == scene)
            #expect(options?.duration == 60)
            #expect(options?.backdrop == "none")
        }
        #expect(QASceneOptions.parse(["app", "--backdrop", "light", "--duration", "12.5", "--qa-scene", "home"]) == QASceneOptions(scene: "home", backdrop: "light", duration: 12.5))
    }

    @Test func parsesAccessibilityCaptureModes() {
        for mode in ["normal", "contrast", "opaque", "keyboard"] {
            #expect(QASceneOptions.parse(["app", "--qa-scene", "home", "--accessibility", mode]) != nil)
        }
        #expect(QASceneOptions.parse(["app", "--qa-scene", "home", "--accessibility", "invalid"]) == nil)
    }

    @Test func rejectsInvalidArguments() {
        for args in [[], ["--qa-scene"], ["--qa-scene", "bad"],
                     ["--qa-scene", "home", "--backdrop", "bad"],
                     ["--qa-scene", "home", "--duration", "nan"],
                     ["--qa-scene", "home", "--duration", "0"],
                     ["--qa-scene", "home", "--duration", "-1"],
                     ["--qa-scene", "home", "--qa-scene", "media"],
                     ["--qa-scene", "home", "--unknown", "x"]] {
            #expect(QASceneOptions.parse(["app"] + args) == nil)
        }
    }

    @Test func coordinatesUsePrimaryScreenTopAndPreserveNegativeOrigins() {
        #expect(QAScene.controlLine(id: "timer-dial", rect: CGRect(x: -100, y: 700, width: 80, height: 90), desktopTop: 1000)
                == "CONTROL timer-dial -100.00 210.00 80.00 90.00")
        #expect(QAScene.controlLine(id: "tab-home", rect: CGRect(x: 20.5, y: 1080, width: 30, height: 20), desktopTop: 1000)
                == "CONTROL tab-home 20.50 -100.00 30.00 20.00")
    }

    @Test func modelsRemainInteractiveAndPinned() {
        for scene in QASceneOptions.scenes {
            let model = QAScene.makeModel(.init(scene: scene))
            #expect(model.isQAScene && model.isReadmeDemo && model.acceptsPointerHover)
            #expect(model.presentation == .expanded)
            model.hoverChanged(false)
            #expect(model.presentation == .expanded)
            #expect(model.hardware.audioDevices.count > 10)
            #expect(model.clipboard.visibleItems.count > 10)
        }
    }
}
