import Testing
@testable import CompanionCore

private let tftInProgress = #"{"phase":"InProgress","gameData":{"queue":{"gameMode":"TFT"},"gameId":700}}"#
private let tftFinish = #"{"gameId":700,"localPlayer":{"ffaStanding":3,"boardPieces":[{"name":"Example","level":2,"items":[{"name":"Example item"}]}]}}"#

private actor TFTClientFixture: ClientSource, TFTSource, MatchmakingSource {
    private(set) var accepted = 0
    func queueSearch() -> QueueSearch? { QueueSearch(timeInQueue: 10, readyCheckResponse: "None") }
    func acceptReadyCheck() -> Bool { accepted += 1; return true }
    private var flow: TFTSession?
    private(set) var leagueCalls = 0

    func set(_ json: String) throws { flow = try tftFixture(TFTSession.self, json) }
    func gameSession() -> TFTSession? { flow }
    func tftResult() -> TFTResult? { try? tftFixture(TFTResult.self, tftFinish) }
    func phase() -> GameflowPhase { .lobby }
    func champSelect() -> ChampSelectInfo? { leagueCalls += 1; return nil }
    func recentMatches(count: Int) -> [MatchSummary] { leagueCalls += 1; return [] }
}

@Suite struct TFTSessionTests {
    @Test @MainActor func onlyAConfirmedLeagueQueueCanAutoAccept() async throws {
        let client = TFTClientFixture()
        let c = Coordinator(store: makeTempStore(), dataDragon: nil, makeClient: { client },
                            live: ScriptedLive([]), buildSource: nil, clock: FastClock())
        c.start()
        defer { c.stop() }
        await c.waitForSettings()
        var settings = c.settings
        settings.autoAccept = true
        c.updateSettings(settings)
        for payload in [
            #"{"phase":"ReadyCheck","gameData":{"queue":{"gameMode":"TFT"}}}"#,
            #"{"phase":"ReadyCheck"}"#,
            #"{"phase":"Lobby","gameData":{"queue":{"gameMode":"CLASSIC"}}}"#
        ] {
            try await client.set(payload)
            await c.handleMatchmaking(.readyCheck, client: client)
        }
        #expect(await client.accepted == 0)
        try await client.set(#"{"phase":"ReadyCheck","gameData":{"queue":{"gameMode":"CLASSIC"}}}"#)
        await c.handleMatchmaking(.readyCheck, client: client)
        #expect(await client.accepted == 1)
    }

    @Test func pinNeedsTheCorrectWindowAndSession() throws {
        let game = "com.riotgames.LeagueofLegends.GameClient"
        let dedicated = "com.riotgames.league.teamfighttactics"
        var state = TFTState()
        #expect(!state.showReference(frontmostID: game, enabled: true, hasPin: true))
        #expect(!state.showReference(frontmostID: dedicated, enabled: true, hasPin: true))
        state.update(session: try tftFixture(TFTSession.self, tftInProgress), phase: .inProgress)
        #expect(state.showReference(frontmostID: game, enabled: true, hasPin: true))
        #expect(!state.showReference(frontmostID: game, enabled: false, hasPin: true))
        #expect(!state.showReference(frontmostID: game, enabled: true, hasPin: false))
        #expect(!state.showReference(frontmostID: "com.apple.finder", enabled: true, hasPin: true))
        state.update(session: nil, phase: .inProgress)
        #expect(!state.showReference(frontmostID: game, enabled: true, hasPin: true))
        state.update(session: try tftFixture(TFTSession.self, #"{"map":{"gameMode":"TFT"}}"#), phase: .inProgress)
        #expect(state.active)
        state.update(session: try tftFixture(TFTSession.self, #"{"gameData":{"queue":{"gameMode":"CLASSIC"}}}"#), phase: .inProgress)
        #expect(!state.active)
        #expect(!state.showReference(frontmostID: game, enabled: true, hasPin: true))
    }

    @Test func resultMustBeLocalFinalValidAndForThisGame() throws {
        var state = TFTState()
        let result = try tftFixture(TFTResult.self, tftFinish)
        state.update(session: try tftFixture(TFTSession.self, tftInProgress), phase: .inProgress)
        state.accept(result)
        #expect(state.lastResult == nil)
        let stale = try tftFixture(TFTSession.self, #"{"gameData":{"queue":{"gameMode":"TFT"},"gameId":699}}"#)
        state.update(session: stale, phase: .endOfGame)
        #expect(state.gameID == 700)
        #expect(state.wantsResult)
        state.accept(try tftFixture(TFTResult.self, #"{"gameId":699,"localPlayer":{"ffaStanding":1}}"#))
        state.accept(try tftFixture(TFTResult.self, #"{"gameId":700,"localPlayer":{"ffaStanding":0}}"#))
        state.accept(try tftFixture(TFTResult.self, #"{"gameId":700,"localPlayer":{}}"#))
        #expect(state.lastResult == nil)
        state.accept(result)
        #expect(state.lastResult?.placement == 3)
        #expect(state.lastResult?.localPlayer.boardPieces?.first?.items?.first?.name == "Example item")
        #expect(!state.wantsResult)
        state.update(session: nil, phase: .lobby)
        #expect(state.gameID == nil)
        state.update(session: nil, phase: .endOfGame)
        #expect(!state.wantsResult)
    }

    @Test func optionalDetailsCannotInvalidatePlacementOrSubstituteAnOpponent() throws {
        let missing = try tftFixture(TFTResult.self, #"{"gameId":700,"localPlayer":{"ffaStanding":5,"boardPieces":false}}"#)
        #expect(missing.placement == 5)
        #expect(missing.localPlayer.boardPieces == nil)
        let changed = try tftFixture(TFTResult.self, #"{"gameId":700,"localPlayer":{"ffaStanding":1,"boardPieces":[{"name":"Sample","items":[42]}]}}"#)
        #expect(changed.placement == 1)
        #expect(changed.localPlayer.boardPieces?.first?.name == "Sample")
        #expect(changed.localPlayer.boardPieces?.first?.items == nil)
        let opponent = try? tftFixture(TFTResult.self, #"{"gameId":700,"localPlayer":{"ffaStanding":4,"isLocalPlayer":false}}"#)
        #expect(opponent == nil)
    }

    @Test @MainActor func attachingMidGameWaitsForModeAndResumesLeagueAfterTFT() async throws {
        let client = TFTClientFixture()
        try await client.set(tftInProgress)
        let live = ScriptedLive([])
        let coordinator = Coordinator(store: makeTempStore(), dataDragon: nil, makeClient: { client },
                                      live: live, buildSource: nil, clock: FastClock())
        coordinator.start()
        defer { coordinator.stop() }
        coordinator.leagueProcessChanged(clientRunning: true, gameRunning: true)
        for _ in 0..<500 where !coordinator.tft.active { try await Task.sleep(for: .milliseconds(2)) }
        #expect(coordinator.tft.active)
        #expect(live.calls == 0)
        try await client.set(#"{"phase":"InProgress","gameData":{"queue":{"gameMode":"CLASSIC"},"gameId":701}}"#)
        for _ in 0..<500 where live.calls == 0 { try await Task.sleep(for: .milliseconds(2)) }
        #expect(!coordinator.tft.active)
        #expect(live.calls > 0)
    }

    @Test @MainActor func tftDoesNotStartLeagueGameOrRecordAResult() async throws {
        let client = TFTClientFixture()
        try await client.set(tftInProgress)
        let live = ScriptedLive([])
        let coordinator = Coordinator(store: makeTempStore(), dataDragon: nil, makeClient: { client },
                                      live: live, buildSource: nil, clock: FastClock())
        coordinator.start()
        defer { coordinator.stop() }
        coordinator.leagueProcessChanged(clientRunning: true, gameRunning: false)
        for _ in 0..<500 where !coordinator.tft.active { try await Task.sleep(for: .milliseconds(2)) }
        #expect(coordinator.tft.phase == .inProgress)
        coordinator.leagueProcessChanged(clientRunning: true, gameRunning: true)
        try await client.set(#"{"phase":"EndOfGame","gameData":{"queue":{"gameMode":"TFT"},"gameId":700}}"#)
        for _ in 0..<500 where coordinator.tft.lastResult == nil { try await Task.sleep(for: .milliseconds(2)) }
        #expect(coordinator.tft.lastResult?.placement == 3)
        #expect(coordinator.records.isEmpty)
        #expect(live.calls == 0)
        #expect(await client.leagueCalls == 0)
        coordinator.leagueProcessChanged(clientRunning: true, gameRunning: false)
        try await client.set(#"{"phase":"Lobby","gameData":{"queue":{"gameMode":"CLASSIC"}}}"#)
        for _ in 0..<500 where coordinator.tft.active { try await Task.sleep(for: .milliseconds(2)) }
        #expect(!coordinator.tft.active)
        #expect(coordinator.phase == .client(.lobby))
        coordinator.leagueProcessChanged(clientRunning: false, gameRunning: false)
        #expect(coordinator.tft.lastResult == nil)
    }
}

@Test @MainActor func unsupportedQueueNotifiesButNeverAcceptsAndKiwiIsSupported() async throws {
    for mode in ["KIWI","NEW_MODE"] {
        let client = TFTClientFixture()
        let c = Coordinator(store:makeTempStore(),dataDragon:nil,makeClient:{ client },
                            live:ScriptedLive([]),buildSource:nil,clock:FastClock())
        c.start()
        defer { c.stop() }
        await c.waitForSettings()
        var settings = c.settings
        settings.autoAccept = true
        c.updateSettings(settings)
        var notices = [Bool]()
        c.onMatchFound = { notices.append($0) }
        try await client.set("{\"phase\":\"ReadyCheck\",\"gameData\":{\"queue\":{\"gameMode\":\"\(mode)\"}}}")
        await c.handleMatchmaking(.readyCheck,client:client)
        #expect(await client.accepted == (mode == "KIWI" ? 1 : 0))
        #expect(notices == [mode == "KIWI"])
    }
}
