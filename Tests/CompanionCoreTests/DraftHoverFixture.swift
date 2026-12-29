import Foundation
@testable import CompanionCore

func draftHoverFixture(_ raw: String) -> ChampSelectInfo? {
    LCUClient.decodeChampSelect(Data(raw.utf8))
}
