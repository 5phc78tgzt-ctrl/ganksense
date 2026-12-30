/// Explain broad tags from known picks and hovers. These are local options, not empirical duo win rates.
package enum DraftSynergy {
    package static func lines(_ info: ChampSelectInfo, catalog: ChampionCatalog, german de: Bool) -> [String] {
        guard info.isDraft, !info.isARAM, info.step != .ban else { return [] }
        let mine = info.championKey.flatMap { catalog.champion(key: $0) }
        var seen = Set<Int>()
        if let mine { seen.insert(mine.key) }
        let allies = info.allies.filter { seen.insert($0).inserted }.compactMap { catalog.champion(key: $0) }
        guard !allies.isEmpty else { return [] }
        var lines = [String]()
        if let partner = allies.first(where: { $0.key == info.lanePartner }),
           info.role == .adc || info.role == .support {
            let pair = [partner.name, mine?.name].compactMap { $0 }.joined(separator: " + ")
            let support = info.role == .adc ? partner : mine
            let note: String
            if support?.tags.contains("Tank") == true {
                note = de ? "Nach dem Engage gemeinsam dasselbe Ziel angreifen" : "Focus the same target after engage"
            } else if support?.tags.first == "Mage" {
                note = de ? "Kurze Trades mit Reichweite vorbereiten" : "Set up short trades with poke"
            } else if support == nil {
                note = partner.tags.contains("Marksman")
                    ? (de ? "Schutz gegen Taucher oder eine Frontlinie erwägen" : "Consider peel against divers or a frontline")
                    : (de ? "Kontrolle für gemeinsame Trades erwägen" : "Consider lockdown to set up trades")
            } else {
                note = de ? "In Reichweite bleiben und Rückzug absichern" : "Trade in range of each other and cover the retreat"
            }
            lines.append(pair + " · " + note)
        }
        let team = allies + [mine].compactMap { $0 }
        if team.count >= 2 {
            let magic = team.filter(\.dealsMostlyMagic).count
            let mix = magic == 0 ? (de ? "Magischen Schaden erwägen" : "Consider magic damage")
                : magic == team.count ? (de ? "Physischen Schaden erwägen" : "Consider physical damage")
                : (de ? "Gemischter Schaden" : "Mixed damage")
            let front = team.contains { $0.tags.contains("Tank") || $0.tags.contains("Fighter") }
            let formation = front ? (de ? "Front vorhanden" : "Frontline present")
                : (de ? "Frontlinie erwägen" : "Consider frontline")
            lines.append("Team (\(team.count)/5) · " + mix + " · " + formation)
        }
        return lines
    }
}
