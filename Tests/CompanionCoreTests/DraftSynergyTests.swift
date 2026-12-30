import Foundation
import Testing
@testable import CompanionCore

struct DraftSynergyTests {
    @Test func duoUsesAssignedPartnerBeforeAndAfterHover() throws {
        var info = try #require(LCUClient.decodeChampSelect(Data(#"""
        {"localPlayerCellId":0,"myTeam":[{"cellId":0,"assignedPosition":"bottom"},
          {"cellId":1,"assignedPosition":"utility","championPickIntent":89},
          {"cellId":2,"assignedPosition":"middle","championId":103}]}
        """#.utf8)))
        let catalog = try retryChampions()
        #expect(info.lanePartner == 89)
        let before = DraftSynergy.lines(info, catalog: catalog, german: true)
        #expect(before.first?.contains("Leona") == true)
        #expect(before.count == 2)
        info.championKey = 222
        let after = DraftSynergy.lines(info, catalog: catalog, german: true)
        #expect(after.first?.contains("Jinx") == true)
        #expect(after.last?.contains("Schaden") == true)
        info.mapID = 12
        #expect(DraftSynergy.lines(info, catalog: catalog, german: true).isEmpty)
    }

    @Test func ambiguousPartnerIsNotGuessedAndDamageRespondsToPicks() throws {
        var info = try #require(LCUClient.decodeChampSelect(Data(#"""
        {"localPlayerCellId":0,"myTeam":[{"cellId":0,"assignedPosition":"utility"},
          {"cellId":1,"assignedPosition":"bottom","championId":222},
          {"cellId":2,"assignedPosition":"bottom","championId":51}]}
        """#.utf8)))
        let catalog = try retryChampions()
        #expect(info.lanePartner == nil)
        #expect(DraftSynergy.lines(info, catalog: catalog, german: false).first?.contains("magic damage") == true)
        info.lanePartner = 222
        info.championKey = 89
        let lines = DraftSynergy.lines(info, catalog: catalog, german: false)
        #expect(lines.first?.contains("Jinx") == true)
        #expect(lines.first?.contains("Leona") == true)
        info.isDraft = false
        #expect(DraftSynergy.lines(info, catalog: catalog, german: false).isEmpty)
    }
}
