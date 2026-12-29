import Foundation
import Testing
@testable import CompanionCore

@Suite struct TFTCatalogTests {
    @Test func packagedRosterAndRecipesAreConsistent() throws {
        let catalog = try #require(TFTCatalog.bundled)
        #expect(catalog.version.contains("19.2"))
        #expect(catalog.units.count == 94)
        #expect(Set(catalog.units.map(\.id)).count == catalog.units.count)
        #expect(catalog.units.filter { $0.name.hasPrefix("Akali") }.count == 2)
        #expect(catalog.units.allSatisfy { !$0.traits.isEmpty && (1...7).contains($0.cost) })
        #expect(catalog.units.first { $0.name == "Ahri" }?.traits == ["K/DA", "Choreographer"])
        #expect(catalog.augments.count == 340)
        #expect(catalog.augments.first { $0.name == "Clear Mind" }?.detail == "Keywords · XP")
        #expect(Set(catalog.augments.map(\.id)).count == catalog.augments.count)
        #expect(catalog.items.count == 39)
        for item in catalog.items {
            let pair = item.components
            try #require(pair.count == 2)
            #expect(TFTRecipeBook.recipe(pair[0], pair[1])?.name == item.name)
        }
    }

    /// Compact synthetic feed. It deliberately contains a revival, an older set, extra rows,
    /// a non-playable unit and a recipe whose ingredients disagree with the bundled snapshot.
    private func fixture(count: Int = 44, number: Int = 20, duplicate: Bool = false,
                         conflicting: Bool = false) -> String {
        let units = (0..<count).map {
            #"{"apiName":"unit\#($0)","name":"Unit \#($0)","traits":["Duelist"],"cost":3,"role":"Tank"}"#
        }.joined(separator: ",")
        let components = TFTComponent.standard.map {
            #"{"apiName":"\#($0.rawValue)","name":"\#($0.name)"}"#
        }
        let recipes = TFTRecipeBook.standard.enumerated().map { index, recipe in
            #"{"apiName":"recipe\#(index)","name":"New \#(index)","composition":["\#(recipe.first.rawValue)","\#(recipe.second.rawValue)"]}"#
        }
        let augments = (0..<22).map {
            #"{"apiName":"aug\#($0)","name":"Aug \#($0)","desc":"<i>Gain</i> @Gold@ gold."}"#
        }
        let names = TFTComponent.standard.map { #""\#($0.rawValue)""# }
        let recipeIDs = recipes.indices.map { #""recipe\#($0)""# }
        let itemIDs = (names + recipeIDs + [#""other""#]).joined(separator: ",")
        let augmentIDs = augments.indices.map { #""aug\#($0)""# }.joined(separator: ",")
        let entries = (components + recipes + augments).joined(separator: ",")
        let other = conflicting ? #",{"apiName":"other","name":"Alternate","composition":["Sword","Sword"]}"# : ""
        let extra = duplicate ? #",{"apiName":"recipe0","name":"Duplicate"}"# : ""
        return #"""
        {"setData":[
          {"number":17},
          {"number":\#(number),"mutator":"TFTSet\#(number)","traits":[{"name":"Duelist"}],
           "champions":[\#(units),{"apiName":"krug","name":"Krug","cost":1,"traits":[]}],
           "items":[\#(itemIDs)],"augments":[\#(augmentIDs)]},
          {"number":\#(number),"mutator":"TFTSetRevival"}],
         "items":[\#(entries),{"apiName":"old","name":"From another set"}\#(other)\#(extra)]}
        """#
    }

    @Test func itemArtFollowsCatalogNamesAcrossPatches() throws {
        let json = fixture().replacingOccurrences(of: #""name":"New 0""#,
            with: #""name":"New 0","icon":"ASSETS/Maps/TFT/new_item.tex""#)
        let catalog = try TFTCatalog.decode(payload(json))
        #expect(catalog.itemArtwork.count == 1)
        #expect(catalog.itemArtwork["new0"]?.lastPathComponent == "new_item.png")
        #expect(catalog.itemArtwork["deathblade"] == nil)
    }

    @Test func freshRosterAndRecipesStayWithinOneSet() throws {
        let catalog = try TFTCatalog.decode(payload(fixture()), modified: "Tue, 29 Dec 2026 10:00:00 GMT")
        #expect(catalog.version == "Set 20 · CommunityDragon · 2026-12-29")
        #expect(catalog.units.count == 44)
        #expect(catalog.units.first?.role == "Tank")
        #expect(catalog.traits == ["Duelist"])
        #expect(catalog.augments.count == 22)
        #expect(catalog.augments.first?.detail == "Gain … gold.")
        #expect(catalog.items.count == 36)
        #expect(catalog.items.first { $0.components == [.sword, .sword] }?.name == "New 0")
        #expect(!catalog.items.contains { $0.name == "Deathblade" })
    }

    @Test func discardAmbiguousPairingsAndUnrecognizedParts() throws {
        let catalog = try TFTCatalog.decode(payload(fixture(conflicting: true)))
        #expect(catalog.items.count == 35)
        #expect(!catalog.items.contains { $0.components == [.sword, .sword] })
        let item = TFTCatalog.Item(id: "test", name: "test", ingredients: ["Chain Vest", "missing"])
        #expect(item.components.isEmpty)
    }

    @Test func offlineRefreshAndRelaunchKeepOnlyTheLastGoodCatalog() throws {
        let store = makeTempStore()
        let next = try TFTCatalog.decode(payload(fixture()))
        var cache = TFTCatalogCache(directory: store.directory)
        #expect(cache.catalog == TFTCatalog.bundled)
        let initialFailure = cache.update(nil)
        #expect(!initialFailure)
        let success = cache.update(next)
        try #require(success)
        let date = cache.fetched
        #expect(!cache.saveFailed && !cache.restored)
        let offline = cache.update(nil)
        #expect(!offline)
        #expect(cache.catalog == next && cache.fetched == date)
        var reopened = TFTCatalogCache(directory: store.directory)
        #expect(reopened.restored && reopened.catalog == next)
        #expect(reopened.fetched == date)
        let invalid = reopened.update(TFTCatalog.bundled)
        #expect(!invalid)
        #expect(reopened.catalog == next)
        reopened.reset()
        #expect(reopened.catalog == TFTCatalog.bundled && reopened.fetched == nil)
        writeGarbage(store, file: "tft-catalog-v2.json")
        let corrupted = TFTCatalogCache(directory: store.directory)
        #expect(corrupted.catalog == TFTCatalog.bundled && !corrupted.restored)
    }

    @Test func staleMirrorsCannotDowngradeAReopenedCatalog() throws {
        let store = makeTempStore()
        let current = try TFTCatalog.decode(payload(fixture()), modified: "Tue, 29 Dec 2026 10:00:00 GMT")
        let older = try TFTCatalog.decode(payload(fixture()), modified: "Tue, 29 Dec 2026 09:00:00 GMT")
        let oldSet = try TFTCatalog.decode(payload(fixture(number: 19)), modified: "Tue, 29 Dec 2026 12:00:00 GMT")
        var first = TFTCatalogCache(directory: store.directory)
        let saved = first.update(current)
        try #require(saved)
        var reopened = TFTCatalogCache(directory: store.directory)
        for candidate in [older, oldSet, try TFTCatalog.decode(payload(fixture()))] {
            let replaced = reopened.update(candidate)
            #expect(!replaced)
            #expect(reopened.catalog == current && reopened.fetched == first.fetched && reopened.restored)
            #expect(TFTCatalogCache(directory: store.directory).catalog == current)
        }
        let newSet = try TFTCatalog.decode(payload(fixture(number: 21)))
        let replaced = reopened.update(newSet)
        #expect(replaced && reopened.catalog == newSet)
    }

    @Test func rejectIncompleteOrOlderCatalogs() {
        for input in ["{}", fixture(count: 2), fixture(number: 18), fixture(duplicate: true)] {
            #expect(throws: TFTCatalog.CatalogError.self) { try TFTCatalog.decode(payload(input)) }
        }
    }
}

@Test func currentPluginPathsAndAutomaticCarrier() throws {
    #expect(TFTItemArt.url(for: "tft/plugins/gamefeatures/set_19/content/traits/_traiticons/iconitem/t_bodyguard_emblem.png") != nil)
    #expect(TFTItemArt.url(for: "tft/plugins/../escape.png") == nil)
    #expect(TFTItemArt.url(for: "tft/plugins/x.png?url=https://example.com") == nil)
    var plan = TFTPlan()
    plan.carryName = "Ahri"
    let catalog = try #require(TFTCatalog.bundled)
    #expect(plan.itemOptions(catalog: catalog).first?.name == "Spear of Shojin")
    #expect(LeagueProcess.identify(bundleID: "com.riotgames.league.teamfighttactics", executable: nil) != nil)
    #expect(LeagueProcess.identify(bundleID: nil, executable: "TFTClient-Mac-Shipping") != nil)
}
