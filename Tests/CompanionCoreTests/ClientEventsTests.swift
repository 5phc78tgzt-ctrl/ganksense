import Testing
@testable import CompanionCore

@Test func clientEventFrames() {
    #expect(ClientEvent.decode(#"[8,"OnJsonApiEvent_lol-gameflow_v1_gameflow-phase",{"data":"ChampSelect"}]"#) == .phase(.champSelect))
    let draft = #"[8,"OnJsonApiEvent_lol-champ-select_v1_session",{"data":{"localPlayerCellId":1,"myTeam":[{"cellId":1,"championId":22,"assignedPosition":"bottom"}]}}]"#
    guard case .draft(let info) = ClientEvent.decode(draft) else { Issue.record("Missing draft"); return }
    #expect(info.championKey == 22)
    #expect(ClientEvent.decode(#"[8,"OnJsonApiEvent_lol-matchmaking_v1_ready-check",{"data":{"playerResponse":"Accepted"}}]"#) == .readyCheck(response: "Accepted"))
    #expect(ClientEvent.decode(#"[8,"OnJsonApiEvent_lol-end-of-game_v1_eog-stats-block",{"data":{}}]"#) == .endOfGame)
}

@Test func ignoresUnrelatedOrDeletedFrames() {
    for frame in ["", "[]", "[0,1,2]", #"[8,"other",{"data":"InProgress"}]"#,
                  #"[8,"OnJsonApiEvent_lol-gameflow_v1_gameflow-phase",{"eventType":"Delete","data":"Lobby"}]"#] {
        #expect(ClientEvent.decode(frame) == nil)
    }
}
