import SwiftUI
import CompanionCore

struct PaceCard: View {
    let pace: LivePace
    var expanded = false
    @Environment(\.hudScale) private var k

    private func number(_ value: Int?) -> String { value.map { String($0) } ?? "—" }

    var body: some View {
        VStack(alignment: .leading, spacing: 3 * k) {
            GameLabel(pace.title).leagueLabel(scale: k, color: LeagueTheme.gold, size: 11)
            if !pace.rows.contains(where: { $0.target != nil }) {
                Text(pace.rows.compactMap { row in row.current.map { row.metric + " " + String($0) } }
                    .joined(separator: " · ")).font(LeagueTheme.body(12 * k)).lineLimit(2)
            } else {
            Grid(alignment: .trailing, horizontalSpacing: 8 * k, verticalSpacing: 3 * k) {
                GridRow {
                    Text("Stat").gridColumnAlignment(.leading)
                    Text("Now")
                    Text("Pace")
                    Text("Gap")
                    if expanded { Text("In 5m") }
                    if pace.mixed { Text("Source") }
                }
                .foregroundStyle(LeagueTheme.muted)
                ForEach(pace.rows, id: \.metric) { row in
                    GridRow {
                        GameLabel(row.metric)
                        Text(number(row.current))
                        Text(number(row.target))
                        if let gap = row.gap {
                            Text((gap > 0 ? "+" : "") + String(gap))
                                .foregroundStyle(gap >= 0 ? LeagueTheme.teal : LeagueTheme.gold)
                        } else {
                            Text("—")
                        }
                        if expanded { Text(number(row.inFive)) }
                        if pace.mixed { Text(row.source ?? "—").foregroundStyle(LeagueTheme.muted) }
                    }
                }
            }
            .font(LeagueTheme.body(12 * k, .medium))
            .monospacedDigit()
            .lineLimit(1)

            }
            if expanded {
                Text(pace.detail).font(.caption).foregroundStyle(LeagueTheme.gold)
                Text("Gold ≈ wallet + equipped items. Sales and consumables affect the estimate. Linear targets use full-game rates.")
                    .font(.caption).foregroundStyle(LeagueTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(LeagueTheme.text)
        .padding(8 * k)
        .frame(maxWidth: .infinity, alignment: .leading)
        .leaguePanel(scale: k)
    }
}

struct SpellLoadouts: View {
    let players: [MatchRow]
    @Environment(\.hudScale) private var k
    var body: some View {
        VStack(alignment: .leading, spacing: 3 * k) {
            Text("Enemy spells · equipped").leagueLabel(scale: k, color: LeagueTheme.gold)
            ForEach(Array(players.enumerated()), id: \.offset) { _, player in
                HStack(spacing: 5 * k) {
                    Text(player.champion).foregroundStyle(LeagueTheme.text)
                    Spacer(minLength: 0)
                    Text(player.spells).foregroundStyle(LeagueTheme.teal)
                }
                .font(LeagueTheme.body(12 * k, .medium))
                .lineLimit(1)

            }
        }
        .padding(8 * k)
        .leaguePanel(scale: k)
    }
}

struct CoachingCard: View {
    let tip: CoachingTip
    @Environment(\.hudScale) private var k
    var body: some View {
        VStack(alignment: .leading, spacing: 5 * k) {
            GameLabel(tip.title).foregroundStyle(LeagueTheme.gold)
                .font(LeagueTheme.title(13 * k)).lineLimit(1)
            GameLabel(tip.text).foregroundStyle(LeagueTheme.text)
                .font(LeagueTheme.body(12 * k, .medium)).lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(8 * k)
        .frame(maxWidth: .infinity, alignment: .leading)
        .leaguePanel(scale: k)
    }
}
