import Testing
@testable import CompanionCore

private func jinx(_ engine: CounterBuildEngine, slots: [Int: String]) throws -> LiveGameSnapshot {
    let items = try slots.map { slot, name in
        PlayerItem(itemID: try #require(engine.catalog.item(named: name)).id, slot: slot)
    }
    return LiveGameSnapshot(
        activePlayer: ActivePlayer(summonerName: "Me", currentGold: 3000),
        allPlayers: [
            Player(championName: "Jinx", team: .order, items: items, summonerName: "Me", position: "BOTTOM"),
            Player(championName: "Zed", team: .chaos, summonerName: "Enemy", position: "MIDDLE"),
        ],
        gameData: GameData(gameMode: "CLASSIC", gameTime: 2100, mapNumber: 11))
}

private let build = [0: "Infinity Edge", 1: "Phantom Dancer", 2: "Lord Dominik's Regards", 3: "Bloodthirster",
                     4: "Yun Tal Wildarrows"]

@Suite struct FullInventoryTests {
    @Test func fiveItemsAndBootsFillTheInventory() throws {
        let engine = try bundledEngine()
        var slots = build
        slots[5] = "Berserker's Greaves"
        #expect(engine.suggest(snapshot: try jinx(engine, slots: slots), base: nil, previous: nil) == nil)
    }

    @Test func bootsOutsideTheItemSlotsLeaveRoomForASixthItem() throws {
        let engine = try bundledEngine()
        var slots = build
        slots[8] = "Berserker's Greaves"
        #expect(engine.suggest(snapshot: try jinx(engine, slots: slots), base: nil, previous: nil) != nil)
    }

    @Test func startersAndComponentsStillGetReplaced() throws {
        let engine = try bundledEngine()
        var slots = build
        slots[4] = "Doran's Blade"
        slots[5] = "Berserker's Greaves"
        #expect(engine.suggest(snapshot: try jinx(engine, slots: slots), base: nil, previous: nil) != nil)
    }
}
