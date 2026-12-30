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

private actor TFTEventClient: ClientSource, ClientEvents, TFTSource {
    private(set) var streams = 0
    private(set) var polls = 0
    private(set) var leagueCalls = 0

    func gameSession() -> TFTSession? {
        polls += 1
        return try? tftFixture(TFTSession.self, #"{"phase":"InProgress","gameData":{"queue":{"gameMode":"TFT"},"gameId":700}}"#)
    }
    func tftResult() -> TFTResult? { nil }
    func phase() -> GameflowPhase { .inProgress }
    func champSelect() -> ChampSelectInfo? { leagueCalls += 1; return nil }
    func recentMatches(count: Int) -> [MatchSummary] { leagueCalls += 1; return [] }
    func events() -> AsyncStream<ClientEvent> {
        streams += 1
        return AsyncStream { stream in
            stream.yield(.phase(.champSelect))
            stream.yield(.phase(.inProgress))
            stream.yield(.readyCheck(response: "None"))
            stream.finish()
        }
    }
}

@Test @MainActor func delayedLeagueEventsCannotRestartScoutingInTFT() async throws {
    let source = TFTEventClient()
    let live = ScriptedLive([])
    let c = Coordinator(store: makeTempStore(), dataDragon: nil, makeClient: { source },
                        live: live, buildSource: nil, clock: FastClock())
    c.start()
    defer { c.stop() }
    c.leagueProcessChanged(clientRunning: true, gameRunning: true)
    for _ in 0..<500 {
        if await source.streams > 0, await source.polls > 3 { break }
        try await Task.sleep(for: .milliseconds(2))
    }
    #expect(await source.streams > 0)
    #expect(await source.polls > 3)
    #expect(await source.leagueCalls == 0)
    #expect(c.tft.phase == .inProgress)
    #expect(c.phase == .client(.none))
    #expect(live.calls == 0)
    #expect(c.records.isEmpty)
}
