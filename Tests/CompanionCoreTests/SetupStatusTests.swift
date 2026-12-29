import Testing
@testable import CompanionCore

@Test func diagnosticsOnlyIncludeKnownFields() {
    let text = SetupStatus.diagnostics(version: "1", os: "26", client: .connected, live: .unavailable,
                                       mode: "SENSITIVE123", online: false, failed: true, windowFound: false)
    #expect(!text.contains("SENSITIVE"))
    #expect(text.contains("No response"))
    #expect(text.contains("OP.GG Off"))
    #expect(SetupStatus.displayMode("BAD\nVALUE") == "Unknown")
    #expect(SetupStatus.displayMode("CHERRY") == "CHERRY")
}

@Test func existingSettingsKeepProviderDecision() {
    let value = decodeSettings(#"{"useOPGG":true}"#)
    #expect(value?.setupComplete == true)
    #expect(value?.useOPGG == true)
    #expect(decodeSettings(#"{"setupComplete":false,"useOPGG":true}"#)?.useOPGG == false)
}

@MainActor @Test func providerTimelineCapsEntriesAndKeepsParallelResultsOnTheirOriginalRows() {
    let activity = ProviderActivity()
    let first = activity.begin(.items(.mid))
    let second = activity.begin(.matchup(.mid))
    activity.finish(second, resource: .matchup(.mid), status: 403, result: .http)
    activity.finish(first, resource: .items(.mid), status: 200, result: .usable)
    #expect(activity.entries.first?.message.contains("200") == true)
    #expect(activity.entries.last?.message.contains("403") == true)
    for _ in 0..<ProviderActivity.limit { activity.hit(.items(.mid), fallback: false, result: .usable) }
    #expect(activity.entries.count == ProviderActivity.limit)
    #expect(activity.entries.first?.id == second + 1)
    #expect(!activity.report.contains("403"))
    #expect(activity.summary.hasPrefix("2 requests"))
}

private actor DiagnosticDraft: ClientSource {
    private var selection = ChampSelectInfo(championKey: 222, role: .adc, isDraft: true)
    func changeRole() { selection.role = .mid }
    func phase() async throws -> GameflowPhase { .champSelect }
    func champSelect() async throws -> ChampSelectInfo? { selection }
    func recentMatches(count: Int) async throws -> [MatchSummary] { [] }
}

@MainActor @Test func activityFollowsDraftAndRoleChangesWithoutRepeatingEveryPoll() async throws {
    let source = DiagnosticDraft()
    let activity = ProviderActivity()
    let c = Coordinator(store: makeTempStore(), dataDragon: nil, makeClient: { source }, live: ControlledLive(),
                        buildSource: nil, clock: FastClock(), providerActivity: activity)
    defer { c.stop() }
    let (items, champions) = try #require(Coordinator.bundledCatalogs())
    await c.installCatalogs(items: items, champions: champions)
    c.leagueProcessChanged(clientRunning: true, gameRunning: false)
    for _ in 0..<1000 where c.champSelectInfo?.role != .adc { try await Task.sleep(for: .milliseconds(2)) }
    #expect(activity.report.contains("Draft · hover or pick · ADC"))
    await source.changeRole()
    for _ in 0..<1000 where c.champSelectInfo?.role != .mid { try await Task.sleep(for: .milliseconds(2)) }
    for _ in 0..<10 { activity.observe(c) }
    #expect(activity.entries.filter { $0.message.contains("MID") }.count == 1)
    let probe = activity.begin(.test)
    activity.finish(probe, resource: .test, status: 200, result: .usable)
    activity.hit(.items(.mid), fallback: false, result: .usable)
    #expect(activity.matchSummary?.contains("0 requests · 1 cache hit") == true)
    var settings = c.settings
    settings.useOPGG = false
    c.updateSettings(settings)
    #expect(activity.entries.last?.message == "OP.GG disabled")
}
