import SwiftUI
import CompanionCore

struct BlindRoles: View {
    let coordinator: Coordinator
    var compact = false

    private var label: String {
        guard let role = coordinator.assumedRole else { return "Choose role" }
        let name = role == .adc ? "ADC" : role.rawValue.capitalized
        return coordinator.roleChosen ? "Role · \(name)" : "Role assumed · \(name)"
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(label).font(LeagueTheme.body(11, .semibold)).foregroundStyle(LeagueTheme.gold)
            if !compact {
                ForEach(Role.allCases, id: \.self) { role in
                    Button(role.rawValue.uppercased()) { coordinator.chooseBlindRole(role) }
                        .buttonStyle(.plain)
                        .font(LeagueTheme.body(11, .semibold))
                        .foregroundStyle(coordinator.assumedRole == role ? LeagueTheme.teal : LeagueTheme.text)
                }
            }
        }
        .help("Estimated from OP.GG role samples when available. Choose your role in the full banner.")
    }
}

struct ARAMColumn: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("ARAM · Start").leagueLabel(color: LeagueTheme.gold)
                ForEach(Array((model.shownBuild?.starter ?? []).enumerated()), id: \.offset) { _, id in
                    ItemIcon(url: model.itemIconURL(id), size: 24, frameColor: LeagueTheme.bronze)
                        .help(model.coordinator.localItemNames[id] ?? model.coordinator.itemCatalog?.item(id)?.name ?? "")
                }
            }
            if !model.coordinator.benchRecords.isEmpty {
                Text("Bench · Your recent ARAM games · League client")
                    .font(LeagueTheme.body(11, .medium)).foregroundStyle(LeagueTheme.muted)
                Text(model.coordinator.benchRecords.map { row in
                    let record = row.games == 0 ? "—" : "\(row.wins)W \(row.games - row.wins)L"
                    return "\(row.name) \(record)"
                }.joined(separator: "  ·  "))
                .font(LeagueTheme.body(11)).foregroundStyle(LeagueTheme.text)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
