import Testing
@testable import CompanionCore

private func snapshot(_ event: GameEvent, now: Double) -> LiveGameSnapshot {
    LiveGameSnapshot(
        activePlayer: ActivePlayer(summonerName: "Me"),
        allPlayers: [
            Player(championName: "Ashe", team: .order, summonerName: "Me", position: "BOTTOM"),
            Player(championName: "Jinx", team: .chaos, summonerName: "Adc", position: "BOTTOM"),
            Player(championName: "Sejuani", team: .chaos, summonerName: "Jungler", position: "JUNGLE"),
        ],
        events: [event], gameData: GameData(gameMode: "CLASSIC", gameTime: now, mapNumber: 11))
}

@Suite struct JunglerTrackerTests {
    @Test func aTeammatesObjectiveIsNoSighting() {
        var tracker = JunglerTracker()
        let alone = GameEvent(id: 1, name: "DragonKill", time: 1195, killer: "Adc")
        #expect(tracker.update(snapshot(alone, now: 1200)) == nil)
        let helped = GameEvent(id: 1, name: "DragonKill", time: 1195, killer: "Adc", assisters: ["Jungler"])
        #expect(tracker.update(snapshot(helped, now: 1200))?.state == .seen(.dragon, .justNow))
        let own = GameEvent(id: 1, name: "BaronKill", time: 1195, killer: "Jungler")
        #expect(tracker.update(snapshot(own, now: 1200))?.state == .seen(.baron, .justNow))
    }

    @Test func aKillNamesTheLaneOnlyWhileLaning() {
        var tracker = JunglerTracker()
        let early = GameEvent(id: 1, name: "ChampionKill", time: 400, killer: "Jungler", victim: "Me")
        #expect(tracker.update(snapshot(early, now: 410))?.state == .seen(.bot, .justNow))
        let late = GameEvent(id: 1, name: "ChampionKill", time: 2098, killer: "Jungler", victim: "Me")
        #expect(tracker.update(snapshot(late, now: 2100))?.state == .seen(.fighting, .justNow))
    }
}
