import AppKit
import CryptoKit
import Foundation
import Observation
import os

extension SelfCheck {
    static func checkControlSurfaceInteraction(failures: inout [String]) {
        let size = CGSize(width: 68, height: 144)
        expect(ControlSliderAxis.vertical.fraction(at: CGPoint(x: 34, y: 0), in: size) == 1, "vertical control top is maximum", failures: &failures)
        expect(ControlSliderAxis.vertical.fraction(at: CGPoint(x: 34, y: 144), in: size) == 0, "vertical control bottom is zero", failures: &failures)
        expect(ControlSliderAxis.vertical.fraction(at: CGPoint(x: 34, y: -50), in: size) == 1, "drag outside control is clamped", failures: &failures)
        expect(ControlSliderAxis.horizontal.fraction(at: CGPoint(x: 34, y: 72), in: size) == 0.5, "keyboard control maps horizontal position", failures: &failures)

        var scroll = ControlScrollAccumulator()
        expect(scroll.consume(deltaX: 120, deltaY: 4, isPrecise: true, isMomentum: false) == nil, "Spaces swipe does not change hardware", failures: &failures)
        expect(scroll.consume(deltaX: 0, deltaY: 24, isPrecise: true, isMomentum: true) == nil, "momentum cannot keep changing a control", failures: &failures)
        expect(scroll.consume(deltaX: 0, deltaY: 6, isPrecise: true, isMomentum: false) == nil, "small vertical motion accumulates", failures: &failures)
        expect(scroll.consume(deltaX: 0, deltaY: 6, isPrecise: true, isMomentum: false) == 1, "intentional vertical scroll increments one step", failures: &failures)
        expect(scroll.consume(deltaX: 0, deltaY: -1, isPrecise: false, isMomentum: false) == -1, "mouse wheel decrements one step", failures: &failures)
    }

}
