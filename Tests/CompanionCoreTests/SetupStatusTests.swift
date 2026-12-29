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
