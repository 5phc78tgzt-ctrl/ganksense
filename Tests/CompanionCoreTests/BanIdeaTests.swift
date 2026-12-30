import Testing
@testable import CompanionCore

@MainActor
@Test func banIdeasLeaveOutWhatTeammatesPlanToPlay() async throws {
    let info = try #require(draftWithTeammateHover())
    let advisor = ChampSelectAdvisor()
    advisor.champSelect(info, env: .init(source: FixedCounters(keys: [238, 119]), catalog: try bundledChampions(),
                                         enabled: true, sleep: { _ in }))
    for _ in 0..<1000 where advisor.advice == nil { try await Task.sleep(for: .milliseconds(1)) }
    #expect(advisor.advice?.counters.count == 2)
    #expect(advisor.banIdeas.map(\.championKey) == [119])
}
