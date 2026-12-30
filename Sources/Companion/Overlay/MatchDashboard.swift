import SwiftUI
import CompanionCore

struct DraftControls: View {
    let model: AppModel
    private var c: Coordinator { model.coordinator }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(model.draftSource).foregroundStyle(LeagueTheme.gold)
                Spacer()
                if c.settings.useOPGG { Button("Retry OP.GG") { c.retryBuild() } }
                Button("Settings") { model.openSettings?() }
            }
            if let note = c.draftReminder { Text(verbatim: note) }
            OpponentPicker(model: model)
            if let page = model.shownRunes {
                HStack {
                    Text(page.keystoneName ?? "Rune page").font(.headline)
                    if model.runeChoice.canSwitch {
                        Toggle("Use matchup page", isOn: Binding(get: { model.preferMatchupRunes },
                                                                set: { model.preferMatchupRunes = $0 }))
                    }
                }
                Text((page.primaryNames + page.secondaryNames + page.shardNames).joined(separator: " · "))
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            if model.draftStep == .finish, model.shownBuild != nil || model.shownRunes != nil {
                HStack {
                    if model.shownRunes != nil {
                        Button("Apply loadout") { model.applyLoadout() }
                    }
                    if model.shownBuild != nil {
                        Button("Apply items only") { model.applyItems() }
                    }
                    if model.applyingDraft { ProgressView().controlSize(.small) }
                }
                .disabled(model.applyingDraft)
                if let feedback = model.shownFeedback, let message = feedback.message {
                    Text(message).foregroundStyle(feedback.succeeded ? LeagueTheme.teal : LeagueTheme.gold)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(12)
        .leaguePanel()
    }
}

struct OpponentPicker: View {
    let model: AppModel
    private var c: Coordinator { model.coordinator }

    var body: some View {
        if let info = c.champSelectInfo, !info.isARAM, c.settings.useOPGG, !info.revealedEnemies.isEmpty {
            Menu {
                Button("Automatic") { c.selectOpponent(nil) }
                ForEach(Array(Set(info.revealedEnemies)).sorted(), id: \.self) { key in
                    if let champion = c.championCatalog?.champion(key: key) {
                        Button(champion.name) { c.selectOpponent(key) }
                    }
                }
            } label: {
                let inferred = c.draftCounters.estimated || c.advisor.enemyInferred
                let mode = c.chosenOpponent != nil ? "Selected" : inferred ? "Estimated" : "Automatic"
                Text("\(mode) · \(c.draftCounters.opponent ?? c.advisor.enemyName ?? "Lane opponent")")
            }
            .fixedSize()
        }
    }
}

struct PracticeEditor: View {
    let model: AppModel
    @State private var lane = Role.mid
    private var c: Coordinator { model.coordinator }
    private var role: Role { c.snapshot?.me?.position.flatMap(Role.init(livePosition:)) ?? lane }

    private func binding<T>(_ path: WritableKeyPath<PracticeRates, T>) -> Binding<T> {
        Binding(get: {
            (c.settings.practiceRates[role.rawValue] ?? PracticeRates())[keyPath: path]
        }, set: { value in
            var settings = c.settings
            settings.practiceRates[role.rawValue, default: PracticeRates()][keyPath: path] = value
            c.updateSettings(settings)
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Practice pace").leagueLabel(color: LeagueTheme.gold, size: 12)
                Spacer()
                if c.snapshot != nil {
                    Text(role.rawValue.uppercased())
                } else {
                    Picker("Role", selection: $lane) {
                        ForEach(Role.allCases, id: \.self) { Text($0.rawValue.uppercased()).tag($0) }
                    }.frame(width: 160)
                }
                Toggle("Pin in lane", isOn: model.setting(\.pinPace))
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

struct MatchDashboard: View {
    let model: AppModel
    let snapshot: LiveGameSnapshot
    private var c: Coordinator { model.coordinator }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            queue
            team("Opponents", snapshot.enemies)
            if let me = snapshot.me { team("Your team", [me] + snapshot.allies) }
            if !snapshot.isHowlingAbyss { PracticeEditor(model: model) }
        }
    }

    private var queue: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Purchase queue").leagueLabel(color: LeagueTheme.gold, size: 12)
                Text(c.buildStatus).font(.caption)
                if c.settings.useOPGG { Button("Retry OP.GG") { c.retryBuild() } }
                Spacer()
                Menu("Add item") {
                    ForEach(c.itemOptions, id: \.id) { item in
                        Button("\(c.displayItem(item)) · \(item.cost)g") { c.queueItem(item.id) }
                            .disabled(c.itemQueue.contains(item))
                    }
                }
                .fixedSize()
                .disabled(c.itemQueue.count >= 6 || c.itemOptions.isEmpty)
            }
            if c.itemQueue.isEmpty, let suggestion = c.displaySuggestion {
                Text("Automatic plan · " + ([suggestion.next.name] + [suggestion.then?.name].compactMap { $0 }).joined(separator: " → "))
                    .foregroundStyle(LeagueTheme.teal).lineLimit(2)
            }
            Text("GankSense only. Manual choices lead the overlay. Purchases leave the list. Select and queue items in League yourself.")
                .font(.caption).foregroundStyle(LeagueTheme.muted)
            ForEach(c.itemQueue, id: \.id) { item in
                HStack {
                    ItemIcon(url: model.itemIconURL(item.id), size: 24, frameColor: LeagueTheme.gold)
                    Text(c.displayItem(item))
                    if c.suggestion?.next.id == item.id {
                        Text("Next").foregroundStyle(LeagueTheme.teal)
                    } else if !c.itemOptions.contains(item) {
                        Text("Currently unavailable").foregroundStyle(LeagueTheme.muted)
                    }
                    Spacer()
                    Button("Remove") { c.removeItem(item.id) }
                }
            }
        }.padding(12).leaguePanel()
    }

    @ViewBuilder private func team(_ name: String, _ players: [Player]) -> some View {
        if !players.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                Text(name + " · equipped spells").leagueLabel(color: LeagueTheme.gold, size: 12)
                ForEach(Array(players.enumerated()), id: \.offset) { _, player in
                    participant(MatchRow(player), rune: player.runes?.keystone?.displayName)
                }
            }.padding(12).leaguePanel()
        }
    }

    private func participant(_ row: MatchRow, rune: String?) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(row.champion).font(.headline).foregroundStyle(row.dead ? LeagueTheme.muted : LeagueTheme.text)
                Text(row.role + (row.level.map { " · Lv \($0)" } ?? "") + (row.dead ? " · Dead" : ""))
                    .font(.caption)
            }.frame(width: 120, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                Text(row.kda ?? "—")
                Text(row.cs.map { "\($0) CS" } ?? "—").font(.caption)
            }.frame(width: 65, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                Text(row.spells.isEmpty ? "—" : row.spells).foregroundStyle(LeagueTheme.teal)
                if let rune { Text(rune).font(.caption) }
            }
            Spacer(minLength: 0)
            HStack(spacing: 3) {
                ForEach(Array(row.items.enumerated()), id: \.offset) { _, id in
                    ItemIcon(url: model.itemIconURL(id), size: 24, frameColor: LeagueTheme.bronze)
                        .help(c.localItemNames[id] ?? c.itemCatalog?.item(id)?.name ?? "Item \(id)")
                }
            }
        }.lineLimit(1).minimumScaleFactor(0.75)
    }
}
