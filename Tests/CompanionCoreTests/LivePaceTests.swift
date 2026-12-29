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
