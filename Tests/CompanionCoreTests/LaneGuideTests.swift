import Foundation
import Testing
@testable import CompanionCore

private func laneGame() throws -> LiveGameSnapshot {
    try decodeSnapshot(json: """
        {"gameData":{"mapNumber":11,"gameMode":"CLASSIC","gameTime":410},
         "activePlayer":{"riotId":"local#1","championStats":{"maxHealth":1000,"currentHealth":910}},
         "allPlayers":[{"riotId":"local#1","team":"ORDER","position":"UTILITY","level":7,"items":[{"itemID":3157,"slot":2}]},
                       {"riotId":"enemy#2","team":"CHAOS","position":"UTILITY","level":6},
                       {"riotId":"jg#3","team":"CHAOS","position":"JUNGLE","championName":"Vi"}]}
        """)
}

@Test func lanePressureUsesHealthLevelAndManualDanger() throws {
    var game = try laneGame()
    var notes = LaneNotebook()
    func guide() throws -> LaneGuide {
        let result = notes.guide(game, lead: nil, jungler: nil, objective: "Dragon", support: true)
        return try #require(result)
    }
    let initial = try guide()
    #expect(initial.stance == "Play balanced")
    #expect(initial.wards.first?.contains("Dragon") == true)
    notes.mark(.bot, now: 410)
    let danger = try guide()
    #expect(danger.caution && danger.wards.first?.contains("tri-brush") == true)
    game.gameData?.gameTime = 421
    let past = try guide()
    #expect(!past.caution && past.notes.first?.contains("11s") == true)
    game.activePlayer?.championStats?.currentHealth = 220
    let low = try guide()
    #expect(low.caution && low.notes.first?.contains("Slot 3") == true)
    game.allPlayers[0].isDead = true
    let dead = try guide()
    #expect(dead.stance == "Reset" && !dead.notes.contains(where: { $0.contains("Zhonya") }))
    game.allPlayers[0].isDead = false
    game.allPlayers[0].items = []
    let sold = try guide()
    #expect(!sold.notes.contains(where: { $0.contains("Zhonya") }))
    game.gameData?.mapNumber = 12
    #expect(notes.guide(game, lead: nil, jungler: nil, objective: nil, support: true) == nil)
}

@Test func manualPingsRequireAnExplicitMarkAndExpire() throws {
    var game = try laneGame()
    var notes = LaneNotebook()
    func lines(_ t: Double) -> [String] {
        game.gameData?.gameTime = t
        return notes.guide(game, lead: nil, jungler: nil, objective: nil, support: false)?.notes ?? []
    }
    #expect(lines(410).isEmpty)
    notes.mark(.missing, now: 410)
    notes.mark(.ward, now: 410)
    #expect(lines(414).count == 2)
    #expect(lines(415).first?.contains("Ping missing") == true)
    #expect(lines(417).count == 1)
    notes.mark(.missing, now: 418)
    #expect(lines(419).isEmpty)
    notes.mark(.missing, now: 420)
    #expect(lines(450).isEmpty)
    notes.mark(.bot, now: 450)
    #expect(lines(440).isEmpty)
}

@Test func clickOnlyPinsOnFreshDownAndSettingsRememberEachChoice() throws {
    var click = CardClick()
    #expect(click.sample(pressed: true, over: .nextBuy) == nil)
    #expect(click.sample(pressed: false, over: nil) == nil)
    #expect(click.sample(pressed: true, over: nil) == nil)
    #expect(click.sample(pressed: true, over: .jungler) == nil)
    #expect(click.sample(pressed: false, over: .jungler) == nil)
    #expect(click.sample(pressed: true, over: .jungler) == .jungler)
    #expect(click.sample(pressed: true, over: .jungler) == nil)
    var s = Settings()
    #expect(s.persistentCards == [.jungler, .nextBuy])
    s.persistentCards = [.goal, .shopping]
    let copy = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(s))
    #expect(copy.persistentCards == [.goal, .shopping] && copy.pinGoal)
    #expect(copy.clickToPin && !copy.laneShortcuts)
}

