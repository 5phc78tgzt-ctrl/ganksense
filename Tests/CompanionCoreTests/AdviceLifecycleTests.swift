import Testing
@testable import CompanionCore

private struct SwapAdvice: ChampSelectAdviceSource {
    func advice(championID: String, role: Role) async -> ChampionAdvice? { nil }
    func matchupTip(championID: String, championName: String, opponentID: String, opponentName: String,
                    role: Role) async -> MatchupTip? { nil }
}

@Test @MainActor func liveOpponentReplacesDraftMatchup() throws {
    let advisor = ChampSelectAdvisor()
    let catalog = try #require(Coordinator.bundledCatalogs()?.1)
    let env = ChampSelectAdvisor.Env(source: SwapAdvice(), catalog: catalog, enabled: true,
                                     sleep: { try await Task.sleep(for: $0) })
    defer { advisor.reset() }
    advisor.champSelect(ChampSelectInfo(championKey: 222, role: .adc, enemyLaner: 22, isDraft: true), env: env)
    #expect(advisor.enemyID == "Ashe")
    advisor.leftChampSelect(keepMatchup: true)
    var live = goalSnapshot(time: 100)
    live.allPlayers[0].position = "MIDDLE"
    live.allPlayers[2].position = "MIDDLE"
    advisor.inGame(live, env: env)
    #expect(advisor.enemyID == "Zed")
    #expect(!advisor.enemyInferred)
    live.allPlayers.append(live.allPlayers[2])
    advisor.inGame(live, env: env)
    #expect(advisor.enemyID == nil)
    #expect(advisor.matchup == nil)
}

@Test @MainActor func turningOffOnlineBuildsClearsDraftAdvice() throws {
    let coordinator = Coordinator(store: makeTempStore(), dataDragon: nil, makeClient: { nil },
                                  live: ControlledLive(), buildSource: nil)
    var settings = coordinator.settings
    settings.useOPGG = true
    coordinator.updateSettings(settings)
    let env = ChampSelectAdvisor.Env(source: SwapAdvice(), catalog: try #require(Coordinator.bundledCatalogs()?.1),
                                     enabled: true, sleep: { try await Task.sleep(for: $0) })
    coordinator.advisor.champSelect(ChampSelectInfo(championKey: 222, role: .adc, enemyLaner: 22, isDraft: true), env: env)
    #expect(coordinator.advisor.enemyID != nil)
    settings.useOPGG = false
    coordinator.updateSettings(settings)
    #expect(coordinator.advisor.enemyID == nil)
    #expect(coordinator.advisor.matchup == nil)
    #expect(coordinator.scout.pools.isEmpty)
}
