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

    @Test func glassDiagnosticsValidateAndStayIsolated() {
        for name in GlassBackdropOptions.materials.keys {
            let args = ["app", "--qa-scene", "home", "--glass-backdrop", "visual", "--glass-material", name, "--glass-tint", "0.25"]
            #expect(QASceneOptions.parse(args) != nil)
            #expect(GlassBackdropOptions.parse(args, diagnostic: true).material == GlassBackdropOptions.materials[name])
            #expect(GlassBackdropOptions.parse(args, diagnostic: true).tint == 0.25)
            #expect(GlassBackdropOptions.parse(args, diagnostic: false).tint == 0)
            #expect(GlassBackdropOptions.parse(args, diagnostic: false).material == .menu)
        }
        for (key, value) in [("--glass-backdrop", "bad"), ("--glass-material", "bad"), ("--glass-tint", "nan"), ("--glass-tint", "-0.1"), ("--glass-tint", "1.1")] {
            #expect(QASceneOptions.parse(["app", "--qa-scene", "home", key, value]) == nil)
        }
        let args = ["app", "--glass-backdrop", "glass"]
        #expect(GlassBackdropOptions.parse(args, diagnostic: true).glass)
        #expect(!GlassBackdropOptions.parse(args, diagnostic: false).glass)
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
            #expect(model.isQAScene && model.acceptsPointerHover)
            #expect(model.isReadmeDemo == (scene != "collapsed"))
            #expect(model.presentation == (scene == "collapsed" ? .collapsed : .expanded))
            model.hoverChanged(false)
            #expect(model.presentation == (scene == "collapsed" ? .collapsed : .expanded))
            #expect(model.hardware.audioDevices.count > 10)
            #expect(model.clipboard.visibleItems.count > 10)
        }
    }
}
