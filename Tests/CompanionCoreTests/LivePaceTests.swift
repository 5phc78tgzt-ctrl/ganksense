import Testing
@testable import CompanionCore

private func snapshotForPace() throws -> LiveGameSnapshot {
    try decodeSnapshot(json: """
    {"gameData":{"mapNumber":11,"gameMode":"CLASSIC","gameTime":750},
      "activePlayer":{"riotId":"local#1","currentGold":508},
      "allPlayers":[{"championName":"Jinx","riotId":"local#1","position":"BOTTOM","team":"ORDER",
        "scores":{"creepScore":88,"wardScore":5.6},"items":[{"itemID":1,"count":1}]},
        {"championName":"Ashe","riotId":"other#1","team":"CHAOS","position":"BOTTOM",
        "summonerSpells":{"summonerSpellOne":{"displayName":"Flash"},"summonerSpellTwo":{"displayName":"Heal"}}}]}
    """)
}

@Test func livePaceUsesGameSecondsAndSeparatesInventoryFromWallet() throws {
    let s = try snapshotForPace()
    let catalog = ItemCatalog(version: "test", items: [1: DDItem(id: 1, name: "Item", goldTotal: 3100)])
    let tier = TierPace(queue: 420, role: .adc, tier: "GOLD", cs: 8, gold: 400, cc: 0.1, vision: 0.6)
    let pace = try #require(LivePace.make(s, queue: 420, tier: tier, catalog: catalog, records: [], rates: [:]))
    #expect(pace.title.contains("Gold ADC"))
    #expect(pace.rows.map(\.target) == [100, 5000, 8])
    #expect(pace.rows.map(\.gap) == [-12, -1392, -3])
    #expect(pace.rows.map(\.inFive) == [140, 7000, 11])
    let unknown = try #require(LivePace.make(s, queue: 420, tier: tier, catalog: nil, records: [], rates: [:]))
    #expect(unknown.rows[1].gap == nil)
    #expect(unknown.rows[1].target == 5000)
    let other = try #require(LivePace.make(s, queue: 440, tier: tier, catalog: catalog, records: [], rates: [:]))
    #expect(other.rows.allSatisfy { $0.target == nil })
}

@Test func livePacePracticeAndPersonalCheckpointsAreNeverCalledARank() throws {
    var s = try snapshotForPace()
    let history = (1...5).map { _ in
        var record = sampleRecord()
        record.queueID = 420
        record.role = .adc
        record.checkpoints = [10: FarmCheckpoint(cs: 65, gold: 3700), 15: FarmCheckpoint(cs: 105, gold: 5200)]
        return record
    }
    let own = try #require(LivePace.make(s, queue: 420, tier: nil, catalog: nil, records: history, rates: [:]))
    #expect(own.title == "Your ADC · 5 games")
    // Keep the live vision reading even without a historical vision target.
    #expect(own.rows.map(\.target) == [85, 4450, nil])
    #expect(own.rows.last?.current == 5)
    #expect(own.rows[0].inFive == nil)
    var rates = PracticeRates()
    rates.cs = 7
    let practice = try #require(LivePace.make(s, queue: 420, tier: nil, catalog: nil, records: history, rates: ["adc": rates]))
    #expect(practice.rows.map(\.target) == [88, 4450, nil])
    #expect(practice.mixed)
    #expect(practice.title.contains("Practice"))
    s.gameData?.mapNumber = 12
    #expect(LivePace.make(s, queue: nil, tier: nil, catalog: nil, records: history, rates: [:]) == nil)
}

@Test func rosterDoesNotMakeUpScoresOrCastTimes() throws {
    let s = try snapshotForPace()
    let row = MatchRow(try #require(s.enemies.first))
    #expect(row.champion == "Ashe" && row.role == "ADC")
    #expect(row.spells == "Flash · Heal")
    #expect(row.cs == nil && row.level == nil && row.kda == nil)
}

@Test func plannedPurchaseIgnoresUnknownIDsAndRechecksInventory() throws {
    let engine = try bundledEngine()
    var snapshot = try loadSnapshot("allgamedata_midgame")
    let alternatives = engine.ranked(snapshot: snapshot, base: nil)
    let chosen = try #require(alternatives.dropFirst().first)
    let queue = [-1, chosen.item.id]
    let next = try #require(engine.suggest(snapshot: snapshot, base: nil, previous: nil, queue: queue))
    #expect(next.next.id == chosen.item.id)
    #expect(next.reasons == ["your queue"])
    let me = try #require(snapshot.allPlayers.firstIndex(where: { $0 == snapshot.me }))
    snapshot.allPlayers[me].items.append(PlayerItem(itemID: chosen.item.id, slot: 4))
    #expect(engine.suggest(snapshot: snapshot, base: nil, previous: next, queue: queue)?.next.id != chosen.item.id)
}

@Test func localActivePickIsAvailableBeforeTheClientCopiesItToThePlayer() throws {
    let json = #"""
    {"localPlayerCellId":4,"myTeam":[{"cellId":4,"championId":-1,"assignedPosition":"MIDDLE","championPickIntent":1}],
     "actions":[[{"type":"ban","actorCellId":1,"championId":34,"completed":true}],
                [{"type":"pick","actorCellId":5,"championId":11,"isInProgress":true},
                 {"type":"pick","actorCellId":4,"championId":103,"isInProgress":true}]],
     "theirTeam":[{"cellId":7,"championId":238,"assignedPosition":"MIDDLE"},{"cellId":8,"championId":0}]}
    """#
    let selection = try #require(LCUClient.decodeChampSelect(payload(json)))
    #expect(selection.championKey == 103)
    #expect(selection.step == .pick)
    #expect(selection.revealedEnemies == [238] && selection.enemyLaner == 238)
    let (_, champions) = try #require(Coordinator.bundledCatalogs())
    let picks = DraftExample.examples(info: selection, catalog: champions, bans: false)
    #expect(!picks.isEmpty && !picks.contains { $0.id == 103 })
    let threats = DraftExample.examples(info: selection, catalog: champions, bans: true)
    #expect(!threats.isEmpty && !threats.contains { $0.id == 238 })
}

@Test func contextualReviewUsesOneLaneOpponentAndRealRunes() throws {
    var game = try snapshotForPace()
    game.allPlayers[1].runes = Runes(keystone: RuneRef(displayName: "Lethal Tempo"))
    func tip(_ lead: GoldLead?) -> CoachingTip? {
        CoachingTip.select(game, lead: lead, pace: nil, threat: nil, matchup: nil, spike: nil, suggestion: nil)
    }
    #expect(tip(nil)?.title.contains("Lethal Tempo") == true)
    #expect(tip(GoldLead(team: 0, lane: -900, roles: []))?.title == "Ashe leads by 900g")
    game.allPlayers.append(game.allPlayers[1])
    #expect(tip(nil) == nil)
    #expect(OverlayMoment.tab.modules(.everything).contains(.spells))
    #expect(OverlayMoment.dead.modules(.standard).contains(.coaching))
    #expect(!OverlayMoment.dead.modules(.minimal).contains(.coaching))
}

@Test func onlineStatusCountsCacheAndRequestsSeparately() async {
    let state = ProviderActivity()
    await state.cached()
    #expect(await state.summary == "0 requests · 1 cache hit")
    await state.started()
    await state.record(success: false, status: 403)
    #expect(await state.summary.contains("HTTP 403"))
    await state.started()
    await state.record(success: true)
    await state.invalid()
    #expect(await state.summary == "2 requests · 1 cache hit · 1 unusable reply")
}
