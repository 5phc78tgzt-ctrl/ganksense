import Testing
@testable import CompanionCore

@Test func negativePickIDsAndActionsPreserveAllyIntent() throws {
    let json = #"""
    {"localPlayerCellId":1,
     "myTeam":[{"cellId":1,"championId":-1,"championPickIntent":103},
               {"cellId":2,"championId":-1,"championPickIntent":238},
               {"cellId":3,"championId":0},
               {"cellId":4,"championId":-1},
               {"cellId":5,"championId":12,"championPickIntent":22}],
     "actions":[[{"type":"ban","actorCellId":2,"championId":42,"isInProgress":true},
                 {"type":"pick","actorCellId":3,"championId":99,"isInProgress":true},
                 {"type":"pick","actorCellId":4,"championId":55,"isInProgress":true,"completed":true}]]}
    """#
    let selection = try #require(draftHoverFixture(json))
    #expect(selection.championKey == 103)
    #expect(selection.allies == [238, 99, 12])
    #expect(selection.unavailable == [12])
}
