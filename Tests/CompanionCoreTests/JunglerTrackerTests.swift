import Foundation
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

@Test func latestFightDoesNotRelocateTheJunglerOrRefreshAnObjective() throws {
    let dragon = GameEvent(id: 1, name: "DragonKill", time: 355, killer: "Adc", assisters: ["Jungler"])
    let kill = GameEvent(id: 2, name: "ChampionKill", time: 399, killer: "Jungler", victim: "Me")
    var game = snapshot(kill, now: 400)
    for events in [[kill, dragon], [dragon, kill]] {
        var tracker = JunglerTracker()
        game.events = events
        let reading = tracker.update(game, includeHistory: true)
        let status = try #require(reading)
        #expect(status.eventTime == 399 && status.locationTime == 355)
        #expect(status.mapCue?.contains("Dragon · 45s ago") == true)
        #expect(!status.headline.contains("bot"))
        var partial = game
        partial.events = [kill]
        partial.gameData?.gameTime = 444
        #expect(tracker.update(partial, includeHistory: true)?.mapCue?.contains("89s ago") == true)
        partial.gameData?.gameTime = 445
        #expect(tracker.update(partial, includeHistory: true)?.mapCue == nil)
    }
}

@Test func newestMapEvidenceWinsIndependentlyOfActivity() throws {
    var tracker = JunglerTracker()
    var notebook = LaneNotebook()
    var game = snapshot(.init(id: 1, name: "DragonKill", time: 360, killer: "Jungler"), now: 400)
    game.events.append(.init(id: 3, name: "ChampionKill", time: 399, killer: "Jungler", victim: "Me"))
    notebook.mark(.top, now: 390)
    let activity = tracker.update(game, includeHistory: true)
    _ = notebook.guide(game, lead: nil, jungler: activity, objective: nil, support: false)
    let marked = try #require(notebook.indicator(game, event: activity))
    #expect(marked.locationTime == 390 && marked.eventTime == 399)
    #expect(marked.mapCue?.contains("Top · your mark · 10s ago") == true)
    game.events.append(.init(id: 2, name: "HeraldKill", time: 395, killer: "Jungler"))
    let newer = tracker.update(game, includeHistory: true)
    #expect(notebook.indicator(game, event: newer)?.locationTime == 395)
    game.allPlayers[2].isDead = true
    #expect(tracker.update(game, includeHistory: true)?.isDead == true)
    notebook.clearSightings(through: tracker.lastDeath)
    game.allPlayers[2].isDead = false
    for now in [398.0, 420] {
        game.gameData?.gameTime = now
        let absent = tracker.update(game, includeHistory: true)
        #expect(absent == nil)
        #expect(notebook.indicator(game, event: absent)?.state == .noReport)
    }
    game.events.append(.init(id: 4, name: "DragonKill", time: 415, killer: "Jungler"))
    #expect(tracker.update(game, includeHistory: true)?.locationTime == 415)
}

@Test func missingEventsDoNotReplayAlertsAndFutureEventsStayHidden() {
    var tracker = JunglerTracker()
    var game = snapshot(.init(id: 1, name: "DragonKill", time: 409, killer: "Jungler"), now: 410)
    #expect(tracker.update(game, includeHistory: true)?.laneEvent == 409)
    game.events = []
    game.gameData?.gameTime = 411
    let cached = tracker.update(game, includeHistory: true)
    #expect(cached?.ageSeconds == 2 && cached?.laneEvent == nil)
    game.gameData?.gameTime = 408
    #expect(tracker.update(game, includeHistory: true) == nil)
    game.allPlayers[2].championName = "Vi"
    game.gameData?.gameTime = 412
    #expect(tracker.update(game, includeHistory: true) == nil)
}

@Test func localizedSmiteCanIdentifyOneUnknownRoleButNeverOverridesAssignments() throws {
    let json = #"{"championName":"Vi","team":"CHAOS","summonerName":"Jungler","position":"","summonerSpells":{"summonerSpellTwo":{"displayName":"Zerschmettern","rawDisplayName":"GeneratedTip_SummonerSpell_SummonerSmite_DisplayName"}}}"#
    var game = snapshot(.init(id: 1, name: "HeraldKill", time: 399, killer: "Jungler"), now: 400)
    game.allPlayers[2] = try JSONDecoder().decode(Player.self, from: Data(json.utf8))
    #expect(JunglerTracker.enemyJungler(in: game)?.championName == "Vi")
    #expect(game.allPlayers[2].summonerSpellNames == ["Zerschmettern"])
    game.allPlayers[1].position = nil
    game.allPlayers[1].summonerSpellNames = ["Smite"]
    #expect(JunglerTracker.enemyJungler(in: game) == nil)
    game.allPlayers[1].position = " JUNGLE "
    #expect(JunglerTracker.enemyJungler(in: game)?.championName == "Jinx")
    game.allPlayers[1].position = "BOTTOM"
    game.allPlayers[2].position = "TOP"
    #expect(JunglerTracker.enemyJungler(in: game) == nil)
}