@Test func junglerUsesOnlyParticipatingEventsAndGameClock() throws {
    var game = try laneGame()
    var tracker = JunglerTracker()
    game.events = [.init(id: 1, name: "DragonKill", time: 409, killer: "jg#3")]
    let observation = tracker.update(game)
    let line = try #require(observation)
    #expect(line.detail == "6:49 · 1s ago" && line.laneEvent == 409)
    game.gameData?.gameTime = 510
    #expect(tracker.update(game) == nil)
}

@Test func fourMinutePickupCanStartWhenTabHasNoOtherTimers() throws {
    var game = try laneGame()
    var timers = BuffTimers()
    let s = try JSONDecoder().decode(Settings.self, from: Data(#"{"pickupSeconds":60}"#.utf8))
    #expect(s.pickupSeconds == 240)
    #expect(!timers.readings(game, settings: s).contains(where: { $0.pickup }))
    timers.mark(.blue, .dropped, at: 410)
    #expect(timers.readings(game, settings: s).first?.clock == "4:00")
    game.gameData?.gameTime = 649
    #expect(timers.readings(game, settings: s).first?.clock == "0:01")
    game.gameData?.gameTime = 650
    #expect(!timers.readings(game, settings: s).contains(where: { $0.pickup }))
    var manual = s
    manual.pickupSeconds = 60
    let saved = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(manual))
    #expect(saved.pickupSeconds == 60)
}

@Test func supportNamesOnlyLivingChampionsAndPrioritizesPeelUnderPressure() throws {
    var game = try laneGame()
    var marks = LaneNotebook()
    game.allPlayers.append(Player(championName: "Jinx", team: .order, summonerName: "Partner", position: "BOTTOM"))
    game.allPlayers.append(Player(championName: "Ashe", team: .chaos, summonerName: "Opponent", position: "BOTTOM"))
    func focus() -> String {
        marks.guide(game, lead: nil, jungler: nil, objective: nil, support: true)?.focus ?? ""
    }
    #expect(focus().contains("Ashe") && focus().contains("Jinx"))
    marks.mark(.missing, now: 410)
    #expect(focus().contains("Peel for Jinx"))
    game.allPlayers[3].isDead = true
    #expect(!focus().contains("Jinx"))
    game.allPlayers[0].position = "TOP"
    #expect(focus().contains("wave"))
}

@Test func allFiveRolesHaveDistinctReadingsAndRespectMissingMetrics() throws {
    var game = try laneGame()
    var marks = LaneNotebook()
    func info(_ role: String) -> LaneGuide? {
        game.allPlayers[0].position = role
        game.allPlayers[1].position = role
        return marks.guide(game, lead: nil, jungler: nil, objective: nil, support: true)
    }
    #expect(info("UTILITY")?.roleLine == "Support")
    #expect(info("TOP")?.roleLine?.contains("CS") == false)
    game.allPlayers[0].hasCreepScore = true
    game.allPlayers[1].hasCreepScore = true
    game.allPlayers[0].scores.creepScore = 50
    game.allPlayers[1].scores.creepScore = 56
    game.allPlayers[0].hasWardScore = true
    game.allPlayers[0].scores.wardScore = 9.9
    #expect(info("TOP")?.roleLine?.contains("-6 CS") == true)
    #expect(info("BOTTOM")?.roleLine?.hasPrefix("Bot") == true)
    #expect(info("UTILITY")?.roleLine?.contains("Vision 9") == true)
    #expect(info("MIDDLE")?.wards.first?.contains("River") == true)
    game.events = [.init(id: 5, name: "DragonKill", time: 409, killer: "local#1")]
    #expect(info("JUNGLE")?.roleLine?.contains("Epic events 1") == true)
    #expect(info("")?.roleLine == nil)
}

@Test func jungleRowRemainsWithoutSightingsAndMarksHaveADeadline() throws {
    var game = try laneGame()
    var notes = LaneNotebook()
    let unknown = try #require(notes.indicator(game, event: nil))
    #expect(unknown.state == .noReport && unknown.champion == "Vi" && unknown.laneEvent == nil)
    notes.mark(.bot, now: 410)
    game.gameData?.gameTime = 415
    let line = try #require(notes.indicator(game, event: nil))
    #expect(line.state == .marked("Bot") && line.detail == "6:50 · 5s ago")
    #expect(notes.indicator(game, event: .init(champion: "Vi", state: .dead(seconds: 5)))?.isDead == true)
    var event = JunglerStatus(champion: "Vi", state: .seen(.dragon, .justNow))
    event.eventTime = 414
    #expect(notes.indicator(game, event: event) == event)
    game.gameData?.gameTime = 500
    #expect(notes.indicator(game, event: nil)?.state == .noReport)
    game.gameData?.mapNumber = 12
    #expect(notes.indicator(game, event: nil) == nil)
}

@Test func supportPinkAdviceAccountsForBudgetInventoryAndObjectiveTiming() throws {
    var game = try laneGame()
    var notebook = LaneNotebook()
    func guide(_ seconds: Int = 75, price: Int? = 80, finish: Bool = false) throws -> LaneGuide {
        let result = notebook.guide(game, lead: nil, jungler: nil, objective: "Baron", support: true,
                                    objectiveSeconds: seconds, wardCost: price, prioritizeItem: finish)
        return try #require(result)
    }
    game.activePlayer?.currentGold = 79
    #expect(try guide().controlWard?.contains("Save 80g") == true)
    game.activePlayer?.currentGold = 80
    #expect(try guide().controlWard?.contains("80g spare") == true)
    #expect(try guide().wards.first?.contains("Reset") == true)
    #expect(try guide(42).wards.last?.contains("upper river") == true)
    #expect(try guide(18).wards.last?.contains("over wall") == true)
    #expect(try guide(price: nil).controlWard?.contains("Check") == true)
    #expect(try guide(finish: true).controlWard?.contains("Finish") == true)
    game.allPlayers[0].items = (0..<6).map { PlayerItem(itemID: 1001, slot: $0) }
    #expect(try guide().controlWard?.contains("slot") == true)
    game.allPlayers[0].items.append(PlayerItem(itemID: 2055, slot: 7))
    #expect(try guide().controlWard?.contains("Baron pit") == true)
    notebook.mark(.missing, now: 410)
    #expect(try guide().controlWard?.contains("Hold") == true)
    game.allPlayers[0].position = "BOTTOM"
    #expect(try guide().controlWard == nil)
}

@Test func jungleSideCueRequiresRecentLocationEvidence() {
    var status = JunglerStatus(champion: "Vi", state: .seen(.dragon, .justNow))
    #expect(status.mapCue == nil)
    status.ageSeconds = 3
    #expect(status.mapCue?.contains("Bot side") == true)
    status.state = .seen(.top, .justNow)
    #expect(status.mapCue == nil)
    status.state = .marked("Mid")
    #expect(status.mapCue?.contains("your mark") == true)
    status.state = .seen(.baron, .underMinute)
    #expect(status.mapCue?.contains("Top side") == true)
    status.ageSeconds = 90
    #expect(status.mapCue == nil)
}

@Test func stanceIgnoresSmallSwingsAndLateLaneGaps() throws {
    var game = try laneGame()
    var marks = LaneNotebook()
    func read(_ t: Double, _ health: Double) -> String? {
        game.gameData?.gameTime = t
        game.activePlayer?.championStats?.currentHealth = health
        return marks.guide(game,lead:nil,jungler:nil,objective:nil,support:true)?.stance
    }
    #expect(read(410,900) == "Play balanced")
    #expect(read(420,900) == "Look for pressure")
    #expect(read(426,700) == "Look for pressure")
    #expect(read(427,360) == "Play safe")
    #expect(read(434,450) == "Play safe")
    #expect(read(440,500) == "Play balanced")
    game.allPlayers[1].level = 10
    #expect(read(845,900) == "Play balanced")
}

@Test func hidingRoleFocusDuringDeathDoesNotEnlargeTheHud() throws {
    var game = try laneGame()
    var notes = LaneNotebook()
    let alive = notes.guide(game, lead: nil, jungler: nil, objective: nil, support: true)
    game.allPlayers[0].isDead = true
    let dead = notes.guide(game, lead: nil, jungler: nil, objective: nil, support: true)
    #expect(alive?.focus != nil && dead?.focus == nil)
    #expect(alive?.overlayHeight == dead?.overlayHeight)
}
