import Foundation

/// Questions about visible loadouts and team strength. Never estimates enemy wallets or locations.
package struct RoleAnalysis: Equatable, Sendable {
    package let summary: String
    package let matchup: String
    package let trade: String
    package let risk: String

    package init?(_ game: LiveGameSnapshot, lead: GoldLead?, language: String, guide: LaneGuide? = nil,
                  threat: ThreatProfile? = nil, pace: LivePace? = nil) {
        guard game.isSummonersRift, let me = game.me, me.team != .unknown,
              let role = me.position.flatMap(Role.init(livePosition:)) else { return nil }
        func t(_ en: String, _ de: String) -> String { language == "de" ? de : en }
        let rivals = game.enemies.filter { $0.position.flatMap(Role.init(livePosition:)) == role }
        let rival = rivals.count == 1 ? rivals.first : nil
        let diff = rival == nil ? nil : lead?.lane
        let label = role == .adc ? "ADC" : role.rawValue.capitalized
        var context = label
        if let rival {
            context += " · \(me.championName) vs. \(rival.championName)"
            if let diff {
                context += t(" · Item value ", " · Itemwert ") + "\(diff < 0 ? "−" : "+")\(diff.magnitude)g"
            }
        }
        matchup = context
        // UI heuristics, not game rules. Apply the existing lane safety signal before item comparisons.
        let exposed = guide?.caution == true || (diff ?? 0) <= -500
        let advantage = (diff ?? 0) >= 500 && rival?.isDead == false
        if game.localPlayerDead {
            summary = t("Review the last fight · Who could reach your carry?", "Letzter Kampf · Wer kam an den Carry heran?")
        } else if exposed {
            summary = t("Keep space · Is the retreat covered?", "Abstand halten · Ist der Rückweg sicher?")
        } else {
            switch role {
            case .adc: summary = advantage
                ? t("Item edge · Can you trade behind your front line?", "Itemvorteil · Hinter der Front tauschen?")
                : t("Safe damage · Which target is in range?", "Sicherer Schaden · Wer ist in Reichweite?")
            case .support: summary = advantage
                ? t("Pressure · Can your carry follow up?", "Druck · Kann dein Carry folgen?")
                : t("Peel · Who threatens your carry?", "Schutz · Wer bedroht deinen Carry?")
            case .mid: summary = advantage
                ? t("Priority · Is a river move covered?", "Priorität · Ist der Weg zum Fluss sicher?")
                : t("Wave control · Which side has vision?", "Wellenkontrolle · Wo habt ihr Sicht?")
            case .jungle: summary = advantage
                ? t("Tempo · Which lane can move first?", "Tempo · Welche Lane kann zuerst helfen?")
                : t("Route · Which clear ends near allies?", "Route · Wo endet dein Weg nahe am Team?")
            case .top: summary = advantage
                ? t("Pressure · Is the side wave safe to push?", "Druck · Ist die Seitenlane sicher?")
                : t("Wave control · Can you farm close to tower?", "Wellenkontrolle · Sicher am Turm farmen?")
            }
        }
        // Data Dragon runesReforged, patch 16.24, Summoner's Rift.
        let key = rival?.runes?.keystone
        let prefix = key?.displayName.map { $0 + " · " } ?? ""
        switch key?.id {
        case 8112: trade = prefix + t("Repeated hits can trigger burst.", "Mehrere Treffer können hohen Schaden auslösen.")
        case 8010, 8008: trade = prefix + t("A long fight lets the enemy stack this rune.", "Lange Kämpfe verstärken die gegnerische Rune.")
        case 8437: trade = prefix + t("Watch the rune indicator before trading.", "Vor dem Tausch auf die Runenanzeige achten.")
        default:
            if let own = me.runes?.keystone?.displayName {
                trade = prefix + t("Your rune · ", "Deine Rune · ") + own
            } else {
                trade = prefix + t("Compare levels and completed items.", "Stufen und fertige Items vergleichen.")
            }
        }
        if threat?.heavyCC == true {
            risk = t("Several disables · Who can interrupt your engage?", "Viel Kontrolle · Wer kann den Angriff stoppen?")
        } else if let enemy = threat?.fedEnemies.first {
            risk = enemy + t(" is ahead · Which ally can cover you?", " liegt vorn · Wer kann dich absichern?")
        } else if role != .support, let gap = pace?.rows.first(where: { $0.metric == "CS" })?.gap, gap < 0 {
            risk = "\(gap.magnitude) " + t("CS below target · Check recall timing.", "CS unter Ziel · Zeitpunkt des Rückrufs prüfen.")
        } else {
            risk = t("Before an objective, check vision and respawns.", "Vor einem Ziel Sicht und Rückkehrzeiten prüfen.")
        }
    }
}

extension Coordinator {
    package func roleAnalysis(_ game: LiveGameSnapshot) -> RoleAnalysis? {
        guard settings.coachEnabled else { return nil }
        return RoleAnalysis(game, lead: goldLead, language: uiLanguage, guide: laneGuide, threat: threat, pace: livePace)
    }
}
