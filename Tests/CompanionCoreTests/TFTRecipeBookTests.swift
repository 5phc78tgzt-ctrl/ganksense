import Testing
@testable import CompanionCore

@Suite struct TFTRecipeBookTests {
    @Test func everyComponentPairHasExactlyOneSymmetricResult() {
        #expect(TFTComponent.standard.count == 8)
        #expect(TFTComponent.special.count == 2)
        #expect(TFTRecipeBook.standard.count == 36)
        #expect(TFTRecipeBook.special.count == 3)
        #expect(Set(TFTRecipeBook.all.map(\.id)).count == 39)
        for a in TFTComponent.allCases {
            for b in TFTComponent.allCases {
                let bothInOneGrid = TFTComponent.standard.contains(a) == TFTComponent.standard.contains(b)
                let recipe = TFTRecipeBook.recipe(a, b)
                #expect((recipe != nil) == bothInOneGrid)
                #expect(recipe == TFTRecipeBook.recipe(b, a))
                if let recipe {
                    #expect(TFTRecipeBook.search("\(b.name) + \(a.name)") == [recipe])
                    #expect(TFTRecipeBook.search("\(b.rawValue) \(a.rawValue)") == [recipe])
                }
            }
        }
    }

    @Test func currentRecipesAndCompactPinText() {
        #expect(TFTRecipeBook.recipe(.sword, .gloves)?.pinText == "Infinity Edge = Sword + Gloves")
        #expect(TFTRecipeBook.recipe(.tear, .bow)?.name == "Void Staff")
        #expect(TFTRecipeBook.recipe(.bow, .bow)?.name == "Red Buff")
        #expect(TFTRecipeBook.recipe(.belt, .gloves)?.name == "Striker’s Flail")
        #expect(TFTRecipeBook.recipe(.spatula, .pan)?.name == "Tactician’s Cape")
        #expect(TFTRecipeBook.recipe(.spatula, .sword) == nil)
        for item in TFTRecipeBook.all {
            #expect(TFTRecipeBook.search(item.name) == [item])
            #expect(TFTReferenceNote.pinText(item.pinText) == item.pinText)
        }
    }

    @Test func namesComponentsAliasesAndRepeatedIngredients() {
        #expect(TFTRecipeBook.search("  ") == TFTRecipeBook.all)
        #expect(TFTRecipeBook.search("mystery item").isEmpty)
        #expect(TFTRecipeBook.search("GUINSOO's").first?.name == "Guinsoo’s Rageblade")
        #expect(TFTRecipeBook.search("QSS").first?.name == "Quicksilver")
        #expect(TFTRecipeBook.search("I.E.").map(\.name) == ["Infinity Edge"])
        #expect(TFTRecipeBook.search("bf sword").count == 8)
        #expect(TFTRecipeBook.search("  PAN + pan ").first?.name == "Tactician’s Shield")
        #expect(TFTRecipeBook.search("cloak + spatula").isEmpty)
        #expect(TFTRecipeBook.search("Tear Tear").count == 1)
        #expect(TFTRecipeBook.search("sword cloak").first?.name == "Bloodthirster")
    }

    @Test func personalNotesStayOnOneLineWithoutTruncation() {
        #expect(TFTReferenceNote.pinText(" \t\n ") == nil)
        #expect(TFTReferenceNote.pinText(" 3 Jazz\n\tFlex   slot ") == "3 Jazz Flex slot")
        #expect(TFTReferenceNote.pinText("One\u{0000}Two") == "One Two")
        let long = String(repeating: "星", count: 120)
        #expect(TFTReferenceNote.pinText(long) == long)
        #expect(TFTReferenceNote.pinText(long + "星") == nil)
    }
}
