import Testing
@testable import Notchda

@Suite struct ContextBackgroundTests {
    @Test func paletteBoundariesAndPrecipitation() {
        #expect(HomePalette.resolve(hour: 5) == .dawn)
        #expect(HomePalette.resolve(hour: 6) == .dawn)
        #expect(HomePalette.resolve(hour: 7) == .day)
        #expect(HomePalette.resolve(hour: 17) == .dusk)
        #expect(HomePalette.resolve(hour: 20) == .night)
        for symbol in ["cloud.rain.fill", "cloud.drizzle.fill", "snowflake", "cloud.sleet.fill"] {
            #expect(HomePalette.resolve(hour: 12) == .day)
            #expect(HomePalette.isPrecipitating(symbol))
        }
    }

    @Test func homeDemosUseClearDusk() {
        for scene in [ReadmeDemoScene.controls, .calendar, .interaction] {
            let model = ReadmeDemo.makeModel(scene: scene)
            #expect(model.auditHomePalette == .dusk)
            #expect(model.auditHomeRain == false)
            #expect(model.weather.snapshot.conditionSymbol == "sun.max.fill")
        }
    }

}
