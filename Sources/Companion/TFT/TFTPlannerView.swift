import SwiftUI
import CompanionCore

/// Both windows edit the same hypothetical board. No game state is captured or inferred.
struct TFTPlannerView: View {
    private enum Section: String, CaseIterable {
        case economy = "Economy", team = "Team", formation = "Formation"
        case items = "Items", augments = "Augments"

        func includes(_ title: String) -> Bool {
            title == rawValue || (self == .team && title == "Matchup")
                || (self == .items && title == "Carousel & anvils")
        }
    }

    @Bindable var reference: TFTReference
    @State private var section = Section.economy
    @State private var resetting = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Practice board").font(.headline)
                    Text("You enter the board, shop and offers. Changes stay here until you quit.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("New plan") { resetting = true }
                    .confirmationDialog("Clear this plan and its pin?", isPresented: $resetting) {
                        Button("Clear plan", role: .destructive) { reference.resetPlan() }
                        Button("Cancel", role: .cancel) {}
                    }
            }
            .padding(.bottom, 12)
            Picker("Plan", selection: $section) {
                ForEach(Section.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .labelsHidden().pickerStyle(.segmented)
            .padding(.bottom, 12)
            Divider()
            if section == .formation {
                ScrollView {
                    TFTFormation(reference: reference)
                    let cards = reference.plan.cards(catalog: reference.catalog)
                    if let matchup = cards.first(where: { $0.title == "Matchup" }) {
                        ForEach(Array(matchup.lines.enumerated()), id: \.offset) { _, line in
                            option(line)
                        }
                    }
                }
            } else {
                editor
            }
            Divider()
            HStack {
                Image(systemName: "square.stack.3d.up")
                Text(reference.catalog?.version ?? "Set data unavailable")
                Spacer()
                if reference.refreshFailed || reference.cached {
                    Label("Offline data · Check Set data", systemImage: "clock")
                } else {
                    Text("Use Set data to look up names or refresh.")
                }
            }
            .font(.caption).foregroundStyle(.secondary)
            .padding(.top, 9)
        }
        .padding(14)
        .frame(minHeight: 504)
    }

    private var editor: some View {
        HStack(alignment: .top, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch section {
                    case .economy: economy
                    case .team, .formation: team
                    case .items: items
                    case .augments: augments
                    }
                }
                .padding(.top, 14)
                .padding(.trailing, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(section)
            .frame(width: 254)
            Divider()
            results
        }
    }

    private var economy: some View {
        Group {
            Picker("Strategy", selection: $reference.plan.style) {
                ForEach(TFTPlan.Style.allCases, id: \.self) { style in
                    Text(style.rawValue).tag(style)
                }
            }
            Divider()
            Group {
                number("Stage", $reference.plan.stage, 1...8)
                number("Round", $reference.plan.round, 1...7)
                number("HP", $reference.plan.health, 1...100)
                number("Level", $reference.plan.level, 1...10)
                number("XP to level", $reference.plan.xpNeeded, 0...100)
            }
            hint("Leave XP at 0 if unknown.")
            Divider()
            number("Gold", $reference.plan.gold, 0...200)
            number("Keep in reserve", $reference.plan.reserve, 0...200)
            hint("Use the reserve to compare rolling versus saving for a level.")
        }
    }

