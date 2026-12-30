import Testing
@testable import CompanionCore

struct CardDiagnosticsTests {
    @MainActor @Test func distinguishVisibilityLimitsAndKeepTheLastTabFrame() throws {
        let log = OverlayDiagnostics()
        let tab = CardDiagnostics(moment: .tab, preview: false, aram: false, jungleEnabled: true,
            requested: [.jungler,.goal,.nextBuy,.vision,.coaching,.insights,.pace,.damage],
            available: [.jungler,.nextBuy,.vision,.coaching,.insights,.pace,.damage],
            selected: [.jungler,.nextBuy,.vision,.coaching,.insights,.damage],
            mounted: [.jungler,.nextBuy,.vision,.coaching,.insights], shown: [.jungler,.nextBuy,.vision,.coaching],
            covered: [.nextBuy], detached: [.vision])
        #expect(tab.reasons[.jungler] == .visible)
        #expect(tab.reasons[.nextBuy] == .covered)
        #expect(tab.reasons[.vision] == .custom)
        #expect(tab.reasons[.insights] == .panel)
        #expect(tab.reasons[.pace] == .limit)
        #expect(tab.reasons[.goal] == .missing)
        #expect(tab.reasons[.damage] == .space)
        #expect(tab.reasons[.timers] == .unselected)
        #expect(tab.reasons.count == OverlayModule.allCases.count)
        log.recordCards(tab)
        log.recordCards(tab)
        log.recordCards(CardDiagnostics(moment: .alive, preview: false, aram: false,
            jungleEnabled: false, requested: [], available: [], selected: [], mounted: [], shown: [], covered: [], detached: []))
        log.record(.game, "Hidden")
        #expect(log.cards.count == 2)
        #expect(log.cards.first?.snapshot.reasons[.jungler] == .disabled)
        #expect(log.cards.last?.snapshot == tab)
        #expect(log.report.contains("Jungler"))
    }
}
