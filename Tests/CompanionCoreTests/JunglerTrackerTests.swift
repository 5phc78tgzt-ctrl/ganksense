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

@Test func laneHintNeedsRecentRelevantParticipationAndHasACooldown() {
    var tracker = JunglerTracker()
    var s = snapshot(.init(id: 1, name: "DragonKill", time: 409, killer: "Jungler"), now: 410)
    #expect(tracker.update(s, highlight: false)?.laneEvent == nil)
    s.allPlayers[0].position = "TOP"
    #expect(tracker.update(s)?.laneEvent == nil)
    s.allPlayers[0].position = "BOTTOM"
    #expect(tracker.update(s)?.laneEvent == 409)
    s.gameData?.gameTime = 415
    #expect(tracker.update(s)?.laneEvent == nil)
    s.allPlayers.append(.init(championName: "Lux", team: .order, summonerName: "Partner", position: "UTILITY"))
    s.events.append(.init(id: 2, name: "ChampionKill", time: 414, killer: "Adc", victim: "Partner", assisters: ["Jungler"]))
    #expect(tracker.update(s)?.laneEvent == nil)
    s.gameData?.gameTime = 441
    s.events[1].time = 440
    #expect(tracker.update(s)?.laneEvent == 440)
    s.allPlayers[0].isDead = true
    #expect(tracker.update(s)?.laneEvent == nil)
    s.allPlayers[0].isDead = false
    s.allPlayers[2].isDead = true
    #expect(tracker.update(s)?.laneEvent == nil)
    s.allPlayers[2].isDead = false
    s.allPlayers.append(.init(championName: "Vi", team: .chaos, summonerName: "Also", position: "JUNGLE"))
    #expect(tracker.update(s) == nil)
}

@Test func noLaneHintForStaleUnrelatedOrLateActivity() {
    var tracker = JunglerTracker()
    let herald = GameEvent(id: 1, name: "HeraldKill", time: 610, killer: "Jungler")
    var s = snapshot(herald, now: 611)
    #expect(tracker.update(s)?.laneEvent == nil)
    s.allPlayers[0].position = "MIDDLE"
    s.gameData?.gameTime = 640
    #expect(tracker.update(s)?.laneEvent == nil)
    s.events[0].time = 639
    #expect(tracker.update(s)?.laneEvent == 639)
    s.events[0].time = 865
    s.gameData?.gameTime = 866
    #expect(tracker.update(s)?.laneEvent == nil)
}

@Test func historicalJungleActivityIsTimedAndNeverWarnsAfterRespawn() throws {
    var tracker = JunglerTracker()
    var game = snapshot(.init(id: 1, name: "DragonKill", time: 361, killer: "Jungler"), now: 501)
    #expect(tracker.update(game) == nil)
    let report = tracker.update(game, includeHistory: true)
    let line = try #require(report)
    #expect(line.state == .seen(.dragon, .older))
    #expect(line.detail == "6:01 · 140s ago" && line.laneEvent == nil)
    game.events.append(.init(id: 2, name: "ChampionKill", time: 473, killer: "Me", victim: "Jungler"))
    #expect(tracker.update(game, includeHistory: true) == nil)
    game.events.reverse()
    #expect(tracker.update(game, includeHistory: true) == nil)
}
