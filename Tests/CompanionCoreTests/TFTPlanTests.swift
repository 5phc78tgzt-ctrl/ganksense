import Testing
@testable import CompanionCore

@Suite struct TFTPlanTests {
    private let catalog = TFTCatalog(
        version: "Example", units: [
            .init(id: "a", name: "Archer", cost: 2, traits: ["Dawn"], role: "Marksman"),
            .init(id: "b", name: "Bard", cost: 3, traits: ["Dawn", "Moon"], role: nil),
            .init(id: "c", name: "Cleric", cost: 4, traits: ["Moon"], role: nil),
            .init(id: "d", name: "Dancer", cost: 3, traits: ["Dawn"], role: "Marksman")
        ],
        items: [
            .init(id: "x", name: "Future item", ingredients: ["Recurve Bow", "Recurve Bow"]),
            .init(id: "y", name: "Unknown", ingredients: ["Recurve Bow", "Mystery component"])
        ], traits: ["Dawn", "Moon"],
        augments: [.init(id: "p", name: "Practice", detail: "Gain a free refresh after each round.")])

    @Test func rollBudgetAndLevelCostRespectInterestAndReservation() {
        var plan = TFTPlan()
        plan.gold = 41
        plan.reserve = 35
        plan.xpNeeded = 5
        let lines = plan.cards()[0].lines
        #expect(lines.contains("Hold 41g · +4 interest · 9g to next interest"))
        #expect(lines.contains("Reserve 35g · 3 refreshes at 2g before purchases · 35g left"))
        #expect(lines.contains("Level · 5 XP at 4g per 4 XP · 8g → 33g left · −1 interest · below reserve"))
        plan.gold = 3
        #expect(plan.cards()[0].lines.contains { $0.contains("0 refreshes") })
        #expect(plan.cards()[0].lines.contains { $0.contains("short 5g") })
        plan.gold = Int.min
        plan.xpNeeded = Int.max
        #expect(plan.cards()[0].lines.count == 1)
    }

    @Test func upgradesCountBoardAndBenchButTraitsCountDistinctFieldedUnits() {
        var plan = TFTPlan()
        plan.style = .reroll
        plan.carryName = "Archer"
        plan.board = "Archer*2, Archer*2, Bard"
        plan.bench = "Archer, Archer, Cleric"
        plan.shop = "Archer, Archer, Bard, Bard, Cleric"
        let cards = plan.cards(catalog: catalog)
        #expect(cards[0].lines[0].contains("Archer (2g) at level 6"))
        let team = cards[1].lines
        #expect(team.contains("Distinct units · Dawn ×2 · Moon ×1"))
        #expect(team.contains("One copy away · Archer"))
        #expect(team.contains { $0.contains("Archer · planned · Marksman · +1 → 3★ · ×1 2g") })
        #expect(team.contains { $0.contains("Bard · +2 → 2★ · ×2 6g") })
        #expect(team.contains { $0.contains("Bench · Cleric · Moon 1→2") })
    }

    @Test func shopTriplesAndLongListsKeepAllUpgradesAndTargetsVisible() {
        var plan = TFTPlan()
        plan.shop = "Archer, Archer, Archer"
        plan.wishList = (1...24).map { "A very long unit name " + String($0) }.joined(separator: ", ")
        let team = plan.cards(catalog: catalog)[1].lines
        #expect(team.contains { $0.contains("+3 → 2★ · ×3 6g") })
        #expect(team.contains { $0.contains("A very long unit name 24") })
        #expect(!team.contains { $0.contains("…") })
    }

    @Test func componentScenariosKeepRepeatedRequirementsSeparateAndRespectCatalog() {
        var plan = TFTPlan()
        plan.components = [.bow]
        plan.offers = "Bow"
        #expect(plan.cards(catalog: catalog)[4].lines == ["Bow → Future item"])
        #expect(!plan.cards(catalog: catalog)[3].lines.contains { $0.contains("Ready") })
        plan.components.append(.bow)
        let items = plan.cards(catalog: catalog)[3].lines
        #expect(items.contains("Ready · Future item · Bow + Bow"))
        #expect(!items.contains { $0.contains("Unknown") || $0.contains("Red Buff") })
        #expect(plan.cards()[3].lines.contains { $0.contains("Ready · Red Buff") })
    }

    @Test func carouselAndAnvilChoicesLinkToNamedHoldersAndCopyCounts() {
        var plan = TFTPlan()
        plan.threat = .physical
        plan.board = "Archer"
        plan.bench = "Archer"
        plan.components = [.vest, .gloves]
        plan.tankName = "Guardian"
        plan.carryName = "Archer"
        plan.offers = "Archer + Vest, Infinity Edge, Fake item"
        let choices = plan.cards()[4].lines
        #expect(choices[0].contains("Archer · +1 → 2★ · Vest → Bramble Vest · Guardian · vs physical"))
        #expect(choices[1].contains("Infinity Edge · Archer · physical"))
        #expect(choices[2].contains("unknown choice"))
    }

    @Test func augmentFitUsesOnlyKnownEffectsAndExposesUncertainty() {
        var plan = TFTPlan()
        plan.health = 20
        plan.style = .reroll
        plan.augments = "Practice, Gold, Unrecognized, Gold Rush"
        let options = plan.cards(catalog: catalog)[5].lines
        #expect(options[0].contains("supports repeated shops"))
        #expect(options[1].contains("less time"))
        #expect(options[2].contains("check the tooltip"))
        #expect(options[3].contains("check the tooltip"))
    }

    @Test func roleAlternativesAndTraitPromptsUseTheSelectedSet() {
        var plan = TFTPlan()
        plan.board = "Archer, Archer"
        plan.carryName = "Archer"
        plan.wishList = "Bard, Dancer"
        plan.augments = "Dawn Crown"
        let cards = plan.cards(catalog: catalog)
        #expect(cards[1].lines.contains("Alternative to Archer · Dancer (3g) · Marksman · Dawn"))
        #expect(cards[5].lines.contains { $0.contains("Dawn ×1 on board · 2 planned additions") })
    }

    @Test func catalogNamesAndPinsSurviveDelimitersAndLengthLimits() throws {
        let list = try #require(TFTPlan.appending("One, Two", to: ""))
        let longer = try #require(TFTPlan.appending("Three", to: list))
        #expect(TFTPlan.names(longer) == ["One, Two", "Three"])
        #expect(TFTPlan.appending("a;b", to: list) == nil)
        #expect(TFTPlan.appending("extra", to: String(repeating: "Unit,", count: 24)) == nil)
        var plan = TFTPlan()
        plan.board = "Archer*4, Archer*2*3"
        plan.wishList = String(repeating: "Long unit name,", count: 24)
        plan.carryName = String(repeating: "A", count: 40)
        plan.tankName = String(repeating: "B", count: 40)
        let cards = plan.cards(catalog: catalog)
        #expect(cards[1].lines.contains { $0.contains("Partial count") })
        #expect(cards.flatMap(\.lines).allSatisfy { TFTReferenceNote.pinText($0) == $0 })
    }
}
