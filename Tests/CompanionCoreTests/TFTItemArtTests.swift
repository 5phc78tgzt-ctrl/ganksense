import Testing
import Foundation
@testable import CompanionCore

@Test func tftArtHasOfflineChoicesForEveryRecipeAndComponent() throws {
    let names = TFTComponent.allCases.map(\.name) + TFTRecipeBook.all.map(\.name)
    #expect(names.count == 49)
    #expect(names.allSatisfy { TFTItemArt.symbol($0) != "square.dashed" })
    #expect(Set(names.map(TFTItemArt.symbol)).count == names.count)
    #expect(TFTItemArt.symbol("Giant's Belt") == TFTItemArt.symbol("Giant’s Belt"))
    #expect(TFTItemArt.item(in: "Ready · Giant Slayer → carry", catalog: nil) == "Giant Slayer")
    #expect(TFTItemArt.item(in: "Plan the next round", catalog: nil) == nil)
    #expect(TFTCatalog.bundled?.itemArtwork.isEmpty == true)
}

@Test func tftArtAcceptsOnlyLocalPublicAssetPathsAndNoArbitraryLinks() {
    let expected = "https://raw.communitydragon.org/latest/game/assets/maps/tft/item_1.png"
    for ext in ["tex", "dds", "PNG"] {
        #expect(TFTItemArt.url(for: "ASSETS/Maps/TFT/Item_1." + ext)?.absoluteString == expected)
    }
    for path in ["https://example.org/a.png", "assets/../file.png", "assets/a.svg", "assets//image.tex",
                 "assets/test?data.png", "assets/%2e/file.png", "assets/.png"] {
        #expect(TFTItemArt.url(for: path) == nil)
    }
}
