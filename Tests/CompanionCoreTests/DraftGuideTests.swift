import Testing
@testable import CompanionCore

@Test func actionsTakePriorityOverACatchAllTimer() throws {
    func step(_ phase: String, _ actions: String) throws -> DraftStep {
        let session = """
        {"localPlayerCellId":1,"myTeam":[{"cellId":1,"championId":103,"assignedPosition":"middle"}],
         "timer":{"phase":"\(phase)"},"actions":\(actions)}
        """
        return try #require(LCUClient.decodeChampSelect(DraftFixtures.data(session))).step
    }
    #expect(try step("BAN_PICK", #"[[{"type":"ban","isInProgress":true}],[{"type":"pick"}]]"#) == .ban)
    #expect(try step("BAN_PICK", #"[[{"type":"ban","completed":true}],[{"type":"pick"}]]"#) == .pick)
    #expect(try step("BAN_PICK", #"[[{"type":"pick","actorCellId":1,"completed":true}],[{"type":"pick"}]]"#) == .finish)
    #expect(try step("FINALIZATION", #"[[{"type":"pick"}]]"#) == .finish)
}

@Test func rolelessPickMustFinishBeforeItCanBeApplied() throws {
    func selection(_ phase: String, completed: Bool) throws -> ChampSelectInfo {
        let session = """
        {"localPlayerCellId":1,"myTeam":[{"cellId":1,"championId":103}],
         "timer":{"phase":"\(phase)"},"actions":[[{"type":"pick","actorCellId":1,"completed":\(completed)}]]}
        """
        return try #require(LCUClient.decodeChampSelect(DraftFixtures.data(session)))
    }
    let locked = try selection("PICK", completed: true)
    #expect(locked.step == .finish)
    for phase in ["PICK", "FINALIZATION"] {
        let pending = try selection(phase, completed: false)
        #expect(pending.championKey == 103)
        #expect(pending.step == .pick)
        #expect(!pending.sameLockedPick(as: locked))
    }
    let aram = #"{"localPlayerCellId":1,"myTeam":[{"cellId":1,"championId":103}],"benchEnabled":true}"#
    #expect(LCUClient.decodeChampSelect(DraftFixtures.data(aram))?.step == .finish)
}

@Test func localPoolPrefersRoleAndFiltersUnavailableChampions() throws {
    let (_, catalog) = try #require(Coordinator.bundledCatalogs())
    let info = ChampSelectInfo(championKey: nil, role: .mid, unavailable: [22], allies: [238], isDraft: true)
    var games = ["Jinx", "Jinx", "Ahri", "Ashe", "Zed", "Lux"].map { id in
        GameRecord(id: id, date: .now, champion: id, role: id == "Ahri" ? .mid : .adc, win: true, goalResult: nil,
                   deaths: [], durationSec: 1100, isVoid: id == "Lux")
    }
    games[2].context = GameContext(participants: [
        .init(champion: "Ahri", isMe: true, isAlly: true, position: "MIDDLE"),
        .init(champion: "Annie", isAlly: false, position: "MIDDLE")
    ])
    let picks = PickIdea.pool(games, info: info, catalog: catalog, opponent: "Annie")
    #expect(picks.map(\.name) == ["Ahri", "Jinx"])
    #expect(picks.first?.record.matchup.games == 1)
    #expect(picks.first?.damage == "Mixed damage")
    #expect(picks.last?.record.champion.games == 2)
    #expect(PickIdea.pool([], info: info, catalog: catalog, opponent: nil).isEmpty)
}

@Test func sampleLabelsDoNotTurnFewGamesIntoAVerdict() {
    let low = DraftSample.rate(0.9, games: 110, patch: "16.21")
    #expect(low.contains("few games") && !low.contains("%") && low.contains("110 games"))
    let high = DraftSample.rate(0.531, games: 500, patch: "16.21")
    #expect(high.contains("53.1%") && high.contains("500 games") && high.contains("OP.GG 16.21"))
    #expect(DraftSample.personal(.init(wins: 1, games: 2)).contains("few games"))
}

@Test func banSuggestionsRespectHoversAndShowThreeDifferentAvailableOptions() {
    let info = ChampSelectInfo(championKey: 10, role: .mid, unavailable: [12], allies: [11, 13], isDraft: true)
    let counters = [10, 11, 12, 13, 14, 14, 15, 16, 17].map {
        CounterPick(championKey: $0, name: String($0), winRate: 0.53, play: 425)
    }
    #expect(DraftStep.bans(counters, info: info).map(\.championKey) == [14, 15, 16])
}

@Test func finalTimerAndBlindPickDoNotPromoteIntentToALock() throws {
    for position in ["middle", ""] {
        let session = """
        {"localPlayerCellId":1,"myTeam":[{"cellId":1,"championId":-1,"championPickIntent":103,
          "assignedPosition":"\(position)"}],"timer":{"phase":"FINALIZATION"}}
        """
        let info = try #require(LCUClient.decodeChampSelect(DraftFixtures.data(session)))
        #expect(info.championKey == 103)
        #expect(info.step == .pick)
        #expect(!info.sameLockedPick(as: info))
    }
}

@Test func allyPicksAndHoversExcludeNegativeSentinelsFromBanIdeas() throws {
    let session = """
    {"localPlayerCellId":0,"myTeam":[{"cellId":0,"assignedPosition":"middle"},
       {"cellId":1,"championId":-1,"championPickIntent":238},
       {"cellId":2,"championId":-1,"championPickIntent":0},
       {"cellId":3,"championId":222,"championPickIntent":119}],
     "actions":[[{"type":"pick","actorCellId":2,"championId":22,"isInProgress":true},
                 {"type":"ban","actorCellId":0,"championId":119,"isInProgress":true}]]}
    """
    let info = try #require(LCUClient.decodeChampSelect(DraftFixtures.data(session)))
    #expect(info.allies == [238, 22, 222])
    let counters = [238, 22, 222, 119].map { CounterPick(championKey: $0, name: String($0), winRate: 0.55, play: 425) }
    #expect(DraftStep.bans(counters, info: info).map(\.championKey) == [119])
}