    private var team: some View {
        Group {
            Picker("Enemy threat", selection: $reference.plan.threat) {
                ForEach(TFTPlan.Threat.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
            }
            holders
            Divider()
            field("Board", "Unit A*2, Unit B", $reference.plan.board)
            field("Bench", "One name per copy", $reference.plan.bench)
            field("Shop", "Current choices", $reference.plan.shop)
            field("Wish list", "Units in your plan", $reference.plan.wishList)
            hint("Separate names with commas. Use *2 or *3 on your board or bench for upgraded units. Set data can add names for you.")
        }
    }

    private var holders: some View {
        Group {
            Picker("Carry type", selection: $reference.plan.carry) {
                ForEach(TFTPlan.Carry.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
            }
            HStack {
                field("Carry", "Name", $reference.plan.carryName, single: true)
                field("Tank", "Name", $reference.plan.tankName, single: true)
            }
        }
    }

    private var items: some View {
        Group {
            holders
            Divider()
            HStack {
                Text("Components").font(.headline)
                Spacer()
                Button("Clear") { reference.plan.components = [] }
                    .disabled(reference.plan.components.isEmpty)
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(TFTComponent.standard, id: \.self) { component in
                    componentControl(component)
                }
            }
            Divider()
            field("Carousel or anvil", "Bow, Sword, Unit + Tear", $reference.plan.offers)
            hint("Enter individual components, finished items or units. Choose an enemy threat under Team.")
        }
    }

    private var augments: some View {
        Group {
            field("Augment choices", "Reroll, XP, tank", $reference.plan.augments)
            hint("Enter the names or use categories such as damage, tank, gold, reroll, XP or item. Use semicolons when a name includes a comma.")
            Divider()
            hint("Change your strategy, stage and health in Economy. Update the team and its carries under Team.")
        }
    }

    private func componentControl(_ component: TFTComponent) -> some View {
        let amount = reference.plan.components.filter { $0 == component }.count
        return HStack(spacing: 4) {
            Button {
                reference.plan.components.append(component)
            } label: {
                HStack(spacing: 4) {
                    TFTItemIcon(name: component.name, size: 17)
                    Text(component.rawValue).lineLimit(1).minimumScaleFactor(0.75)
                    Spacer()
                    Text("\(amount)").monospacedDigit().fontWeight(.semibold)
                }
            }
            .help("Add \(component.name)").disabled(reference.plan.components.count >= 20)
            Button {
                if let index = reference.plan.components.lastIndex(of: component) {
                    reference.plan.components.remove(at: index)
                }
            } label: { Image(systemName: "minus.circle") }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(component.name)")
            .disabled(amount == 0)
        }
    }

    private func number(_ label: String, _ amount: Binding<Int>, _ range: ClosedRange<Int>) -> some View {
        let limited = Binding<Int>(get: { amount.wrappedValue }, set: {
            amount.wrappedValue = min(range.upperBound, max(range.lowerBound, $0))
        })
        return HStack {
            Text(label)
            Spacer()
            TextField(label, value: limited, format: .number)
                .textFieldStyle(.roundedBorder)
                .monospacedDigit().multilineTextAlignment(.trailing)
                .frame(width: 58)
                .accessibilityLabel(label)
            Stepper(label, value: limited, in: range).labelsHidden()
        }
    }

    private func field(_ label: String, _ prompt: String, _ text: Binding<String>, single: Bool = false) -> some View {
        let limited = Binding<String>(get: { text.wrappedValue }, set: {
            text.wrappedValue = String($0.prefix(single ? 40 : 1024))
        })
        return VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.callout.weight(.medium))
            TextField(prompt, text: limited, axis: .vertical)
                .lineLimit(1...(single ? 1 : 4))
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel(label)
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var results: some View {
        let cards = reference.plan.cards(catalog: reference.catalog)
        let ordered = cards.filter { section.includes($0.title) } + cards.filter { !section.includes($0.title) }
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(ordered) { card in
                    GroupBox {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(card.title).font(.headline)
                            ForEach(Array(card.lines.enumerated()), id: \.offset) { _, line in
                                option(line)
                            }
                        }
                        .padding(6)
                    }
                }
            }
            .padding(.leading, 12)
            .padding(.vertical, 14)
        }
        .id(section)
    }

    private func option(_ line: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            if let name = TFTItemArt.item(in: line, catalog: reference.catalog) {
                TFTItemIcon(name: name, size: 23)
            }
            Text(verbatim: line)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let text = TFTReferenceNote.pinText(line) {
                Button {
                    reference.setPin(text, source: .plan)
                } label: {
                    Image(systemName: reference.pin == text ? "pin.fill" : "pin")
                }
                .buttonStyle(.plain)
                .help("Pin this snapshot to the TFT overlay")
                .accessibilityLabel("Pin \(line)")
            }
        }
    }
}
