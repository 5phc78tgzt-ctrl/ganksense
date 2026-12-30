import Foundation

/// Local prompts for a review pause. No fog, inferred spell casts or win probabilities.
public struct CoachingTip: Equatable, Sendable {
    public let title: String
    public let text: String

    static func select(_ snapshot: LiveGameSnapshot, lead: GoldLead?, pace: LivePace?, threat: ThreatProfile?,
                       matchup: MatchupTip?, spike: SpikeAlert?, suggestion: BuildSuggestion?) -> Self? {
        guard let me = snapshot.me, me.team != .unknown, snapshot.hasLiveFeatures,
              let seconds = snapshot.gameData?.gameTime, (1...86400).contains(seconds) else { return nil }
        let role = me.position.flatMap(Role.init(livePosition:))
        let enemies = snapshot.enemies
        let allies = snapshot.allies + [me]
        let ahead = allies.filter { !$0.isDead }.count - enemies.filter { !$0.isDead }.count
        let lane = enemies.filter { role != nil && $0.position.flatMap(Role.init(livePosition:)) == role }
        if snapshot.localPlayerDead, let killer = DeathRecorder.deaths(in: snapshot).last?.killer {
            return Self(title: "Last death · \(killer)", text: "Was the wave exposed or did a second enemy join? Check the recap before returning.")
        }
        if let spike {
            return Self(title: "\(spike.champion) · \(spike.text)", text: "A new power spike can change the next trade. Compare completed items.")
        }
        if allies.count == 5 && enemies.count == 5 && ahead <= -2 {
            return Self(title: "\(abs(ahead)) fewer allies alive", text: "Even ground can be risky while outnumbered. Check respawns and wave position.")
        }
        if let diff = lead?.lane, diff <= -800, lane.count == 1 {
            return Self(title: "\(lane[0].championName) +\(abs(diff))g in items",
                        text: "Short trades near cover leave more room to disengage. Compare levels as well.")
        }
        if let diff = lead?.team, diff >= 2500 {
            return Self(title: "Team items +\(diff)g", text: "A lead is easier to protect with nearby teammates. Check vision before contesting objectives.")
        }
        var options = [Self]()
        if let tip = matchup?.tip, !tip.isEmpty, lane.count == 1 {
            options.append(Self(title: "Lane · \(matchup?.opponent ?? lane[0].championName)", text: tip))
        }
        if lane.count == 1, seconds < 900, let rune = lane[0].runes?.keystone?.displayName, !rune.isEmpty {
            let text: String
            // Data Dragon runesReforged, 16.24, League. Use IDs across client languages.
            switch lane[0].runes?.keystone?.id {
            case 8112: text = "Three separate hits can trigger burst. What trade length favors your champion?"
            case 8010, 8008: text = "Long exchanges let this rune stack. Compare short trades with extended fights."
            case 8437: text = "Repeated attacks in lane can sustain this opponent. Check the rune indicator before trading."
            default: text = "Check how the opposing keystone affects trades and compare it with your own."
            }
            options.append(Self(title: "\(lane[0].championName) · \(rune)", text: text))
        }
        if !enemies.isEmpty, let threat {
            if let name = threat.fedEnemies.first {
                options.append(Self(title: "\(name) is ahead", text: "Review their completed items and the routes they can use to reach your back line."))
            }
            if threat.heavyCC {
                options.append(Self(title: "Heavy crowd control", text: "Spacing between allies reduces the impact of area disables. Which engage can catch you?"))
            }
            if threat.adShare > 0.75 || threat.adShare < 0.25 {
                let kind = threat.adShare > 0.75 ? "physical" : "magic"
                options.append(Self(title: "Mostly \(kind) threats", text: "Compare the damage mix with your death recap before weighing defensive components."))
            }
        }
        if let suggestion, suggestion.isCounter, let reason = suggestion.reasons.first {
            options.append(Self(title: suggestion.next.name, text: "Build context · \(reason). Compare its components with your available gold."))
        }
        if let gap = pace?.rows.first(where: { $0.metric == "CS" })?.gap, gap <= -10, role != .support {
            options.append(Self(title: "\(abs(gap)) CS below pace", text: role == .jungle
                ? "Review time between camps and early detours." : "Check how many minions were lost to recalls or uncollected side waves."))
        }
        if options.isEmpty { return nil }
        return options[Int(seconds / 45) % options.count]
    }
}

public struct DraftExample: Sendable, Equatable, Identifiable {
    public let id: Int
    public let name: String
    public let reason: String

    /// A small role primer when the user has no history or the provider has no counters.
    /// No claimed win rates, champion ownership or patch rankings.
    public static func examples(info: ChampSelectInfo, catalog: ChampionCatalog, bans: Bool) -> [Self] {
        guard let role = info.role, info.isDraft else { return [] }
        let choices: [(String, String)]
        switch (role, bans) {
        case (.top, true): choices = [("Darius", "Long trades"), ("Fiora", "Dueling"), ("Teemo", "Blind and poke")]
        case (.jungle, true): choices = [("Shaco", "Early pressure"), ("Nocturne", "Long engage"), ("MasterYi", "Resets")]
        case (.mid, true): choices = [("Zed", "Burst"), ("Yasuo", "Projectile denial"), ("Fizz", "Dive")]
        case (.adc, true), (.support, true): choices = [("Blitzcrank", "Hooks"), ("Draven", "Lane pressure"), ("Nautilus", "Lockdown")]
        case (.top, false): choices = [("Garen", "Side lane"), ("Malphite", "Engage"), ("Mordekaiser", "Magic damage")]
        case (.jungle, false): choices = [("Amumu", "Team engage"), ("Vi", "Target access"), ("Warwick", "Sustain")]
        case (.mid, false): choices = [("Annie", "Burst"), ("Ahri", "Pick potential"), ("Orianna", "Zone control")]
        case (.adc, false): choices = [("Ashe", "Utility"), ("Jinx", "Scaling"), ("Caitlyn", "Range")]
        case (.support, false): choices = [("Leona", "Engage"), ("Janna", "Peel"), ("Lux", "Poke")]
        }
        var excluded = info.unavailable.union(info.allies)
        if let mine = info.championKey { excluded.insert(mine) }
        return choices.compactMap { id, reason in
            guard let champion = catalog.champion(id: id), !excluded.contains(champion.key) else { return nil }
            return Self(id: champion.key, name: champion.name, reason: reason)
        }
    }
}
