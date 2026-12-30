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
