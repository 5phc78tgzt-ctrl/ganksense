import Testing
@testable import CompanionCore

private actor PaceFixture: ClientSource, PaceSource {
    private(set) var calls = 0

    func phase() -> GameflowPhase { .inProgress }
    func champSelect() -> ChampSelectInfo? { nil }
    func recentMatches(count: Int) -> [MatchSummary] { [] }
    func paceQueue() -> Int? { 420 }
    func nextTierPace(role: Role, queue: Int, tier: String?) -> TierPace? {
        calls += 1
        guard calls > 1 else { return nil }
        return TierPace(queue: queue, role: role, tier: "GOLD", cs: 8, gold: nil, cc: nil, vision: nil)
    }
}

@Suite struct PaceTimelineTests {
    private func game(_ n: Int = 0) -> GameRecord {
        var record = sampleRecord(id: "\(n)")
        record.date = record.date.addingTimeInterval(-3600 * Double(n))
        record.queueID = 420
        record.paceMinutes = [10: PaceSample(cs: 78, gold: nil, vision: 7),
                              11: PaceSample(cs: 86, gold: nil, vision: 9),
                              13: PaceSample(cs: 100, gold: nil, vision: 9)]
        return record
    }

    private func snapshot(_ seconds: Int = 600) throws -> LiveGameSnapshot {
        try decodeSnapshot(json: """
        {"gameData":{"mapNumber":11,"gameMode":"CLASSIC","gameTime":\(seconds)},
          "activePlayer":{"riotId":"local#1","currentGold":508},
          "allPlayers":[{"championName":"Jinx","riotId":"local#1","position":"BOTTOM","team":"ORDER",
            "scores":{"creepScore":68,"wardScore":5.6},"items":[{"itemID":1,"count":1}]}]}
        """)
    }

