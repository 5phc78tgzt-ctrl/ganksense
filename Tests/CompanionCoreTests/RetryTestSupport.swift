// foundation only, never testing: see coordinatortestsupport.swift.
import Foundation
import Synchronization
@testable import CompanionCore

/// draft champ select: I hover jinx bottom, the enemy bot laner is caitlyn.
func draftAgainstCaitlyn() -> ChampSelectInfo? {
    LCUClient.decodeChampSelect(Data(#"""
    {"localPlayerCellId": 0, "benchEnabled": false, "bans": {"myTeamBans": [], "theirTeamBans": []},
     "theirTeam": [{"cellId": 5, "championId": 51, "assignedPosition": "bottom"}],
     "myTeam": [{"cellId": 0, "championId": 222, "championPickIntent": 0, "assignedPosition": "bottom"}]}
    """#.utf8))
}

func retryChampions() throws -> ChampionCatalog {
    try ChampionCatalog.decode(loadFixtureData("champion_all"), version: "t")
}

/// op.gg that fails the first `failures` requests of each kind.
final class FlakyAdvice: ChampSelectAdviceSource, Sendable {
    private let failures: Int
    private let counts = Mutex((advice: 0, matchup: 0))
    init(failures: Int) { self.failures = failures }
    var adviceRequests: Int { counts.withLock { $0.advice } }
    var matchupRequests: Int { counts.withLock { $0.matchup } }

    func advice(championID: String, role: Role) async -> ChampionAdvice? {
        let n = counts.withLock { $0.advice += 1; return $0.advice }
        return n > failures ? ChampionAdvice(runes: nil, spellNames: ["Flash"]) : nil
    }
    func matchupTip(championID: String, championName: String, opponentID: String, opponentName: String,
                    role: Role) async -> MatchupTip? {
        let n = counts.withLock { $0.matchup += 1; return $0.matchup }
        return n > failures ? MatchupTip(verdict: .even, opponent: opponentName, tip: "") : nil
    }
}

/// a roster of two whose second player never gets a rank.
struct HalfRankedScout: ScoutSource {
    func scoutRoster() async -> ScoutRoster? {
        scoutRoster(#"""
        {"gameData": {"teamOne": [{"puuid": "a", "championId": 222}], "teamTwo": [{"puuid": "b", "championId": 51}]}}
        """#, me: "a")
    }
    private func scoutRoster(_ json: String, me: String) -> ScoutRoster? {
        LCUClient.decodeScoutRoster(Data(json.utf8), mePuuid: me, region: "EUW")
    }
    func scoutRank(puuid: String) async -> ScoutRank? { puuid == "a" ? .unranked : nil }
    func scoutHistory(puuid: String) async -> [MatchSummary]? { nil }
}
