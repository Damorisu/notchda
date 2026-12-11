import AppKit
import CryptoKit
import Foundation
import Testing
@testable import Notchda

@Suite struct ControlSurfaceInteractionTests {
    @Test func testDesktopAndFinderFileWindowHaveDifferentCompactMediaContexts() {
        let frame = CGRect(x: 0, y: 0, width: 1728, height: 1117)
        let folder = DesktopWindowSnapshot(ownerPID: 10, layer: 0, bounds: CGRect(x: 100, y: 100, width: 800, height: 600))
        #expect(DesktopContextProbe.isDesktopActive(foregroundPID: 10, foregroundIsFinder: true, ownPID: 30, screenFrame: frame, windows: []))
        #expect(!DesktopContextProbe.isDesktopActive(foregroundPID: 10, foregroundIsFinder: true, ownPID: 30, screenFrame: frame, windows: [folder]))
        let otherScreen = DesktopWindowSnapshot(ownerPID: 20, layer: 0, bounds: CGRect(x: 1800, y: 100, width: 800, height: 600))
        #expect(DesktopContextProbe.isDesktopActive(foregroundPID: 20, foregroundIsFinder: false, ownPID: 30, screenFrame: frame, windows: [otherScreen]))
    }

    @Test func testContinuousInputCoalescesSamplesAndFlushesTheFinalFraction() {
        var time: TimeInterval = 0
        var values: [Double] = []
        let input = ContinuousControlInput(now: { time })
        input.submit(0.371) { values.append($0) }
        time = 0.003
        input.submit(0.372) { values.append($0) }
        time = 0.006
        input.submit(0.374) { values.append($0) }
        #expect(values == [0.371])
        input.finish()
        #expect(values == [0.371, 0.374])
    }

    @Test func testHorizontalSpacesSwipesAndMomentumNeverProduceControlSteps() {
        var scroll = ControlScrollAccumulator()
        #expect(scroll.consume(deltaX: 0, deltaY: 8, isPrecise: true, isMomentum: false) == nil)
        #expect(scroll.consume(deltaX: 100, deltaY: 3, isPrecise: true, isMomentum: false) == nil)
        #expect(scroll.consume(deltaX: 0, deltaY: 5, isPrecise: true, isMomentum: false) == nil)
        #expect(scroll.consume(deltaX: 0, deltaY: 80, isPrecise: true, isMomentum: true) == nil)
        #expect(scroll.consume(deltaX: 0, deltaY: 7, isPrecise: true, isMomentum: false) == nil)
        #expect(scroll.consume(deltaX: 0, deltaY: 5, isPrecise: true, isMomentum: false) == 1)
    }

    @Test func testDragCoordinatesClampToTheControlAndPreserveAxisDirection() {
        let size = CGSize(width: 68, height: 144)
        #expect(ControlSliderAxis.vertical.fraction(at: CGPoint(x: 34, y: -10), in: size) == 1)
        #expect(ControlSliderAxis.vertical.fraction(at: CGPoint(x: 34, y: 150), in: size) == 0)
        #expect(ControlSliderAxis.vertical.fraction(at: CGPoint(x: 34, y: 72), in: size) == 0.5)
        #expect(ControlSliderAxis.horizontal.fraction(at: CGPoint(x: 34, y: 72), in: size) == 0.5)
        #expect(ControlSliderAxis.vertical.fraction(at: .zero, in: .zero) == nil)
    }

    @Test func testPhysicalCameraFootprintIsTransparentInEveryPanelSize() {
        let geometry = NotchGeometry(
            screenFrame: NSRect(x: 0, y: 0, width: 1728, height: 1117),
            hasPhysicalNotch: true,
            physicalNotchWidth: 185,
            physicalNotchHeight: 32
        )
        for width: CGFloat in [185, 255, 460] {
            let bounds = CGRect(x: 0, y: 0, width: width, height: 312)
            let mask = HardwareNotchExclusionMask(geometry: geometry).path(in: bounds)
            #expect(!mask.contains(CGPoint(x: width / 2, y: 12), eoFill: true))
            #expect(mask.contains(CGPoint(x: width / 2, y: 60), eoFill: true))
        }
        #expect(NotchGeometry.fallback.hardwareCutoutRect(in: CGRect(x: 0, y: 0, width: 460, height: 280)) == nil)
    }
}
