import Foundation
import Testing
@testable import CompanionCore

// Minimal inputs based on the 19.2b OP.GG schema. IDs are intentionally irregular.
private let fixture = """
{"metadata":{"patch":"19.2b","gameStatDateTime":"2026-12-29","lobbyRank":"Test"},
"data":[{"id":"a","name":{"en_US":"Example"},"stat":{"opTier":"S","label":{"compsCount":800,"avgPlacement":4.3,"top4Rate":0.55}},
"units":[{"key":"DA_19_Ahri","tier":2,"items":["Spear of Shojin","bad"],"isCore":true},
{"key":"DA_Jax19","tier":3,"items":[],"isCore":true},
{"key":"DA_AkaliKDA19","tier":2,"items":[],"isCore":false}]}]}
"""

@Test func tftValidatedDecksAndStaticPlan() throws {
    let catalog = try #require(TFTCatalog.bundled)
    let deck = try #require(try TFTDeck.decode(fixture, catalog: catalog).first)
    #expect(deck.sample == 800 && deck.small && deck.patch == "19.2b")
    #expect(deck.units.first?.items == ["Spear of Shojin"])
    #expect(deck.plan.contains("level 6"))
    #expect(deck.formation.filter { !$0.isEmpty }.count == 3)
    #expect(deck.carousel.count == 2)
    #expect(deck.shopping.first?.name == "Jax")
    #expect(try TFTDeck.decode(fixture.replacingOccurrences(of:"19.2b",with:"18.9"),catalog:catalog).isEmpty)
    #expect(try TFTDeck.decode(fixture.replacingOccurrences(of:"DA_19_Ahri",with:"alien"),catalog:catalog).isEmpty)
    #expect(try TFTDeck.decode(fixture.replacingOccurrences(of:"4.3",with:"9.5"),catalog:catalog).isEmpty)
    #expect(try TFTDeck.carriers(#"[{"key":"DA_19_Ahri"},{"key":"alien"}]"#, catalog:catalog) == ["Ahri"])
    var plan = TFTPlan()
    plan.carryName = "Ahri"
    plan.tankName = "Ahri"
    plan.automaticRole = false
    #expect(plan.effectiveCarry(catalog) == .physical)
    #expect(plan.tankWarning(catalog) != nil)
    #expect(catalog.progress("Bodyguard", 3) == "Bodyguard 3/4")
    #expect(catalog.units.first?.portrait != nil)
}

@Test func localTFTResultsAreIsolatedAndDeletable() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:dir) }
    let catalog = try #require(TFTCatalog.bundled)
    let deck = try #require(try TFTDeck.decode(fixture,catalog:catalog).first)
    let json = #"{"gameId":2,"localPlayer":{"ffaStanding":4,"boardPieces":[{"name":"DA_19_Ahri","level":2,"items":[]}]},"players":[{"name":"other"}]}"#
    let result = try JSONDecoder().decode(TFTResult.self,from:Data(json.utf8))
    var history = TFTArchive(directory:dir)
    try history.record(result,deck:deck,catalog:catalog)
    try history.record(result,deck:deck,catalog:catalog)
    let stored = TFTArchive(directory:dir)
    #expect(stored.matches.count == 1)
    #expect(stored.matches.first?.missing == ["Spear of Shojin","Jax"])
    #expect(stored.summary.first?.top4 == 1)
    try history.clear()
    #expect(TFTArchive(directory:dir).matches.isEmpty)
}

@Test func compactProviderResponsesAndRawListsUseTheSameCatalog() throws {
    let catalog = try #require(TFTCatalog.bundled)
    let compact = """
    class Champion: key
    [Champion("DA_19_Ahri"),Champion("unknown")]
    """
    #expect(try TFTDeck.carriers(compact,catalog:catalog) == ["Ahri"])
    let list = #"{"result":{"structuredContent":[{"key":"DA_19_Ahri"}]}}"#
    let text = try #require(OPGGClient.extractText(Data(list.utf8)))
    #expect(try TFTDeck.carriers(text,catalog:catalog) == ["Ahri"])
}

@Test func unitRoleAndRefreshMetadataSurviveCatalogChanges() throws {
    let catalog = try #require(TFTCatalog.bundled)
    var plan = TFTPlan()
    plan.carryName = "Jax"
    #expect(plan.effectiveCarry(catalog) == .fighter)
    plan.carryName = "DA_19_Ahri"
    #expect(plan.effectiveCarry(catalog) == .caster)
}

