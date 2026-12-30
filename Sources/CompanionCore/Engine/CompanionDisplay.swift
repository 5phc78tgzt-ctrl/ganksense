/// No fallback to the play screen, even during a display hotplug or a fullscreen transition.
package enum CompanionDisplay {
    package enum Page { case overview, scoreboard, details }

    /// The automatic window never depends on a mouse click or a scroll during play.
    /// The manual window restores its previous selection when the scoreboard closes.
    package static func page(phase: AppPhase, connected: Bool, automatic: Bool,
                             details: Bool, tabHeld: Bool) -> Page {
        if phase == .inGame && connected && tabHeld { return .scoreboard }
        if phase == .inGame || phase == .client(.champSelect) {
            return !automatic && details ? .details : .overview
        }
        return .details
    }

    package static func target(_ preference: String, screens: [String], league: String?) -> String? {
        guard !preference.isEmpty, let league, screens.contains(league) else { return nil }
        let candidates = screens.filter { $0 != league }
        if preference == "auto" { return candidates.first }
        return candidates.contains(preference) ? preference : nil
    }
}
