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

private actor DelayedTips: ChampSelectAdviceSource {
    private(set) var requests = [String]()
    private var held: CheckedContinuation<Void, Never>?
    func advice(championID: String, role: Role) async -> ChampionAdvice? { nil }
    func matchupTip(championID: String, championName: String, opponentID: String, opponentName: String,
                    role: Role) async -> MatchupTip? {
        requests.append(opponentID)
        if requests.count == 1 { await withCheckedContinuation { held = $0 } }
        return MatchupTip(verdict: .even, opponent: opponentName, tip: role.rawValue)
    }

    func release() {
        held?.resume()
        held = nil
    }
}

@MainActor @Test func sameRoleSwapRejectsLateTipsAndDeduplicatesUpdates() async throws {
    let source = DelayedTips()
    let advisor = ChampSelectAdvisor()
    let env = ChampSelectAdvisor.Env(source: source, catalog: try #require(Coordinator.bundledCatalogs()?.1),
                                     enabled: true, sleep: { try await Task.sleep(for: $0) })
    defer { advisor.reset() }
    var live = goalSnapshot(time: 100)
    live.allPlayers[0].position = "MIDDLE"
    live.allPlayers[2].position = "MIDDLE"
    advisor.inGame(live, env: env)
    for _ in 0..<500 where await source.requests.isEmpty { try await Task.sleep(for: .milliseconds(2)) }
    #expect(await source.requests == ["Zed"])
    live.allPlayers[2].championName = "Ashe"
    advisor.inGame(live, env: env)
    advisor.inGame(live, env: env)
    for _ in 0..<500 where advisor.matchup == nil { try await Task.sleep(for: .milliseconds(2)) }
    await source.release()
    await Task.yield()
    #expect(await source.requests == ["Zed", "Ashe"])
    #expect(advisor.matchup?.opponent == "Ashe")
    live.allPlayers[2].position = nil
    advisor.inGame(live, env: env)
    #expect(advisor.enemyID == nil)
    #expect(advisor.matchup == nil)
}

@MainActor @Test func optOutBeforeQueuedRequestAndResumeWithSameLiveFrame() async throws {
    let source = DelayedTips()
    let advisor = ChampSelectAdvisor()
    var env = ChampSelectAdvisor.Env(source: source, catalog: try #require(Coordinator.bundledCatalogs()?.1),
                                     enabled: true, sleep: { try await Task.sleep(for: $0) })
    var live = goalSnapshot(time: 100)
    live.allPlayers[0].position = "MIDDLE"
    live.allPlayers[2].position = "MIDDLE"
    advisor.inGame(live, env: env)
    advisor.reset()
    env.enabled = false
    advisor.inGame(live, env: env)
    await Task.yield()
    #expect(await source.requests.isEmpty)
    env.enabled = true
    advisor.inGame(live, env: env)
    for _ in 0..<500 where await source.requests.isEmpty { try await Task.sleep(for: .milliseconds(2)) }
    advisor.reset()
    await source.release()
    await Task.yield()
    #expect(await source.requests == ["Zed"])
    #expect(advisor.matchup == nil)
}