@Test func set19PublicItemTriplesAndHolderIDs() throws {
    // OP.GG public TFT endpoints, 19.2b, 2026-12-29. No player or match inputs.
    var catalog = try #require(TFTCatalog.bundled)
    catalog.itemNames = ["DA_JeweledGauntlet":"Jeweled Gauntlet","DA_SpearOfShojin":"Spear of Shojin","DA_StrikersFlail":"Striker’s Flail"]
    let groups = #"{"data":[{"characterId":"DA_19_Ahri","itemNames":["DA_JeweledGauntlet","DA_SpearOfShojin","DA_StrikersFlail"],"itemCount":37351,"avgPlacement":4.15}]}"#
    #expect(try TFTDeck.builds(groups,catalog:catalog) == ["Jeweled Gauntlet + Spear of Shojin + Striker’s Flail"])
    #expect(try TFTDeck.carriers(#"[{"characterId":"DA_Draven19"}]"#,catalog:catalog) == ["Draven"])
    // CommunityDragon TFT, same date. Real item path from the Set 19 feed.
    #expect(TFTItemArt.url(for:"tft/plugins/gamefeatures/item_shared/content/item/rabadonsdeathcap/t_rabadonsdeathcap.png") != nil)
}

@Test func realPublicSet19ExcerptCrossReferencesItemsTraitsAndPortraits() throws {
    // Reduced CommunityDragon and OP.GG public feeds, Set 19, 19.2b, December 29 2026.
    let directory = URL(fileURLWithPath:#filePath).deletingLastPathComponent().appendingPathComponent("Fixtures")
    let catalog = try TFTCatalog.decode(Data(contentsOf:directory.appendingPathComponent("tft-set19-sample.json")))
    #expect(catalog.itemArtwork["rabadonsdeathcap"]?.lastPathComponent == "t_rabadonsdeathcap.png")
    #expect(catalog.augments.contains { $0.tier == "Prismatic" })
    let ahri = try #require(catalog.units.first { $0.id == "DA_19_Ahri" })
    #expect(ahri.range == 4 && ahri.portrait != nil)
    #expect(catalog.progress("Bodyguard",3) == "Bodyguard 3/4")
    let text = try String(contentsOf:directory.appendingPathComponent("tft-decks-sample.json"),encoding:.utf8)
    let deck = try #require(try TFTDeck.decode(text,catalog:catalog).first)
    #expect(deck.core.count == 3 && deck.carousel.count > 0)
}

@Test func repeatedUnitSlotsPreserveStarsWithoutInventingExtraTraits() throws {
    let catalog = try #require(TFTCatalog.bundled)
    let input = fixture.replacingOccurrences(of:"DA_AkaliKDA19",with:"DA_19_Ahri")
    let deck = try #require(try TFTDeck.decode(input,catalog:catalog).first)
    #expect(deck.units.count == 3 && Set(deck.units.map(\.id)).count == 3)
    #expect(deck.traits.contains("K/DA 1/3"))
}

@Test func filterTFTByMultipleUnitsAndActiveTraits() throws {
    let c = try #require(TFTCatalog.bundled)
    let decks = try TFTDeck.decode(fixture,catalog:c)
    var query = TFTPreferences()
    query.required = ["DA_19_Ahri","DA_AkaliKDA19"]
    #expect(query.matches(decks,catalog:c).count == 1)
    query.excluded = ["DA_Jax19"]
    #expect(query.matches(decks,catalog:c).isEmpty)
    query.excluded = []
    query.traits = ["Bodyguard","K/DA"]
    let custom = try #require(query.example(catalog:c))
    #expect(custom.isExample)
    #expect(Set(custom.units.map(\.unit.id)).isSuperset(of:query.required))
    #expect(custom.core.first { $0.unit.id == "DA_19_Ahri" }?.items.contains("Infinity Edge") == false)
    #expect(custom.units.contains { $0.unit.traits.contains("Bodyguard") })
    #expect(custom.units.count <= query.slots)
    #expect(custom.units.count == Set(custom.units.map(\.unit.id)).count)
    query.required.insert("not-in-catalog")
    #expect(query.example(catalog:c) == nil)
}

@Test func validCatalogArtIncludesNonRecipeItems() throws {
    var c = try #require(TFTCatalog.bundled)
    c.iconPaths = ["test":"TFT/Plugins/some/items/test.tex"]
    c.extraIcons = ["trait:abc":"TFT/Plugins/some/traits/a.tex","invalid":"../test.png"]
    #expect(c.otherArtwork["trait:abc"] != nil)
    #expect(c.otherArtwork["invalid"] == nil)
}

@Test func supportItemsPrioritizeTeamUtility() throws {
    let c = try #require(TFTCatalog.bundled)
    let unit = try #require(c.units.first)
    let support = TFTPreferences.items(unit,catalog:c,role:"Support")
    let tank = TFTPreferences.items(unit,catalog:c,role:"Tank")
    #expect(!support.isEmpty && support.first?.name != tank.first?.name)
    #expect(support.allSatisfy { c.items.contains($0) })
}
