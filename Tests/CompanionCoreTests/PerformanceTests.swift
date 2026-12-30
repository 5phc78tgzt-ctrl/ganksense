import Testing
@testable import CompanionCore

@Test func tierBenchmarkRequiresCorrectScopeAndUnits() throws {
    #expect(TierPace.above("platinum") == "EMERALD")
    #expect(TierPace.above("EMERALD") == "DIAMOND")
    #expect(TierPace.above("CHALLENGER") == nil)
    #expect(TierPace.above("UNRANKED") == nil)
    let data = payload(#"""
    {"rankTier":"GOLD","position":"BOTTOM","queueType":"rank5solo",
     "stats":{"csPerMinute":8,"GOLD_PER_MINUTE":425,"totalTimeCrowdControlDealt":21,
              "timeCCingOthersPerMinute":0.45,"visionScorePerMinute":true}}
    """#)
    let pace = try #require(LCUClient.decodePace(data, role: .adc, queue: 420, tier: "GOLD"))
    #expect(pace.cs == 8 && pace.gold == 425 && pace.cc == 0.45 && pace.vision == nil)
    #expect(LCUClient.decodePace(data, role: .top, queue: 420, tier: "GOLD") == nil)
    #expect(LCUClient.decodePace(data, role: .adc, queue: 440, tier: "GOLD") == nil)
    #expect(LCUClient.decodePace(data, role: .adc, queue: 420, tier: "BRONZE") == nil)
    var record = sampleRecord()
    record.role = .adc
    record.durationSec = 1800
    record.queueID = 420
    record.tierPace = pace
    record.score = LCUClient.scoreline(["kills": 1, "deaths": 1, "assists": 3, "totalMinionsKilled": 180,
                                        "goldEarned": 12000, "timeCCingOthers": 15, "visionScore": 33])
    let report = try #require(Performance.review(record, history: []))
    #expect(report.reference.contains("Gold ADC"))
    #expect(report.rows.map(\.current) == ["6.00", "400", "0.50", "1.10"])
    #expect(report.tip?.contains("20 CS") == true)
    record.role = .support
    let fallback = try #require(Performance.review(record, history: []))
    #expect(fallback.rows.allSatisfy { $0.target == nil })
    #expect(fallback.tip == nil)
}

@Test func noCCValueWithoutAConfirmedTimeAndNoMatchingOpponentGuess() throws {
    let own = LCUClient.scoreline(["CHAMPIONS_KILLED": 1,"NUM_DEATHS": 2,"ASSISTS": 5,"MINIONS_KILLED": 70,
                                  "TOTAL_TIME_CROWD_CONTROL_DEALT": 400,"GOLD_EARNED": 6010])
    #expect(own?.ccSeconds == nil && own?.goldEarned == 6010)
    var s = try loadSnapshot("allgamedata_midgame")
    s.allPlayers = Array(s.allPlayers.prefix(1))
    s.allPlayers.append(Player(championName: "Ashe", team: .chaos, scores: Scores(creepScore: 90), position: "BOTTOM"))
    #expect(Performance.live(s, target: nil)?.contains("Ashe") == true)
    s.allPlayers.append(s.allPlayers[1])
    #expect(Performance.live(s, target: nil) == nil)
}

@Test func localTierSampleIsScopedAnonymizedAndNeverBasedOnOnePlayer() throws {
    let board = ScoutBoard(teams: [ScoutTeam(title: "Blue", players: [
        ScoutPlayer(id: "me", championKey: 222, gameName: "", tagLine: "", puuid: "me", isMe: true, rank: .init(tier: "GOLD")),
        ScoutPlayer(id: "a", championKey: 11, gameName: "", tagLine: "", puuid: "a", rank: .init(tier: "PLATINUM")),
        ScoutPlayer(id: "b", championKey: 22, gameName: "", tagLine: "", puuid: "b", rank: .init(tier: "PLATINUM")),
        ScoutPlayer(id: "c", championKey: 33, gameName: "", tagLine: "", puuid: "c", rank: .init(tier: "DIAMOND"))
    ])])
    let data = payload(#"""
    {"games":{"games":[{"gameId":2,"gameCreation":1700000000000,"gameDuration":1800,"queueId":420,
      "participants":[{"participantId":2,"teamPosition":"BOTTOM","championId":50,
       "stats":{"win":true,"kills":1,"deaths":0,"assists":3,"totalMinionsKilled":210,"goldEarned":12600,
                "timeCCingOthers":15,"visionScore":30}}]}]}}
    """#)
    let seed = try #require(LCUClient.scoutSamples(data, puuid: "a").first)
    let games = (1...6).map { id in
        var sample = seed
        sample.gameId = id
        return sample
    }
    #expect(!jsonString(seed).contains("12600"))
    #expect(TierPace.samples(board: board, histories: ["a": games, "c": games]).isEmpty)
    let sample = try #require(TierPace.samples(board: board, histories: ["a": games, "b": [seed, seed]])[.adc])
    #expect(sample.cs == 7 && sample.cc == 0.5 && sample.gold == 420 && sample.vision == 1)
    #expect(sample.sampleSize == 7 && sample.playerCount == 2 && sample.tier == "PLATINUM")
    #expect(!jsonString(sample).contains("puuid"))
}
