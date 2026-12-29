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
