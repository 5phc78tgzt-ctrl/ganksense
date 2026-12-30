// foundation only, never testing: see coordinatortestsupport.swift.
import Foundation
@testable import CompanionCore

/// draft champ select: I hover jinx (222) bottom, my mid laner plans zed (238).
func draftWithTeammateHover() -> ChampSelectInfo? {
    LCUClient.decodeChampSelect(Data(#"""
    {"localPlayerCellId": 0, "benchEnabled": false, "bans": {"myTeamBans": [], "theirTeamBans": []}, "theirTeam": [],
     "myTeam": [{"cellId": 0, "championId": 0, "championPickIntent": 222, "assignedPosition": "bottom"},
                {"cellId": 1, "championId": 0, "championPickIntent": 238, "assignedPosition": "middle"}]}
    """#.utf8))
}

struct FixedCounters: ChampSelectAdviceSource {
    var keys: [Int]
    func advice(championID: String, role: Role) async -> ChampionAdvice? {
        ChampionAdvice(runes: nil, counters: keys.map { CounterPick(championKey: $0, name: "\($0)", winRate: 0.55, play: 900) })
    }
    func matchupTip(championID: String, championName: String, opponentID: String, opponentName: String,
                    role: Role) async -> MatchupTip? { nil }
}

func bundledChampions() throws -> ChampionCatalog {
    try ChampionCatalog.decode(loadFixtureData("champion_all"), version: "t")
}
