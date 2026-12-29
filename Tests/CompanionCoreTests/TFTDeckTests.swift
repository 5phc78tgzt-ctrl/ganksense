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
