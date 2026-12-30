import Testing
@testable import CompanionCore

@Test func aStallHidesTheRetainedSnapshotUntilLiveRecovery() {
    let last = LiveGameSnapshot(gameData: GameData(gameMode: "CLASSIC", gameTime: 450, mapNumber: 11))
    let feed = [ConnectionState.connected, .unavailable, .waiting, .connected].map {
        OverlayVisibility.feed(phase: .inGame, status: $0, snapshot: last)
    }
    #expect(feed == [.live, .stalled, .stalled, .live])
    #expect(OverlayVisibility.feed(phase: .postGame, status: .unavailable, snapshot: last) == .inactive)
    #expect(OverlayVisibility.feed(phase: .inGame, status: .connected, snapshot: nil) == .inactive)
}

@Test func settingsPreviewsStopWhenEnteringADraftOrGame() {
    func allowed(_ phase: AppPhase) -> Bool {
        OverlayVisibility.canPreview(phase: phase, tftActive: false)
    }
    #expect(allowed(.asleep))
    #expect(allowed(.client(.lobby)))
    #expect(!allowed(.client(.champSelect)))
    #expect(!allowed(.client(.gameStart)))
    #expect(!allowed(.client(.inProgress)))
    #expect(!allowed(.client(.reconnect)))
    #expect(!allowed(.inGame))
    #expect(!OverlayVisibility.canPreview(phase: .client(.none), tftActive: true))
}

private struct EmptyOverlayAdvice: ChampSelectAdviceSource {
    func advice(championID: String, role: Role) async -> ChampionAdvice? { nil }
    func matchupTip(championID: String, championName: String, opponentID: String, opponentName: String,
                    role: Role) async -> MatchupTip? { nil }
}

@MainActor @Test func aRealSessionReplacesSampleAdviceBeforeTheBannerCloses() throws {
    let advisor = ChampSelectAdvisor()
    func sample() {
        advisor.showPreview(advice: ChampionAdvice(runes: nil), champion: "Ahri", role: .mid,
                            matchup: MatchupTip(verdict: .even, opponent: "Zed", tip: nil), championID: "Ahri")
    }
    sample()
    let snapshot = LiveGameSnapshot(gameData: GameData(gameMode: "CLASSIC", gameTime: 450, mapNumber: 11))
    advisor.inGame(snapshot, env: .init(source: nil, catalog: nil, enabled: false, sleep: { _ in }))
    #expect(advisor.myChampionID == nil && advisor.matchup == nil && advisor.advice == nil)

    sample()
    let (_, champions) = try #require(Coordinator.bundledCatalogs())
    advisor.champSelect(ChampSelectInfo(championKey: 222, role: .adc, isDraft: true),
                        env: .init(source: EmptyOverlayAdvice(), catalog: champions, enabled: true, sleep: { _ in }))
    advisor.endPreview()
    #expect(advisor.myChampionID == "Jinx")
    #expect(advisor.enemyName == nil && advisor.matchup == nil)
    advisor.reset()
}
