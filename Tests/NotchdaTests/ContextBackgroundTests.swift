import Foundation
import Testing
@testable import Notchda

@Suite struct ContextBackgroundTests {
    @Test func paletteBoundariesAndPrecipitation() {
        #expect(HomePalette.resolve(hour: 5, symbol: "sun.max.fill") == .dawn)
        #expect(HomePalette.resolve(hour: 6, symbol: "sun.max.fill") == .dawn)
        #expect(HomePalette.resolve(hour: 7, symbol: "sun.max.fill") == .day)
        #expect(HomePalette.resolve(hour: 17, symbol: "sun.max.fill") == .dusk)
        #expect(HomePalette.resolve(hour: 20, symbol: "sun.max.fill") == .night)
        for symbol in ["cloud.rain.fill", "cloud.drizzle.fill", "snowflake", "cloud.sleet.fill"] {
            #expect(HomePalette.resolve(hour: 12, symbol: symbol) == .day)
            #expect(HomePalette.isPrecipitating(symbol))
        }
        #expect(TimerService.quantizeDialDuration(308, stepMode: .fineFiveSeconds) == 310)
    }

    @Test func homeDemosUseClearDusk() {
        for scene in [ReadmeDemoScene.controls, .calendar, .interaction] {
            let model = ReadmeDemo.makeModel(scene: scene)
            #expect(model.auditHomePalette == .dusk)
            #expect(model.auditHomeRain == false)
            #expect(model.weather.snapshot.conditionSymbol == "sun.max.fill")
        }
    }

    @Test func briefHoverAndContextResetCancelPendingExpansion() async throws {
        let model = ReadmeDemo.makeModel(scene: .controls)
        model.isReadmeDemo = false
        model.acceptsPointerHover = true
        model.resetTransientInteractions()
        model.hoverChanged(true)
        #expect(model.presentation == .collapsed)
        model.hoverChanged(false)
        try await Task.sleep(for: .milliseconds(180))
        #expect(model.presentation == .collapsed)
        model.hoverChanged(true)
        model.resetTransientInteractions()
        try await Task.sleep(for: .milliseconds(180))
        #expect(model.presentation == .collapsed)
        #expect(!model.isHovering)
        model.timer.beginDialInteraction(atAngleRadians: 0)
        model.setButtonInteractionActive(true)
        model.setMenuInteractionActive(true)
        model.resetTransientInteractions()
        #expect(!model.timer.isUserInteracting)
        #expect(!model.blocksGlobalScroll)
        #expect(model.presentation == .collapsed)
    }
}
