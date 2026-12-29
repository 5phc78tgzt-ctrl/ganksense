import Testing
@testable import CompanionCore

@Suite(.serialized) struct LoadoutTests {
    @Test func flashPreferenceAndObservedChanges() throws {
        let pair = try #require(SpellPair(12, 4))
        #expect(pair.recommendation([4, 14], flash: .keep) == SpellPair(14, 4))
        #expect(pair.recommendation([14, 4], flash: .d) == SpellPair(4, 14))
        #expect(pair.recommendation([4, 14], flash: .f) == SpellPair(14, 4))
        #expect(pair.recommendation([4, 4], flash: .f) == nil)
        #expect(pair.recommendation([4, 999], flash: .f) == nil)
        let guardState = SpellGuard()
        guardState.observe(pair)
        guardState.observe(SpellPair(4, 12))
        guardState.observe(pair)
        let denied = guardState.reserve(pair)
        #expect(!denied)
        let untouched = SpellGuard()
        untouched.observe(pair)
        let allowed = untouched.reserve(pair)
        #expect(allowed)
        let repeated = untouched.reserve(pair)
        #expect(!repeated)
    }

    @Test func updatesOnlyOwnedSetAndPreservesEnvelope() throws {
        let plan = try #require(DraftFixtures.loadout.items)
        #expect(plan.blocks.map(\.title) == ["Start", "First back", "Core", "Boots", "Against armor", "Against healing"])
        let before = DraftFixtures.data(DraftFixtures.sets)
        let first = try #require(plan.merging(before, accountID: 55))
        let second = try #require(plan.merging(first, accountID: 55))
        #expect(ItemSetPlan.matches(first, second, afterWrite: false))
        let text = String(decoding: second, as: UTF8.self)
        #expect(text.contains(#""unknown":[3,7]"#) && text.contains(#""future":true"#))
        #expect(text.contains(#""associatedChampions":[103]"#) && text.contains(#""associatedMaps":[11]"#))
        #expect(plan.merging(before, accountID: 77) == nil)
        let collision = DraftFixtures.data(#"{"accountId":55,"itemSets":[{"title":"ganksense","uid":"custom"}]}"#)
        #expect(plan.merging(collision, accountID: 55) == nil)
    }

    @Test func noSpellRecommendationStillSavesRunesAndItemsWithoutPatchingSpells() async {
        DraftStub.reset(.init())
        let source = DraftFixtures.loadout
        let request = Loadout(selection: source.selection, page: source.page, spells: nil,
                              items: source.items, spellGuard: source.spellGuard)
        let result = await DraftFixtures.client().applyLoadout(request)
        #expect(result.runes == .applied && result.spells == .preserved && result.items == .applied)
        #expect(DraftStub.snapshot().writes == ["PUT /lol-perks/v1/pages/2", "PUT /lol-perks/v1/currentpage",
                                                "PUT /lol-item-sets/v1/item-sets/99/sets"])
    }

    @Test func noWritesAfterTheSessionChanges() async {
        DraftStub.reset(.init())
        let old = DraftFixtures.loadout
        var info = old.selection
        info.gameID = 8
        let request = Loadout(selection: info, page: old.page, spells: old.spells, items: old.items, spellGuard: old.spellGuard)
        let result = await DraftFixtures.client().applyLoadout(request)
        #expect(result.runes == .changed && result.spells == .changed && result.items == .changed)
        #expect(DraftStub.snapshot().writes.isEmpty)
    }

    @Test func returningToTheSameHoverStopsEveryRemainingWriteEvenAfterRelocking() async throws {
        let client = DraftFixtures.client()
        let normal = ["PUT /lol-perks/v1/pages/2", "PUT /lol-perks/v1/currentpage",
                      "PATCH /lol-champ-select/v1/session/my-selection", "PUT /lol-item-sets/v1/item-sets/99/sets"]
        let cases: [(DraftStub.State, Int)] = [
            (.init(hoverNext: true), 0),
            (.init(hoverAfter: "GET /lol-perks/v1/inventory"), 0),
            (.init(hoverAfter: normal[0]), 1),
            (.init(hoverAfter: normal[1]), 2),
            (.init(hoverAfter: normal[2]), 3),
            (.init(hoverDuringFinalCollectionRead: true), 3),
        ]
        for (state, writes) in cases {
            DraftStub.reset(state)
            let result = await client.applyLoadout(DraftFixtures.loadout)
            #expect(result.items == .changed)
            #expect(DraftStub.snapshot().writes == Array(normal.prefix(writes)))
        }

        let request = DraftFixtures.loadout
        let plan = try #require(request.items)
        DraftStub.reset(.init(hoverDuringFinalCollectionRead: true))
        #expect(await client.applyItems(.init(selection: request.selection, plan: plan)) == .changed)
        #expect(DraftStub.snapshot().writes.isEmpty)
    }

    @Test func feedbackDescribesOnlyWhatWasVerified() {
        let saved = LoadoutFeedback.items(.applied)
        #expect(saved.itemsOnly && saved.succeeded && !saved.loadoutApplied)
        #expect(saved.message == "Items saved")
        #expect(LoadoutFeedback.items(.unverified).succeeded == false)
        #expect(LoadoutFeedback.items(nil).message == "Items · Client unavailable")
        let partial = LoadoutFeedback.loadout(.init(runes: .applied, spells: .preserved, items: .unverified))
        #expect(!partial.succeeded && !partial.itemsOnly)
        #expect(partial.message == "Runes applied · Spells unchanged · Items unverified")
        let all = LoadoutFeedback.loadout(.init(runes: .applied, spells: .applied, items: .applied))
        #expect(all.loadoutApplied && !all.itemsOnly)
        #expect(all.message == "Runes, spells and items applied")
        #expect(!LoadoutFeedback.preview.succeeded)
    }

    @Test func changedPickDuringInventoryOrSaveStopsTheRestOfTheLoadout() async {
        let client = DraftFixtures.client()
        DraftStub.reset(.init(losePickAfter: "GET /lol-perks/v1/inventory"))
        let beforeSave = await client.applyLoadout(DraftFixtures.loadout)
        #expect(beforeSave.runes == .changed && beforeSave.spells == .changed && beforeSave.items == .changed)
        #expect(DraftStub.snapshot().writes.isEmpty)

        DraftStub.reset(.init(losePickAfter: "PUT /lol-perks/v1/pages/2"))
        let afterSave = await client.applyLoadout(DraftFixtures.loadout)
        #expect(afterSave.runes == .changed)
        #expect(DraftStub.snapshot().writes == ["PUT /lol-perks/v1/pages/2"])
        #expect(DraftStub.snapshot().savedAsCurrent == false)
    }

    @Test func leavingLobbyStopsPageCreationOrActivation() async {
        let client = DraftFixtures.client()
        let pick = LobbyPick(id: 0, championKey: 103, role: .mid)
        DraftStub.reset(.init(losePickAfter: "GET /lol-perks/v1/inventory"))
        let beforeCreate = await client.prepareLobbyRunes(DraftFixtures.loadout.page, for: pick)
        #expect(beforeCreate == .selectionChanged)
        #expect(DraftStub.snapshot().writes.isEmpty)

        DraftStub.reset(.init(losePickAfter: "POST /lol-perks/v1/pages"))
        let afterCreate = await client.prepareLobbyRunes(DraftFixtures.loadout.page, for: pick)
        #expect(afterCreate == .selectionChanged)
        #expect(DraftStub.snapshot().writes == ["POST /lol-perks/v1/pages"])
        #expect(DraftStub.snapshot().savedAsCurrent == false)
    }

    @Test func spellsCanRetryOnlyBeforePatchDispatch() async {
        let client = DraftFixtures.client()
        let request = DraftFixtures.loadout
        DraftStub.reset(.init(unavailableSelection: true))
        let failed = await client.applyLoadout(request)
        #expect(failed.spells == .changed)
        #expect(DraftStub.snapshot().writes.isEmpty)

        DraftStub.reset(.init(staleSpellReadback: true))
        let first = await client.applyLoadout(request)
        #expect(first.spells == .unverified)
        #expect(DraftStub.snapshot().patch != nil)

        DraftStub.reset(.init())
        let second = await client.applyLoadout(request)
        #expect(second.spells == .preserved)
        #expect(DraftStub.snapshot().patch == nil)
    }

    @Test func savingOnlyItemsChecksSelectionAndPreservesAllOtherLoadoutParts() async throws {
        let request = DraftFixtures.loadout
        let plan = try #require(request.items)
        let items = ItemSetRequest(selection: request.selection, plan: plan)
        let client = DraftFixtures.client()
        DraftStub.reset(.init())
        #expect(await client.applyItems(items) == .applied)
        #expect(DraftStub.snapshot().writes == ["PUT /lol-item-sets/v1/item-sets/99/sets"])
        DraftStub.reset(.init(losePickAfter: "GET /lol-summoner/v1/current-summoner"))
        #expect(await client.applyItems(items) == .changed)
        #expect(DraftStub.snapshot().writes.isEmpty)
        DraftStub.reset(.init(itemRace: true))
        #expect(await client.applyItems(items) == .conflict)
        #expect(DraftStub.snapshot().writes.isEmpty)
    }

    @Test func writesAndVerifiesEachPart() async {
        DraftStub.reset(.init())
        let result = await DraftFixtures.client().applyLoadout(DraftFixtures.loadout)
        let log = DraftStub.snapshot()
        #expect(result.succeeded)
        #expect(log.writes == ["PUT /lol-perks/v1/pages/2", "PUT /lol-perks/v1/currentpage",
                               "PATCH /lol-champ-select/v1/session/my-selection", "PUT /lol-item-sets/v1/item-sets/99/sets"])
        #expect(log.collectionReads == 3)
    }

    @Test func refusesStaleWritesAndReportsFailedReadback() async {
        DraftStub.reset(.init(spellsChanged: true, itemRace: true))
        let client = DraftFixtures.client()
        let result = await client.applyLoadout(DraftFixtures.loadout)
        #expect(result.spells == .preserved && result.items == .conflict)
        #expect(DraftStub.snapshot().writes.count == 2)
        DraftStub.reset(.init(staleReadback: true))
        let stale = await client.applyLoadout(DraftFixtures.loadout)
        #expect(stale.items == .unverified && stale.runes == .applied)
        DraftStub.reset(.init(staleRuneReadback: true))
        let missingRunes = await client.applyLoadout(DraftFixtures.loadout)
        #expect(missingRunes.runes == .unverified && missingRunes.spells == .applied && missingRunes.items == .applied)
        #expect(!LoadoutFeedback.loadout(missingRunes).succeeded)
    }
}
