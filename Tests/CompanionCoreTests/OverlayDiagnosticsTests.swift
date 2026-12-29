import Testing
@testable import CompanionCore

@MainActor @Test func overlayHistoryKeepsLastForegroundDecisionWithoutRepeatingPolls() {
    let log = OverlayDiagnostics()
    let shown = OverlayDiagnostics.game(moment: .dead, preset: .standard, cards: [.shopping, .nextBuy],
                                        active: true, onScreen: true, preview: false, tabEnabled: false)
    #expect(shown.contains("Death") && shown.contains("Next item"))
    log.record(.game, shown)
    log.record(.draft, "Waiting")
    log.record(.game, shown)
    log.record(.game, "Hidden · League is in the background")
    #expect(log.changes.count == 3)
    #expect(log.report.contains(shown))
    for i in 0..<50 { log.record(.game, String(i)) }
    #expect(log.changes.count == 30)
    #expect(log.current[.draft] == "Waiting")
    #expect(log.current[.game] == "49")
    #expect(!log.report.contains(shown))
}

@MainActor @Test func overlayActivityExplainsHiddenCardsAndPreviews() throws {
    func reason(_ active: Bool, _ onScreen: Bool, _ cards: [OverlayModule]) -> String {
        OverlayDiagnostics.game(moment: .tab, preset: .minimal, cards: cards, active: active,
                                onScreen: onScreen, preview: true, tabEnabled: false)
    }
    #expect(reason(false, true, []).contains("disabled"))
    #expect(reason(true, true, []).contains("No data"))
    #expect(reason(true, false, [.goal]).contains("No visible panel"))
    #expect(reason(true, true, [.goal]).contains("Preview"))
    let data = try #require(Coordinator.overlayPreview())
    #expect(data.suggestion != nil)
    #expect(OverlayMoment.dead.modules(.standard).contains(.nextBuy))
}
