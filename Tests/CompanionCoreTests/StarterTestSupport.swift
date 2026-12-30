// foundation only, never testing: see coordinatortestsupport.swift.
import Foundation
@testable import CompanionCore

/// the bundled 16.23 items were saved with map 11 only; `soldInAram` adds the howling abyss flag to all but those named.
func starterCatalog(notInAram: Set<String>? = nil) throws -> ItemCatalog {
    let bundled = try ItemCatalog.decode(loadFixtureData("item_sr"), version: "t")
    guard let notInAram else { return bundled }
    return ItemCatalog(version: "t", items: bundled.items.mapValues { i in
        DDItem(id: i.id, name: i.name, from: i.from, into: i.into, goldTotal: i.goldTotal, purchasable: i.purchasable,
               tags: i.tags, onSummonersRift: i.onSummonersRift, onHowlingAbyss: !notInAram.contains(i.name),
               stats: i.stats, depth: i.depth, inStore: i.inStore, requiredChampion: i.requiredChampion)
    })
}

func starterChampions() throws -> ChampionCatalog {
    try ChampionCatalog.decode(loadFixtureData("champion_all"), version: "t")
}

/// what the engine suggests with this much on the clock and an empty inventory.
func suggestion(_ champion: DDChampion, position: String = "", map: Int = 11, time: Double = 20, gold: Double = 500,
                engine: CounterBuildEngine) -> BuildSuggestion? {
    let snapshot = LiveGameSnapshot(
        activePlayer: ActivePlayer(summonerName: "Me", currentGold: gold),
        allPlayers: [
            Player(championName: champion.name, team: .order, summonerName: "Me", position: position),
            Player(championName: "Zed", team: .chaos, summonerName: "Enemy", position: "MIDDLE"),
        ],
        gameData: GameData(gameMode: map == 12 ? "ARAM" : "CLASSIC", gameTime: time, mapNumber: map))
    return engine.suggest(snapshot: snapshot, base: nil, previous: nil)
}
