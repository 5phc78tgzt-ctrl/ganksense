import SwiftUI
import CompanionCore

/// Both the full and compact banner deliberately offer choices. Neither has a pick, ban or swap action.
struct DraftBanner: View {
    let model: AppModel
    let width: CGFloat
    let slim: Bool

    private var advisor: ChampSelectAdvisor { model.coordinator.advisor }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if slim && width < 500 && !counters.options.isEmpty {
                Text(counterTitle).foregroundStyle(LeagueTheme.gold).lineLimit(1)
            } else {
                header
            }
            if model.draftStep == .ban {
                bans
            } else {
                if !counters.options.isEmpty { counterRow }
                if !slim || counters.options.isEmpty { picks }
                if !slim { DraftSynergyView(model: model) }
            }
        }
        .font(LeagueTheme.body(11))
        .foregroundStyle(LeagueTheme.text)
        .padding(.leading, 14)
        .padding(.trailing, width < 600 ? 8 : 64)
        .padding(.vertical, slim ? 5 : 10)
        .environment(\.locale,model.uiLocale)
        .frame(width: width, height: slim ? 46 : nil, alignment: .leading)
        .environment(\.colorScheme, .dark)
    }

    private var counters: DraftCounters { model.coordinator.draftCounters }
    private var counterTitle: String {
        let de = model.coordinator.uiLanguage == "de"
        let label = de ? "Konter gegen " : "Counters vs "
        let guess = counters.estimated ? (de ? " (geschätzt)" : " (estimated)") : ""
        return label + (counters.opponent ?? "") + guess + " · OP.GG"
    }

    @ViewBuilder private var counterRow: some View {
        if !slim && width < 720 { Text(counterTitle).foregroundStyle(LeagueTheme.gold) }
        HStack(spacing: 8) {
            if width >= 720 || (slim && width >= 500) { Text(counterTitle).foregroundStyle(LeagueTheme.gold) }
            ForEach(counters.options, id: \.championKey) { row in
                HStack(spacing: 4) {
                    if !slim {
                        ItemIcon(url: model.championIconURL(key: row.championKey), size: 22, frameColor: LeagueTheme.bronze)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(row.name).fontWeight(.semibold)
                        if !slim {
                            Text(row.winRate.formatted(.percent.precision(.fractionLength(1))) + " · n=" + row.play.formatted())
                                .foregroundStyle(LeagueTheme.muted)
                        }
                    }
                }
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.9)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text(model.draftSource).foregroundStyle(LeagueTheme.teal).lineLimit(1)
            if let keystone = model.shownRunes?.keystoneName { Text(keystone).lineLimit(1) }
            if !slim { OpponentPicker(model: model) }
            Spacer(minLength: 0)
            Button("Companion") { model.openCompanion?() }
            Button("Settings") { model.openSettings?() }
        }
        .controlSize(.small)
    }

    @ViewBuilder private func examples(bans: Bool) -> some View {
        if let info = model.coordinator.champSelectInfo, let catalog = model.coordinator.championCatalog {
            let options = DraftExample.examples(info: info, catalog: catalog, bans: bans)
            if options.isEmpty {
                Text("No role examples available")
            } else {
                Text((bans ? "Threats" : "Role examples") + " · " +
                     options.map { slim ? $0.name : "\($0.name) (\($0.reason))" }.joined(separator: "  ·  "))
                    .foregroundStyle(LeagueTheme.muted).lineLimit(1).minimumScaleFactor(0.75)
            }
        }
    }

    @ViewBuilder private var bans: some View {
        let options = model.draftBans
        HStack(spacing: 12) {
            Text("Ban ideas").leagueLabel(color: LeagueTheme.gold)
            if let champion = advisor.adviceChampion { Text("Counters to \(champion)") }
            if options.isEmpty {
                examples(bans: true)
            }
            if slim { Text(options.map(\.name).joined(separator: "  ·  ")) }
        }
        if !slim {
            HStack(alignment: .top, spacing: 15) {
                ForEach(options, id: \.championKey) { counter in
                    HStack(spacing: 8) {
                        ItemIcon(url: model.championIconURL(key: counter.championKey), size: 32, frameColor: LeagueTheme.bronze)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(counter.name).font(LeagueTheme.body(12, .semibold))
                            Text(DraftSample.rate(counter.winRate, games: counter.play, patch: model.draftPatch))
                                .foregroundStyle(counter.play < DraftSample.fewGames ? LeagueTheme.muted : LeagueTheme.text)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    @ViewBuilder private var picks: some View {
        let ideas = model.coordinator.pickIdeas
        HStack(spacing: 12) {
            Text(ideas.isEmpty ? "Pick ideas" : "Your pool").leagueLabel(color: LeagueTheme.gold)
            if ideas.isEmpty {
                examples(bans: false)
            } else if slim {
                Text(ideas.map(\.name).joined(separator: "  ·  ")).lineLimit(1)
            }
            if let enemy = opponent { Text("vs \(enemy)") }
            if let tip = advisor.matchup?.tip, !slim {
                Text(tip).lineLimit(1).foregroundStyle(LeagueTheme.muted).help(tip)
            }
        }
        if !slim {
            HStack(alignment: .top, spacing: 12) {
                ForEach(ideas) { idea in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 7) {
                            ItemIcon(url: model.championIconURL(key: idea.id), size: 26, frameColor: LeagueTheme.bronze)
                            Text(idea.name).font(LeagueTheme.body(12, .semibold))
                        }
                        Text("\(idea.reason) · \(idea.damage)").foregroundStyle(LeagueTheme.gold)
                        tally(idea.record.champion, label: "")
                        if let opponent, idea.record.matchup.games > 0 {
                            tally(idea.record.matchup, label: "vs \(opponent) · ")
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private var opponent: String? {
        let c = model.coordinator
        return advisor.enemyName ?? c.champSelectInfo?.enemyLaner.flatMap { c.championCatalog?.champion(key: $0)?.name }
    }

    private func tally(_ record: PersonalRecord.Tally, label: String) -> some View {
        Text(label + DraftSample.personal(record))
            .foregroundStyle(record.games < DraftSample.fewPersonalGames ? LeagueTheme.muted : LeagueTheme.text)
    }
}

struct DraftSynergyView: View {
    let model: AppModel

    var body: some View {
        let c = model.coordinator
        if let info = c.champSelectInfo, let catalog = c.championCatalog {
            let lines = DraftSynergy.lines(info, catalog: catalog, german: c.uiLanguage == "de")
            ForEach(lines, id: \.self) { line in
                Text(verbatim: line)
                    .font(LeagueTheme.body(12))
                    .foregroundStyle(LeagueTheme.teal)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
