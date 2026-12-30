import Foundation
import Testing
@testable import CompanionCore

@Test func germanAndEnglishCoverAllCardAndMomentLabels() throws {
    let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let data = try Data(contentsOf:root.appendingPathComponent("Resources/Localizable.xcstrings"))
    struct Catalog: Decodable {
        struct Entry: Decodable {
            struct Translation: Decodable {
                struct Unit: Decodable { let value: String }
                let stringUnit: Unit
            }
            let localizations: [String:Translation]
        }
        let strings: [String:Entry]
    }
    let entries = try JSONDecoder().decode(Catalog.self,from:data).strings
    for key in OverlayModule.allCases.map(\.title) + ["Lane","Shop","Death","Tab","Reset overlay","TFT page",
            "Game client","Use client language for items","Load icons automatically","Marks",
            "Enable all mark shortcuts","Edit layout","Reset positions","My plans","Shared traits",
            "Update TFT catalog and comps automatically","Role and matchup hints","Ward priorities"] {
        #expect(entries[key]?.localizations["en"]?.stringUnit.value == key)
        #expect(entries[key]?.localizations["de"]?.stringUnit.value.isEmpty == false)
    }
}

@MainActor @Test func localizedSuggestionKeepsIdentityAndFallsBackPerItem() {
    let c = makeCoordinator(live:ControlledLive())
    c.localItemNames = [1001:"Stiefel"]
    let boots = ItemRef(id:1001,name:"Boots",cost:300)
    let other = ItemRef(id:999,name:"Example",cost:100)
    c.suggestion = BuildSuggestion(next:boots,reasons:[],then:other,costRemaining:100,goldProgress:0,isCounter:false)
    #expect(c.displaySuggestion?.next.name == "Stiefel")
    #expect(c.displaySuggestion?.then == other)
    #expect(c.suggestion?.next == boots)
}