    @Test func queueMustBelongToAnActiveGame() {
        let active = payload(#"{"phase":"InProgress","gameData":{"queue":{"id":420}}}"#)
        let previous = payload(#"{"phase":"EndOfGame","gameData":{"queue":{"id":420}}}"#)
        #expect(LCUClient.decodePaceQueue(active) == 420)
        #expect(LCUClient.decodePaceQueue(previous) == nil)
    }

    @Test func partialTierAndMissingGoldKeepIndependentTargets() throws {
        let history = (1...5).map(game)
        var practice = PracticeRates()
        practice.gold = 390
        let tier = TierPace(queue: 420, role: .adc, tier: "GOLD", cs: nil, gold: nil, cc: nil, vision: 0.6)
        let pace = try #require(LivePace.make(try snapshot(), queue: 420, tier: tier, catalog: nil,
                                              records: history, rates: ["adc": practice]))
        #expect(pace.rows.map(\.target) == [78, 3900, 6])
        #expect(pace.rows.map(\.source) == ["You · 5", "Practice", "Gold"])
        #expect(pace.rows.map(\.gap) == [-10, nil, -1])
        #expect(pace.mixed)
        var legacy = history
        for index in legacy.indices {
            legacy[index].paceMinutes = nil
            legacy[index].checkpoints = [10: .init(cs: 78, gold: nil)]
        }
        let fallback = try #require(LivePace.make(try snapshot(), queue: 420, tier: nil, catalog: nil,
                                                  records: legacy, rates: [:]))
        #expect(fallback.rows.first?.target == 78)
        #expect(fallback.rows.last?.metric == "Vision")
        let interpolated = PaceMetric.vision.average(history, seconds: 630)
        #expect(interpolated?.target == 8)
        #expect(PaceMetric.vision.average(history, seconds: 690) == nil)
    }

    @Test func timelineExcludesFutureRemakesMismatchesAndLeavesGaps() throws {
        var current = game()
        current.tierPace = TierPace(queue: 420, role: .adc, tier: "GOLD", cs: 8, gold: 400, cc: nil, vision: nil)
        var flex = game(7), support = game(8), remake = game(9)
        flex.queueID = 440
        support.role = .support
        remake.isVoid = true
        let records = [remake, support, flex] + (1...5).map(game) + [current, game(-1)]
        let chart = try #require(PaceTimeline.review(current, history: records))
        let cs = try #require(chart.series.first)
        #expect(cs.actual.map(\.minute) == [10, 11, 13])
        #expect(cs.actual.map(\.segment) == [10, 10, 13])
        #expect(cs.previous.map(\.sampleSize) == [5, 5, 5])
        #expect(cs.previous.map(\.minute) == [10, 11, 13])
        #expect(cs.projected.last?.value == 104)
        #expect(chart.series.map(\.metric) == [.cs, .vision])
        #expect(chart.series.last?.projected.isEmpty == true)
        current.role = .top
        let changed = try #require(PaceTimeline.review(current, history: records))
        #expect(changed.tierLabel == nil && changed.series.first?.previous.isEmpty == true)
        #expect(PaceTimeline.review(remake, history: records) == nil)
    }

    @Test @MainActor func missingInventoryCanRecoverAndPartialScoreDoesNotCreateKDA() throws {
        let session = GameSession(id: "test", startDate: game().date, champion: "Jinx",
                                  role: .adc, rosterKey: "test", gameTime: 0)
        let partial = try decodeSnapshot(json: """
        {"gameData":{"mapNumber":11,"gameMode":"CLASSIC","gameTime":600},
          "activePlayer":{"riotId":"local#1","currentGold":508},
          "allPlayers":[{"championName":"Jinx","riotId":"local#1","team":"ORDER","scores":{"creepScore":67}}]}
        """)
        session.ingest(partial, gameTime: 600, catalog: goldCatalog())
        #expect(session.paceMinutes[10] == PaceSample(cs: 67))
        let recovered = try snapshot(601)
        session.ingest(recovered, gameTime: 601, catalog: goldCatalog())
        #expect(session.paceMinutes[10] == PaceSample(cs: 67, gold: 3508, vision: 5))
        #expect(session.makeRecord(finalSnapshot: recovered, goal: nil, catalog: nil).score == nil)
    }

    @Test @MainActor func snapshotsStayLocalSurviveStorageAndOnlyFillMissingFields() async throws {
        let session = GameSession(id: "test", startDate: game().date, champion: "Jinx",
                                  role: .adc, rosterKey: "test", gameTime: 0)
        var s = try snapshot()
        s.allPlayers[0].hasCreepScore = false
        session.ingest(s, gameTime: 600, catalog: goldCatalog())
        #expect(session.paceMinutes[10] == PaceSample(cs: nil, gold: 3508, vision: 5))
        s.allPlayers[0].hasCreepScore = true
        s.allPlayers[0].scores.wardScore = 7
        session.ingest(s, gameTime: 603)
        session.ingest(s, gameTime: 666)
        session.ingest(s, gameTime: 720)
        let record = session.makeRecord(finalSnapshot: try snapshot(1200), goal: nil, catalog: nil)
        #expect(record.paceMinutes?[10] == PaceSample(cs: 68, gold: 3508, vision: 5))
        #expect(record.paceMinutes?[11] == nil)
        #expect(record.paceMinutes?[12]?.vision == 7)
        #expect(!jsonString(record).contains("local#1"))
        let store = makeTempStore()
        await store.append(record)
        await store.append(sampleRecord(id: "legacy"))
        let loaded = await Store(directory: store.directory).records()
        #expect(loaded.count == 2 && loaded.contains(record))
        #expect(loaded.first(where: { $0.id == "legacy" })?.paceMinutes == nil)
    }

    @Test func focusRanksDistinctMomentsAndSkipsUnsupportedGoals() {
        var record = game()
        record.tierPace = TierPace(queue: 420, role: .adc, tier: "GOLD", cs: 8, gold: 400, cc: nil, vision: 1)
        record.paceMinutes = [10: .init(cs: 60, gold: 3200, vision: 2), 15: .init(cs: 80, gold: 5500, vision: 10)]
        let focus = ReviewFocus.suggestions(for: record, timeline: PaceTimeline.review(record, history: []))
        #expect(focus.count == 3)
        #expect(focus.map(\.seconds) == [600, 655, 900])
        #expect(focus.first?.goal.contains("Vision 4") == true)
        #expect(focus.last?.goal.contains("CS 85") == true)
        record.role = .support
        record.deaths = []
        record.tierPace = TierPace(queue: 420, role: .support, tier: "GOLD", cs: 8, gold: nil, cc: nil, vision: nil)
        let support = ReviewFocus.suggestions(for: record, timeline: PaceTimeline.review(record, history: []))
        #expect(support.isEmpty)
        record.timeline = ReviewTimeline(lane: [.init(seconds: 600, gold: -900, xp: 0)])
        #expect(ReviewFocus.suggestions(for: record, timeline: nil).first?.goal.contains("450 gold") == true)
        record.isVoid = true
        #expect(ReviewFocus.suggestions(for: record, timeline: nil).isEmpty)
    }

    @Test func finalScoreUsesHistoryForMissingTierMetrics() throws {
        var record = game()
        record.tierPace = TierPace(queue: 420, role: .adc, tier: "GOLD", cs: 8, gold: nil, cc: nil, vision: nil)
        let score = Scoreline(kills: 1, deaths: 2, assists: 3, cs: 180, vision: 30)
        record.score = score
        let history = (1...5).map { i in
            var past = game(i)
            past.score = score
            past.durationSec = 1800
            return past
        }
        let report = try #require(Performance.review(record, history: history))
        #expect(report.rows.map(\.target) == ["8.00", "1.00"])
        #expect(report.reference.contains("Your history for Vision"))
    }

    @Test @MainActor func transientClientFailureRetriesAndClearsLiveChartOnIdentityLoss() async throws {
        let live = ControlledLive()
        let client = PaceFixture()
        let c = Coordinator(store: makeTempStore(), dataDragon: nil, makeClient: { client },
                            live: live, buildSource: nil, clock: FastClock())
        c.start()
        defer { c.stop() }
        await c.waitForSettings()
        live.set(.snap(try snapshot()))
        c.leagueProcessChanged(clientRunning: true, gameRunning: true)
        for _ in 0..<1000 where c.paceTimeline?.tierLabel == nil {
            try? await Task.sleep(for: .milliseconds(2))
        }
        #expect(await client.calls == 2)
        #expect(c.paceTimeline?.series.first?.projected.last?.value == 80)
        live.set(.notReady)
        for _ in 0..<100 where c.paceTimeline != nil { try? await Task.sleep(for: .milliseconds(2)) }
        #expect(c.paceTimeline == nil)
        var settings = c.settings
        settings.practiceRates["adc", default: PracticeRates()].gold = 350
        c.updateSettings(settings)
        #expect(c.paceTimeline == nil && c.livePace == nil)
        live.set(.snap(try snapshot()))
        for _ in 0..<100 where c.paceTimeline == nil { try? await Task.sleep(for: .milliseconds(2)) }
        #expect(c.paceTimeline?.series.first?.actual.first?.value == 68)
        #expect(c.livePace?.rows.first(where: { $0.metric == "Gold ≈" })?.target == 3500)
        #expect(await client.calls == 2)
    }
}
