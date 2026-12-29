import SwiftUI
import Charts
import CompanionCore

/// A normal, user-opened window. It never follows the automatic post-game panel into the foreground.
struct HistoryView: View {
    private enum Section: String, CaseIterable {
        case overview = "Overview", games = "Games", champions = "Champions", progress = "Progress", pace = "Pace"
    }

    let model: AppModel
    @State private var section = Section.overview
    @State private var filter = HistoryFilter()

    private var coordinator: Coordinator { model.coordinator }
    private var records: [GameRecord] { coordinator.records.sorted { $0.date > $1.date } }
    private var recent: [GameRecord] { Array(records.filter { !$0.isVoid }.prefix(20)) }

    var body: some View {
        VStack(spacing: 16) {
            Picker("History", selection: $section) {
                ForEach(Section.allCases, id: \.self) { item in Text(item.rawValue).tag(item) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 520)

            if records.isEmpty && section != .pace {
                ContentUnavailableView("No games yet", systemImage: "clock",
                                       description: Text("Play a Summoner’s Rift match or import games from the League client."))
            } else {
                switch section {
                case .overview: overview
                case .games: games
                case .champions: champions
                case .progress: progress
                case .pace: LivePaceView(coordinator: coordinator)
                }
            }

            Divider()
            HStack {
                Text(coordinator.importStatus ?? "Saved on this Mac · \(records.count) games")
                    .foregroundStyle(.secondary)
                Spacer()
                if coordinator.importingHistory { ProgressView().controlSize(.small) }
                Button("Import older games") { coordinator.importOlderGames() }
                    .disabled(coordinator.importingHistory || coordinator.phase == .inGame)
                    .help("Read the next 20 matches from your local League client. Only your Rift results are saved.")
            }
        }
        .padding(22)
        .frame(minWidth: 760, minHeight: 470)
        .onChange(of: coordinator.records.isEmpty) { _, empty in
            if empty { filter = HistoryFilter() }
        }
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 24) {
                metric("Wins · last \(recent.count) games", ChampionHistory.wins(in: recent))
                if let goal = coordinator.settings.effectiveGoal() {
                    metric(goal.title, GoalTargetText.text(goal.target, goal.preset))
                } else {
                    metric("Next game", "No goal set")
                }
                metric("Goal streak", Format.streak(coordinator.goalStreak))
                Spacer()
            }
            RankedHistory(records: records)
            Text("Recent games").font(.headline)
            gameList(recent)
        }
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).foregroundStyle(.secondary)
            Text(value).font(.title2.weight(.semibold)).monospacedDigit()
        }
    }

    private var games: some View {
        VStack(spacing: 14) {
            HStack {
                Picker("Queue", selection: $filter.queue) {
                    Text("All").tag(Int?.none)
                    ForEach(Array(Set(records.compactMap(\.queueID))).sorted(), id: \.self) { id in
                        Text(records.first { $0.queueID == id }?.queueName ?? "Unknown").tag(Int?.some(id))
                    }
                }
                Picker("Champion", selection: $filter.champion) {
                    Text("All").tag(String?.none)
                    ForEach(Array(Set(records.map(\.champion))).sorted(), id: \.self) { champion in
                        Text(champion).tag(String?.some(champion))
                    }
                }
                Picker("Role", selection: $filter.role) {
                    Text("All").tag(Role?.none)
                    ForEach(Role.allCases, id: \.self) { role in
                        Text(role.rawValue.uppercased()).tag(Role?.some(role))
                    }
                }
                Button("Reset") { filter = HistoryFilter() }
            }
            gameList(filter.apply(to: records))
        }
    }

    @ViewBuilder private func gameList(_ games: [GameRecord]) -> some View {
        if games.isEmpty {
            ContentUnavailableView("No matching games", systemImage: "line.3.horizontal.decrease")
        } else {
            List(games) { record in
                Button { model.openGameReview?(record) } label: {
                    HStack(spacing: 12) {
                        Text(record.date.formatted(date: .abbreviated, time: .shortened))
                            .foregroundStyle(.secondary)
                            .frame(width: 166, alignment: .leading)
                        Text(record.champion).fontWeight(.semibold).frame(width: 102, alignment: .leading)
                        Text(record.role?.rawValue.uppercased() ?? "—")
                            .frame(width: 62, alignment: .leading)
                        Text(record.queueName).foregroundStyle(.secondary)
                        Spacer()
                        Text(record.score?.kda ?? "—").monospacedDigit()
                        Text(outcome(record)).frame(width: 60, alignment: .trailing)
                        Image(systemName: "chevron.right").foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    .contentShape(Rectangle())
                    .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
                .disabled(coordinator.phase == .inGame)
                .help("Review game")
            }
        }
    }

    private func outcome(_ record: GameRecord) -> String {
        if record.isVoid { return "Remake" }
        return record.win.map { $0 ? "Victory" : "Defeat" } ?? "—"
    }

    private var champions: some View {
        Table(ChampionHistory.summarize(records)) {
            TableColumn("Champion", value: \.id)
            TableColumn("Games") { row in Text("\(row.games)") }
            TableColumn("Wins") { row in Text(row.results) }
            TableColumn("CS/min") { row in
                Text(row.csPerMinute.map { String(format: "%.1f (%d games)", $0, row.csGames) } ?? "—")
            }
            TableColumn("Deaths/game") { row in Text(String(format: "%.1f", row.deathsPerGame)) }
        }
    }

    private var progress: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Last \(recent.count) games · oldest to newest").font(.headline)
                HistoryChart(title: "Deaths before 14:00", games: recent, metric: { $0.earlyDeaths })
                HistoryChart(title: "CS at 10:00", games: recent, metric: { $0.checkpoints?[10]?.cs })
                Text("Goal results").font(.headline)
                ForEach(recent.reversed()) { game in
                    HStack {
                        Text(game.date.formatted(date: .abbreviated, time: .shortened))
                        Text(game.champion).fontWeight(.medium)
                        Spacer()
                        if let goal = game.goalResult {
                            Text(goal.goal.title)
                            Text(goal.label).monospacedDigit()
                            Text(DeathReviewView.outcome(goal.state)).fontWeight(.semibold)
                        } else {
                            Text("—")
                        }
                    }
                }
                Text("Missing readings are left blank. Imported results have no recorded goal.")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct HistoryChart: View {
    let title: String
    let games: [GameRecord]
    let metric: (GameRecord) -> Int?

    var body: some View {
        GroupBox(title) {
            if games.contains(where: { metric($0) != nil }) {
                Chart(Array(games.reversed().enumerated()), id: \.element.id) { index, game in
                    if let value = metric(game) {
                        PointMark(x: .value("Game", index + 1), y: .value(title, value))
                    }
                }
                .chartXScale(domain: 1...max(2, games.count))
                .frame(height: 126)
                .padding(8)
            } else {
                Text("No readings yet").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 80)
            }
        }
    }
}

private struct RankedHistory: View {
    let records: [GameRecord]
    @State private var queue = 420

    private var ranked: [GameRecord] {
        Array(records.filter { $0.queueID == queue && !$0.isVoid && $0.rank?.points != nil }.prefix(20))
    }

    var body: some View {
        GroupBox {
            HStack {
                Text("LP history").font(.headline)
                if let rank = ranked.first?.rank, let points = rank.points {
                    Text([rank.tier, rank.division, "\(points) LP"].compactMap { $0 }.joined(separator: " "))
                }
                Spacer()
                Picker("Queue", selection: $queue) {
                    Text("Solo/Duo").tag(420)
                    Text("Flex").tag(440)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }
            if ranked.isEmpty {
                Text("LP is saved after ranked games when the client reports it.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 55)
            } else {
                Chart(ranked.reversed()) { game in
                    if let points = game.rank?.points {
                        PointMark(x: .value("Game", game.date), y: .value("LP in division", points))
                    }
                }
                .frame(height: 100)
                .padding(8)
                Text("LP within the division reported for each game").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
