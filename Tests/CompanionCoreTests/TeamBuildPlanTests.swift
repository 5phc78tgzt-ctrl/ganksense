import Testing
@testable import CompanionCore

private let adviceCatalog = ItemCatalog(version: "test", items: [
    3157: DDItem(id: 3157, name: "Zhonya's Hourglass"),
    3190: DDItem(id: 3190, name: "Locket of the Iron Solari"),
    3033: DDItem(id: 3033, name: "Mortal Reminder"),
    3111: DDItem(id: 3111, name: "Mercury's Treads", tags: ["Tenacity", "Boots"]),
    3000: DDItem(id: 3000, name: "MR item", stats: ["FlatSpellBlockMod": 55])
])

@Test func itemExplanationMatchesKnownThreatAndPreservesQueue() {
    let c = ItemClassifier(catalog: adviceCatalog)
    let p = ThreatProfile(adShare: 0.2, healing: 0.75, heavyCC: true, reasons: [.antiHeal: ["Soraka healing"]])
    func explanation(_ id: Int, covered: Bool = false) -> String {
        TeamBuildPlan.explain(adviceCatalog.item(id)!, classifier: c, enemy: p,
                              owned: [], covered: covered, reasons: ["your queue"])
    }
    #expect(explanation(3033).contains("Soraka"))
    #expect(explanation(3033, covered: true).contains("already equipped"))
    #expect(explanation(3111).contains("reducible CC"))
    #expect(explanation(3000).contains("MR"))
}

@Test func teamPlanCountsCarriersWithoutClaimingReadinessOrStacking() throws {
    let engine = CounterBuildEngine(catalog: adviceCatalog, champions: ChampionCatalog(version: "test", champions: []))
    let enemy = ThreatProfile(adShare: 0.8, healing: 0.9, armorStack: 1.5, heavyCC: true)
    var game = LiveGameSnapshot(activePlayer: ActivePlayer(summonerName: "Local"),
        allPlayers: [Player(championName: "Nami", team: .order, summonerName: "Local"),
                     Player(championName: "Zed", team: .chaos, items: [PlayerItem(itemID: 3157)], summonerSpellNames: ["Barrier"])],
        gameData: GameData(gameMode: "CLASSIC", gameTime: 700, mapNumber: 11))
    func plan() -> TeamBuildPlan? { TeamBuildPlan(snapshot: game, enemy: enemy, suggestion: nil, engine: engine) }
    #expect(plan()?.priorities.first?.contains("Check anti-heal") == true)
    for name in ["Jinx", "Vi", "Malphite", "Veigar"] {
        game.allPlayers.append(Player(championName: name, team: .order, summonerName: name))
    }
    let missing = try #require(plan())
    #expect(missing.priorities.first?.contains("missing") == true)
    #expect(missing.equipment.first == "Zed · Zhonya’s · Barrier")
    #expect(missing.theirMix.contains("Heavy CC") && missing.theirMix.contains("80% AD"))
    game.allPlayers[2].items = [PlayerItem(itemID: 3033)]
    #expect(plan()?.priorities.first?.contains("Jinx") == true)
    game.allPlayers[2].isDead = true
    #expect(plan()?.priorities.contains(where: { $0.contains("dead") }) == true)
    game.allPlayers[1].isDead = true
    #expect(plan()?.equipment.isEmpty == true)
    game.activePlayer = nil
    #expect(plan() == nil)
}

@Test func lowHealthListsOnlyEquippedActiveToolsAndSpells() {
    var me = Player(championName: "Janna", items: [PlayerItem(itemID: 3190, slot: 1)],
                    summonerSpellNames: ["Heal", "Flash"])
    let text = DefensiveTools.lowHealth(me)
    #expect(text?.contains("Locket · Slot 2") == true && text?.contains("Heal") == true)
    me.items = [PlayerItem(itemID: 3026)]
    me.summonerSpellNames = ["Flash"]
    #expect(DefensiveTools.lowHealth(me) == nil)
    #expect(DefensiveTools.equipment(me) == "Guardian Angel")
    me.items = [PlayerItem(itemID: 3140, slot: 4)]
    #expect(DefensiveTools.lowHealth(me)?.contains("QSS") == true)
}
