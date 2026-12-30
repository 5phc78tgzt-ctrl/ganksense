import Testing
@testable import CompanionCore

@Test func manualPickupHeldAndCampClocksUseGameTimeAndResetOnDeath() throws {
    var s = try loadSnapshot("allgamedata_midgame")
    var clock = BuffTimers()
    var settings = Settings()
    settings.showObjectiveTimers = false
    settings.pickupSeconds = 45
    clock.mark(.red, .dropped, at: 900)
    clock.mark(.blue, .dropped, at: 901)
    s.gameData?.gameTime = 944.5
    let first = clock.readings(s, settings: settings)
    #expect(first.map(\.seconds) == [1, 2, 256, 257])
    #expect(first.first?.clock == "0:01")
    clock.mark(.red, .collected, at: 944.5)
    s.gameData?.gameTime = 946
    #expect(clock.readings(s, settings: settings).map(\.label) == ["Red held", "Red camp", "Blue camp"])
    s.allPlayers[0].isDead = true
    #expect(clock.readings(s, settings: settings).map(\.seconds) == [254, 255])
    s.allPlayers[0].isDead = false
    clock.mark(.blue, .clear, at: 947)
    s.gameData?.gameTime = 950
    #expect(clock.readings(s, settings: settings).map(\.label) == ["Red camp"])
    s.gameData?.gameTime = 1200
    #expect(clock.readings(s, settings: settings).isEmpty)
}

@Test func objectiveTimersUseLatestKillAndDoNotInventCrestDrops() throws {
    var s = try loadSnapshot("allgamedata_midgame")
    s.events = [.init(id: 1, name: "DragonKill", time: 500), .init(id: 2, name: "DragonKill", time: 840),
                .init(id: 3, name: "BaronKill", time: 850), .init(id: 4, name: "ChampionKill", time: 880)]
    var clock = BuffTimers()
    var settings = Settings()
    #expect(clock.readings(s, settings: settings).map(\.seconds) == [240, 310])
    s.events[1].dragonType = "Elder"
    #expect(clock.readings(s, settings: settings).first?.clock == "5:00")
    settings.showObjectiveTimers = false
    #expect(clock.readings(s, settings: settings).isEmpty)
    clock.mark(.red, .dropped, at: 895)
    s.gameData?.mapNumber = 12
    #expect(clock.readings(s, settings: Settings()).isEmpty)
}
