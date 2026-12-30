import Charts
import SwiftUI
import CompanionCore

/// Same observations and comparison labels in the live window and the saved review.
struct PaceChart: View {
    let timeline: PaceTimeline
    @State private var metric = PaceMetric.cs
    @State private var selection: Int?

    var body: some View {
        if let series = timeline.series.first(where: { $0.metric == metric }) ?? timeline.series.first {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text("By minute").leagueLabel()
                    Spacer()
                    Picker("Metric", selection: Binding(get: { series.metric }, set: { metric = $0 })) {
                        ForEach(timeline.series, id: \.metric) { line in
                            Text(line.metric.rawValue).tag(line.metric)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
                graph(series)
                readout(series)
                if !series.projected.isEmpty, let tier = timeline.tierLabel {
                    Text("\(tier) · Dashed line estimates pace from a full-game rate.")
                        .font(.caption).foregroundStyle(LeagueTheme.gold)
                } else {
                    Text("No matching next-tier rate for this stat.")
                        .font(.caption).foregroundStyle(LeagueTheme.muted)
                }
                Text(series.previous.isEmpty ? "No earlier readings in the same role and queue." :
                        "Prior average uses up to 20 earlier games in the same role and queue.")
                    .font(.caption).foregroundStyle(LeagueTheme.muted)
                if series.metric == .gold {
                    Text("Gold ≈ wallet + equipped items. Sales and consumables affect the estimate.")
                        .font(.caption).foregroundStyle(LeagueTheme.muted)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func graph(_ series: PaceTimeline.Series) -> some View {
        let last = max(2, series.actual.last?.minute ?? 0, series.projected.last?.minute ?? 0,
                       series.previous.last?.minute ?? 0)
        return Chart {
            ForEach(series.previous, id: \.minute) { point in
                LineMark(x: .value("Minute", point.minute), y: .value("Prior average", point.value),
                         series: .value("Line", "Prior \(point.segment)"))
                    .foregroundStyle(LeagueTheme.magic)
                    .symbol(.square)
                    .symbolSize(14)
            }
            ForEach(series.projected, id: \.minute) { point in
                LineMark(x: .value("Minute", point.minute), y: .value("Next tier estimate", point.value),
                         series: .value("Line", "Projection"))
                    .foregroundStyle(LeagueTheme.gold)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .symbol(.diamond)
                    .symbolSize(9)
            }
            ForEach(series.actual, id: \.minute) { point in
                LineMark(x: .value("Minute", point.minute), y: .value("You", point.value),
                         series: .value("Line", "You \(point.segment)"))
                    .foregroundStyle(LeagueTheme.teal)
                    .symbol(.circle)
                    .symbolSize(16)
            }
            if let selection {
                RuleMark(x: .value("Selected minute", selection)).foregroundStyle(LeagueTheme.muted)
            }
        }
        .chartXScale(domain: 0...last)
        .chartXSelection(value: $selection)
        .frame(height: 145)
    }

    private func readout(_ series: PaceTimeline.Series) -> some View {
        let minute = selection ?? series.actual.last?.minute ?? 0
        let actual = series.actual.first { $0.minute == minute }
        let previous = series.previous.first { $0.minute == minute }
        let projected = series.projected.first { $0.minute == minute }
        return HStack(spacing: 10) {
            Text("\(minute):00")
            Text("You \(actual.map { String($0.value) } ?? "—")").foregroundStyle(LeagueTheme.teal)
            if let previous, let count = previous.sampleSize {
                Text("Prior \(previous.value) (n=\(count))").foregroundStyle(LeagueTheme.magic)
            }
            if let projected {
                Text("Tier ≈\(projected.value)").foregroundStyle(LeagueTheme.gold)
            }
        }
        .font(LeagueTheme.body(12, .medium)).monospacedDigit()
        .lineLimit(1).minimumScaleFactor(0.75)
    }
}
