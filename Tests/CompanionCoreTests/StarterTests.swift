import Testing
@testable import CompanionCore

@Suite struct StarterTests {
    private static let riftOnly: Set<String> = [
        "World Atlas", "Scorchclaw Pup", "Gustwalker Hatchling", "Mosstomper Seedling", "Guardian Angel", "Hubris",
    ]

    @Test(arguments: [
        ("LeeSin", "JUNGLE", "Scorchclaw Pup"), ("Amumu", "JUNGLE", "Mosstomper Seedling"),
        ("Khazix", "JUNGLE", "Gustwalker Hatchling"), ("Leona", "UTILITY", "World Atlas"),
        ("Lux", "UTILITY", "World Atlas"), ("Nami", "UTILITY", "World Atlas"), ("Nami", "MIDDLE", "Doran's Ring"),
        ("Jinx", "BOTTOM", "Doran's Blade"), ("Amumu", "TOP", "Doran's Shield"),
    ])
    func starterFollowsTheRole(id: String, position: String, expected: String) throws {
        let champions = try starterChampions()
        let engine = CounterBuildEngine(catalog: try starterCatalog(), champions: champions)
        let champion = try #require(champions.champion(id: id))
        #expect(suggestion(champion, position: position, engine: engine)?.next.name == expected)
    }

    @Test func aramOnlySuggestsWhatItsShopSells() throws {
        let champions = try starterChampions()
        let engine = CounterBuildEngine(catalog: try starterCatalog(notInAram: Self.riftOnly), champions: champions)
        for champion in champions.champions {
            let start = try #require(suggestion(champion, map: 12, gold: 1400, engine: engine))
            #expect(start.next.name.hasPrefix("Guardian's "), "\(champion.name): \(start.next.name)")
            let later = try #require(suggestion(champion, map: 12, time: 600, gold: 3000, engine: engine))
            #expect(!Self.riftOnly.contains(later.next.name) && !Self.riftOnly.contains(later.then?.name ?? ""))
        }
    }

    @Test func aCatalogWithoutAramDataFiltersNothing() throws {
        let catalog = try starterCatalog()
        #expect(catalog.abyssShopItems.count == catalog.shopItems.count)
        #expect(!catalog.shopItems.isEmpty)
    }
}
