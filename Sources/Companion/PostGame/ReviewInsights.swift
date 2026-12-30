import SwiftUI
import Charts
import CompanionCore

struct ReviewInsights: View {
    let record: GameRecord
    let coordinator: Coordinator?
    let performance: Performance?

    var body: some View {
        let history = coordinator?.records ?? []
        let pace = PaceTimeline.review(record, history: history)
        let suggestions = ReviewFocus.suggestions(for: record, timeline: pace)
        if !suggestions.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                Text("Practice priorities").leagueLabel()
                ForEach(Array(suggestions.enumerated()), id: \.offset) { _, focus in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(DeathReviewView.clock(focus.seconds) + " · " + focus.observation)
                            .font(LeagueTheme.body(13, .semibold)).foregroundStyle(LeagueTheme.gold)
                        Text(focus.goal)
                            .font(LeagueTheme.body(13)).foregroundStyle(LeagueTheme.text)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        if let pace { PaceChart(timeline: pace) }
        let findings = GameReview.findings(for: record, history: history)
        if !findings.isEmpty {
            VStack(alignment: .leading, spacing: 7) {
                Text("Your game").leagueLabel()
                ForEach(findings, id: \.self) { line in
                    Text(line)
                        .font(LeagueTheme.body(13))
                        .foregroundStyle(LeagueTheme.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        if let report = performance {
            VStack(alignment: .leading, spacing: 7) {
                Text("Pace per minute").leagueLabel()
                Text(report.reference).font(LeagueTheme.body(12)).foregroundStyle(LeagueTheme.gold)
                Grid(alignment: .trailing, horizontalSpacing: 18, verticalSpacing: 4) {
                    GridRow {
                        Text("Metric").gridColumnAlignment(.leading)
                        Text("You")
                        Text("Reference")
                        Text("Gap / 10 min")
                    }.foregroundStyle(LeagueTheme.muted)
                    ForEach(report.rows, id: \.name) { row in
                        GridRow {
                            Text(row.name)
                            Text(row.current)
                            Text(row.target ?? "—")
                            Text(row.gap ?? "—")
                        }
                    }
                }
                .font(LeagueTheme.body(13, .medium)).monospacedDigit()
            }
        }
        if let timeline = record.timeline {
            if timeline.lane.count > 1 {
                LaneChart(timeline: timeline, record: record)
            }
            if !timeline.deaths.isEmpty {
                DeathMap(locations: timeline.deaths)
            }
        }
        if let coordinator {
            let goal = GameReview.nextGoal(records: history, settings: coordinator.settings)
            let active = coordinator.settings.effectiveGoal() == goal
            Button {
                var settings = coordinator.settings
                settings.goal = goal
                settings.setTarget(goal.target, for: goal.preset)
                coordinator.updateSettings(settings)
            } label: {
                Text((active ? "Next goal set · " : "Set next goal · ") + goal.title + " · "
                     + GoalTargetText.text(goal.target, goal.preset))
            }
            .buttonStyle(LeagueButtonStyle())
            .disabled(active)
        }
    }
}

private struct LaneChart: View {
    let timeline: ReviewTimeline
    let record: GameRecord
    @State private var showGold = true

    private var deaths: [Double] {
        let times = timeline.deaths.map(\.seconds)
        return times.count >= record.deaths.count ? times : record.deaths.map(\.time)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Lead over lane opponent").leagueLabel()
                Spacer()
                Picker("Difference", selection: $showGold) {
                    Text("Gold").tag(true)
                    Text("XP").tag(false)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }
            Chart {
                RuleMark(y: .value("Even", 0)).foregroundStyle(LeagueTheme.muted)
                ForEach(Array(deaths.enumerated()), id: \.offset) { _, time in
                    RuleMark(x: .value("Death", time / 60))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .foregroundStyle(LeagueTheme.red)
                }
                ForEach(timeline.lane, id: \.seconds) { point in
                    LineMark(x: .value("Minute", point.seconds / 60),
                             y: .value("Difference", showGold ? point.gold : point.xp))
                        .foregroundStyle(LeagueTheme.gold)
                }
            }
            .frame(height: 126)
            Text("Minutes played · Dashed lines mark your deaths")
                .font(LeagueTheme.body(11))
                .foregroundStyle(LeagueTheme.muted)
        }
    }
}

private struct DeathMap: View {
    // Broad map regions only, using the same normalized SR extent as the timeline plot.
    private static func region(x: Double, y: Double) -> String {
        if x < 3000 && y < 3000 { return "Blue base area" }
        if x > 12000 && y > 12000 { return "Red base area" }
        if abs(x - y) < 1400 { return "Mid lane area" }
        if abs(x + y - 15000) < 1400 { return x < y ? "Upper river" : "Lower river" }
        return x < y ? "Top side" : "Bot side"
    }

    let locations: [ReviewTimeline.Location]
    @State private var selected = 0

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 4).fill(LeagueTheme.navy)
                Path { path in
                    path.addRect(CGRect(x: 12, y: 12, width: 120, height: 120))
                    path.move(to: CGPoint(x: 12, y: 132))
                    path.addLine(to: CGPoint(x: 132, y: 12))
                }
                .stroke(LeagueTheme.bronze, lineWidth: 5)
                Path { path in
                    path.move(to: CGPoint(x: 10, y: 10))
                    path.addLine(to: CGPoint(x: 134, y: 134))
                }
                .stroke(LeagueTheme.magic.opacity(0.5), lineWidth: 7)
                ForEach(Array(locations.enumerated()), id: \.offset) { index, point in
                    Circle()
                        .fill(index == selected ? LeagueTheme.gold : LeagueTheme.red)
                        .frame(width: 10, height: 10)
                        .position(x: CGFloat(point.x) * 144 / 15000, y: 144 - CGFloat(point.y) * 144 / 15000)
                        .zIndex(index == selected ? 1 : 0)
                }
            }
            .frame(width: 144, height: 144)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text("Death locations").leagueLabel()
                Picker("Highlight death", selection: $selected) {
                    ForEach(Array(locations.enumerated()), id: \.offset) { index, point in
                        Text(DeathReviewView.clock(point.seconds)).tag(index)
                    }
                }
                .labelsHidden()
                if locations.indices.contains(selected) {
                    let point = locations[selected]
                    Text("Timeline · " + Self.region(x: Double(point.x), y: Double(point.y)))
                        .font(LeagueTheme.body(11))
                        .foregroundStyle(LeagueTheme.muted)
                }
            }
        }
    }
}

struct ImprovementList: View {
    let report: Performance
    let german: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(german ? "Nächstes Spiel · pro Minute" : "Next game · per minute").leagueLabel()
            ForEach(report.priorities, id: \.metric) { priority in
                VStack(alignment: .leading, spacing: 2) {
                    Text(summary(priority))
                        .font(LeagueTheme.body(13, .semibold)).monospacedDigit().foregroundStyle(LeagueTheme.gold)
                    Text(german ? priority.germanAction : priority.action)
                        .font(LeagueTheme.body(13)).foregroundStyle(LeagueTheme.text)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func summary(_ p: Performance.Priority) -> String {
        let metric = german ? (["CC seconds": "CC-Sekunden", "Vision": "Sichtpunkte"][p.metric] ?? p.metric) : p.metric
        let history = (german ? "Eigener Schnitt" : "Your average") + " (n=\(p.games))"
        var parts = [metric + "  " + p.actual]
        if let tier = p.tier {
            let source = p.sample.map { tier + (german ? " Stichprobe" : " sample") + " (n=\($0))" } ?? tier
            parts.append(source + "  " + p.target)
        }
        if let prior = p.prior { parts.append(history + "  " + prior) }
        return parts.joined(separator: "  ·  ")
    }
}
