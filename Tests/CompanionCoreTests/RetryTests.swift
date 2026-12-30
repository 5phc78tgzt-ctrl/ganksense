import Testing
@testable import CompanionCore

@MainActor
@Suite struct RetryTests {
    private func eventually(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<2000 where !condition() { try? await Task.sleep(for: .milliseconds(1)) }
        return condition()
    }

    private func champSelect(_ advisor: ChampSelectAdvisor, _ source: FlakyAdvice) throws {
        let info = try #require(draftAgainstCaitlyn())
        advisor.champSelect(info, env: .init(source: source, catalog: try retryChampions(), enabled: true, sleep: { _ in }))
    }

    @Test func aFailedRequestIsRepeated() async throws {
        let advisor = ChampSelectAdvisor(), source = FlakyAdvice(failures: 2)
        try champSelect(advisor, source)
        #expect(await eventually { advisor.advice != nil && advisor.matchup != nil })
        #expect(source.adviceRequests == 3 && source.matchupRequests == 3)
    }

    @Test func itGivesUpAndPollsDoNotStartOver() async throws {
        let advisor = ChampSelectAdvisor(), source = FlakyAdvice(failures: .max)
        let limit = ChampSelectAdvisor.retryDelays.count + 1
        try champSelect(advisor, source)
        #expect(await eventually { source.adviceRequests == limit && source.matchupRequests == limit })
        for _ in 0..<20 { try champSelect(advisor, source) }
        try await Task.sleep(for: .milliseconds(20))
        #expect(source.adviceRequests == limit && source.matchupRequests == limit)
        #expect(advisor.advice == nil && advisor.matchup == nil)
    }

    @Test func leavingChampSelectStopsTheRetries() async throws {
        let advisor = ChampSelectAdvisor(), source = FlakyAdvice(failures: .max)
        let info = try #require(draftAgainstCaitlyn())
        // the debounce passes, the first retry delay lasts until it is cancelled.
        advisor.champSelect(info, env: .init(source: source, catalog: try retryChampions(), enabled: true, sleep: {
            if $0 >= .seconds(2) { try await Task.sleep(for: .seconds(60)) }
        }))
        #expect(await eventually { source.adviceRequests == 1 && source.matchupRequests == 1 })
        advisor.leftChampSelect(keepMatchup: false)
        try await Task.sleep(for: .milliseconds(20))
        #expect(source.adviceRequests == 1 && source.matchupRequests == 1)
    }

    @Test func aMissingRankStopsLoading() async throws {
        let scout = ScoutTracker()
        scout.phase(.inProgress, env: .init(scout: HalfRankedScout(), pool: nil, poolEnabled: false, sleep: { _ in }))
        #expect(scout.loadingRanks)
        #expect(await eventually { !scout.loadingRanks })
        #expect(scout.board?.players.map { $0.rank != nil } == [true, false])
    }
}
