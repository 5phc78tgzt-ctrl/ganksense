import Testing
@testable import CompanionCore

@Suite struct GameReviewTests {
    private let game = ClientResult(gameID: 22, championKey: 222, queue: 420, role: .adc, win: true, score: nil)

    @Test func endBlockNeedsTheSameGameAndSummoner() throws {
        let data = payload(#"""
        {"gameId":22,"gameLength":1800,"summonerId":7,
         "teams":[{"isPlayerTeam":true,"isWinningTeam":true,"players":[
            {"summonerId":5,"championId":50},{"summonerId":7,"championId":222,"selectedPosition":"BOTTOM",
             "stats":{"CHAMPIONS_KILLED":1,"NUM_DEATHS":0,"ASSISTS":4,"MINIONS_KILLED":180,"NEUTRAL_MINIONS_KILLED":7}}]}]}
        """#)
        let result = try #require(LCUClient.decodeEnd(data, gameID: 22, championKey: 222, duration: 1801, queue: 420))
        #expect(result.score?.kda == "1/0/4")
        #expect(result.score?.cs == 187)
        #expect(result.win == true)
        #expect(result.role == .adc)
        #expect(LCUClient.decodeEnd(data, gameID: 23, championKey: 222, duration: 1800, queue: 420) == nil)
        #expect(LCUClient.decodeEnd(data, gameID: 22, championKey: 50, duration: 1800, queue: 420) == nil)
    }

    @Test func delayedScoreFallsBackToOwnHistoryRowOnly() {
        let data = payload(#"""
        {"games":{"games":[{"gameId":22,"gameCreation":1700000000000,"gameDuration":1820,
         "participantIdentities":[{"participantId":2,"player":{"summonerId":7}}],
         "participants":[{"participantId":1,"championId":222,"stats":{"win":false}},
                         {"participantId":2,"championId":222,"stats":{"win":true,"kills":1,
                          "deaths":2,"assists":3,"totalMinionsKilled":222}}]}]}}
        """#)
        let result = LCUClient.decodeRecentResult(data, record: sampleRecord(), championKey: 222, puuid: nil, summonerID: 7)
        #expect(result?.win == true)
        #expect(result?.score?.cs == 222)
        #expect(LCUClient.decodeRecentResult(data, record: sampleRecord(), championKey: 222,
                                             puuid: nil, summonerID: 8) == nil)
    }

    @Test func lpChangeMustMatchGameAndQueue() {
        let wrong = payload(#"{"gameId":21,"leaguePointsDelta":-15}"#)
        let right = payload(#"{"gameId":22,"leaguePointsDelta":22}"#)
        let stats = payload(#"{"queueMap":{"RANKED_SOLO_5x5":{"leaguePoints":58,"tier":"GOLD","division":"II"}}}"#)
        #expect(LCUClient.decodeRank(delta: wrong, current: stats, game: game)?.change == nil)
        #expect(LCUClient.decodeRank(delta: right, current: stats, game: game)?.change == 22)
        #expect(LCUClient.decodeRank(delta: right, current: stats, game: game)?.points == 58)
    }

    @Test func timelineOnlyKeepsOwnLocationsAndDerivedLaneStats() throws {
        let details = payload(#"""
        {"gameId":22,"participantIdentities":[{"participantId":2,"player":{"puuid":"private"}}],
         "participants":[{"participantId":1,"teamId":100,"teamPosition":"UTILITY"},
                         {"participantId":2,"teamId":100,"championId":222,"teamPosition":"BOTTOM"},
                         {"participantId":7,"teamId":200,"timeline":{"lane":"BOTTOM","role":"DUO_CARRY"}}]}
        """#)
        let data = payload(#"""
        {"frames":[{"timestamp":600040,"participantFrames":{
            "2":{"totalGold":4400,"xp":3200,"minionsKilled":62,"jungleMinionsKilled":2},
            "7":{"totalGold":4500,"xp":3000,"position":{"x":9999,"y":5000}}},
           "events":[{"type":"CHAMPION_KILL","victimId":2,"timestamp":550100,"position":{"x":1450,"y":2750}},
                     {"type":"CHAMPION_KILL","victimId":7,"timestamp":555000,"position":{"x":9999,"y":5000}}]}]}
        """#)
        let result = try #require(LCUClient.decodeTimeline(data, details: details, puuid: "private", game: game))
        #expect(result.cs == [10: 64])
        #expect(result.timeline.lane.first?.gold == -100)
        #expect(result.timeline.lane.first?.xp == 200)
        #expect(result.timeline.deaths == [.init(seconds: 550.1, x: 1450, y: 2750)])
        #expect(!jsonString(result.timeline).contains("private"))
        #expect(!jsonString(result.timeline).contains("9999"))
        #expect(LCUClient.decodeTimeline(data, details: details, puuid: "wrong", game: game) == nil)
    }

    @Test func deathlessReviewUsesPriorGamesOnly() {
        var record = sampleRecord()
        record.deaths = []
        record.score = Scoreline(kills: 2, deaths: 0, assists: 3, cs: 222)
        record.checkpoints = [10: .init(cs: 62, gold: nil)]
        let history = (0..<5).map { i in
            var past = sampleRecord(id: "\(i)")
            past.date = record.date.addingTimeInterval(-3600 * Double(i + 1))
            past.checkpoints = [10: .init(cs: 70, gold: nil)]
            return past
        }
        let findings = GameReview.findings(for: record, history: history + [record])
        #expect(findings.count == 3)
        #expect(findings[0].contains("70.0 (5 games)"))
        #expect(ReviewLifecycle.latestReviewable(in: history + [record]) == record)
        #expect(GameReview.nextGoal(records: [record], settings: Settings()).preset == .csAt10)
    }

    @MainActor @Test func delayedTimelineUpdatesTheSameReviewAfterTheScore() async {
        let loader = ReviewLoader()
        var updates: [GameRecord] = []
        let client = DelayedReviewClient()
        loader.load(sampleRecord(), championKey: 222, client: client, sleep: { _ in }) {
            updates.append($0)
        }
        for _ in 0..<100 where updates.count < 3 { try? await Task.sleep(for: .milliseconds(2)) }
        #expect(updates.count == 3)
        #expect(updates.first?.score?.cs == 182)
        #expect(updates.first?.timeline == nil)
        #expect(updates.last?.checkpoints?[10]?.cs == 69)
        #expect(updates.last?.rank?.change == 20)
        #expect(Set(updates.map(\.id)).count == 1)
        var edited = sampleRecord()
        edited.setNote("Hold the wave")
        let enriched = updates.last?.enriching([edited])
        #expect(enriched?.note == "Hold the wave")
        #expect(enriched?.checkpoints?[10]?.cs == 69)
        edited.setNote("")
        #expect(enriched?.enriching([edited])?.note == nil)
        #expect(enriched?.enriching([]) == nil)
        #expect(await client.calls == 2)
        loader.cancel()
    }
}
