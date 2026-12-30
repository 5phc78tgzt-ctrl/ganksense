import Foundation
import Testing
@testable import CompanionCore

struct DraftCounterTests {
    @Test func bannedIntentIsNotAPick() throws {
        let session = try #require(LCUClient.decodeChampSelect(Data(#"""
        {"localPlayerCellId":0,"bans":{"theirTeamBans":[222]},
        "myTeam":[{"cellId":0,"championPickIntent":222,"assignedPosition":"bottom"}],
        "theirTeam":[{"cellId":5,"championId":51,"assignedPosition":"bottom"}]}
        """#.utf8)))
        #expect(session.championKey == nil)
        #expect(session.enemyLaner == 51)
        #expect(session.step == .pick)
    }
}

private actor EnemyAdvice: ChampSelectAdviceSource {
    var requests: [String] = []
    func advice(championID: String, role: Role) async -> ChampionAdvice? {
        requests.append(championID)
        return ChampionAdvice(runes: nil, counters: [222, 222, 22, 51, 999999, 67].map {
            CounterPick(championKey: $0, name: "untrusted", winRate: 0.53, play: $0 == 67 ? 105 : 500)
        })
    }
    func matchupTip(championID: String, championName: String, opponentID: String,
                    opponentName: String, role: Role) async -> MatchupTip? { nil }
}

extension DraftCounterTests {
    @MainActor @Test func opponentDrivesTheListWithoutHoverAndAfterBan() async throws {
        let catalog = try retryChampions()
        let source = EnemyAdvice()
        let env = ChampSelectAdvisor.Env(source: source, catalog: catalog, enabled: true, sleep: { _ in })
        var info = try #require(draftAgainstCaitlyn())
        info.championKey = nil
        info.step = .pick
        info.unavailable = [51]
        let counters = DraftCounters()
        counters.update(info, chosen: nil, env: env)
        await counters.task?.value
        #expect(counters.options.map(\.name) == ["Jinx", "Ashe"])
        info.championKey = 222
        counters.update(info, chosen: 51, env: env)
        info.championKey = nil
        info.unavailable.insert(222)
        counters.update(info, chosen: nil, env: env)
        #expect(counters.options.map(\.name) == ["Ashe"])
        info.allies = [22]
        counters.update(info, chosen: nil, env: env)
        #expect(counters.options.isEmpty)
        #expect(await source.requests == ["Caitlyn"])
        info.enemyLaner = nil
        info.enemyPicks = [51]
        counters.update(info, chosen: nil, env: env)
        #expect(counters.estimated)
        info.enemyPicks = [51, 67]
        counters.update(info, chosen: nil, env: env)
        #expect(counters.opponent == nil)
        info.step = .finish
        counters.update(info, chosen: 51, env: env)
        #expect(counters.opponent == nil)
    }
}

extension DraftCounterTests {
    @Test func stalePositivePickAfterBanDoesNotEndDraft() throws {
        let session = try #require(LCUClient.decodeChampSelect(Data(#"""
        {"localPlayerCellId":0,"bans":{"myTeamBans":[222]},
        "myTeam":[{"cellId":0,"championId":222,"assignedPosition":"bottom"}],
        "theirTeam":[{"cellId":5,"championId":51,"assignedPosition":"bottom"}]}
        """#.utf8)))
        #expect(session.championKey == nil)
        #expect(session.step == .pick)
    }
}
