import SwiftUI
import CompanionCore

/// A manually opened view of the current game. Can stay on a spare monitor.
struct LivePaceView: View {
    let coordinator: Coordinator
    @State private var lane = Role.mid
    private var confirmedRole: Role? {
        coordinator.snapshot?.me?.position.flatMap(Role.init(livePosition:))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let pace = coordinator.livePace {
                    table(pace)
                    if let comparison = coordinator.liveComparison {
                        Text(comparison).foregroundStyle(LeagueTheme.gold)
                    }
                    if let timeline = coordinator.paceTimeline {
                        PaceChart(timeline: timeline)
                    } else if coordinator.snapshot?.isRecordable == true {
                        Text("The chart starts at your first recorded minute.")
                            .foregroundStyle(LeagueTheme.muted)
                    }
                } else {
                    Text("Open a Summoner’s Rift match to see your live pace.")
                }
                practice
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(LeagueTheme.navyDeep)
        .foregroundStyle(LeagueTheme.text)
        .environment(\.colorScheme, .dark)
    }

    private func number(_ value: Int?) -> String { value.map { String($0) } ?? "—" }

    private func table(_ pace: LivePace) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(pace.title).leagueLabel(color: LeagueTheme.gold)
            Grid(alignment: .trailing, horizontalSpacing: 22, verticalSpacing: 6) {
                GridRow {
                    Text("Stat").gridColumnAlignment(.leading)
                    Text("Now")
                    Text("Target")
                    Text("Gap")
                    Text("In 5m")
                    Text("Source")
                }.foregroundStyle(LeagueTheme.muted)
                ForEach(pace.rows, id: \.metric) { row in
                    GridRow {
                        Text(row.metric)
                        Text(number(row.current))
                        Text(number(row.target))
                        if let gap = row.gap {
                            Text((gap > 0 ? "+" : "") + String(gap))
                                .foregroundStyle(gap >= 0 ? LeagueTheme.teal : LeagueTheme.gold)
                        } else {
                            Text("—")
                        }
                        Text(number(row.inFive))
                        Text(row.source ?? "—")
                    }
                }
            }
            .font(LeagueTheme.body(14, .medium)).monospacedDigit()
            Text(pace.detail).font(.callout).foregroundStyle(LeagueTheme.gold)
            Text("Gold ≈ wallet + equipped items. Linear targets project full-game rates.")
                .font(.caption).foregroundStyle(LeagueTheme.muted)
        }
    }

    private func binding<T>(_ path: WritableKeyPath<PracticeRates, T>) -> Binding<T> {
        let role = (confirmedRole ?? lane).rawValue
        return Binding(get: {
            (coordinator.settings.practiceRates[role] ?? PracticeRates())[keyPath: path]
        }, set: { value in
            var settings = coordinator.settings
            settings.practiceRates[role, default: PracticeRates()][keyPath: path] = value
            coordinator.updateSettings(settings)
        })
    }

    private var practice: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Practice pace").leagueLabel(color: LeagueTheme.gold)
                Spacer()
                if let confirmedRole {
                    Text(confirmedRole.rawValue.uppercased())
                } else {
                    Picker("Role", selection: $lane) {
                        ForEach(Role.allCases, id: \.self) { Text($0.rawValue.uppercased()).tag($0) }
                    }.frame(width: 160)
                }
            }
            HStack(spacing: 22) {
                let cs = binding(\.cs)
                let gold = binding(\.gold)
                Stepper(String(format: "%.1f CS/min", cs.wrappedValue), value: cs, in: 0...20, step: 0.5)
                Stepper("\(gold.wrappedValue) gold/min", value: gold, in: 0...1500, step: 25)
            }
            Text("Used for each stat missing a next-tier rate. Leave a rate at zero to use your own history when available.")
                .font(.caption).foregroundStyle(LeagueTheme.muted)
        }
        .padding(12).leaguePanel()
    }
}
