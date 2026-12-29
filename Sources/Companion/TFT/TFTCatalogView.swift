import SwiftUI
import CompanionCore

/// Search the selected catalog and copy choices to the shared planner, never into League.
struct TFTCatalogView: View {
    private enum Section: String, CaseIterable {
        case units = "Units", items = "Items", augments = "Augments"
    }

    private enum Destination: String, CaseIterable {
        case board = "Board", bench = "Bench", shop = "Shop", wishList = "Wish list"
        case carry = "Carry", tank = "Tank", offers = "Offers", augments = "Augments"
    }

    @Bindable var reference: TFTReference
    @State private var section = Section.units
    @State private var unitTarget = Destination.board
    @State private var query = ""
    @State private var update = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            source
            Divider()
            if let catalog = reference.catalog {
                controls
                browser(catalog)
                if !update.isEmpty {
                    Text(update).font(.callout.weight(.medium))
                        .accessibilityLabel("Planner update. \(update)")
                }
            } else {
                ContentUnavailableView("No set data", systemImage: "square.stack.3d.up",
                    description: Text("Refresh to look up units, traits, items and augments. You can still type names into the planner and use the offline library."))
            }
        }
        .padding(16)
        .frame(minHeight: 504)
        .onChange(of: section) { _, _ in
            query = ""
            update = ""
        }
    }

    private var source: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(reference.catalog?.version ?? "Set data").font(.headline).fixedSize(horizontal: false, vertical: true)
                Spacer()
                if reference.refreshing { ProgressView().controlSize(.small) }
                Button("Refresh") { reference.refresh() }
                    .disabled(reference.refreshing)
                Toggle("Daily until quit", isOn: Binding(get: { reference.daily }, set: { reference.setDaily($0) }))
                    .toggleStyle(.switch).controlSize(.small)
            }
            if let catalog = reference.catalog, !catalog.itemArtwork.isEmpty || catalog.units.contains(where: { $0.portrait != nil }) {
                HStack {
                    Button("Load item art and portraits") { reference.artwork.load(catalog) }
                        .disabled(reference.refreshing || reference.artwork.loading)
                    if reference.artwork.loading { ProgressView().controlSize(.small) }
                    if reference.artwork.attempted || reference.artwork.loading {
                        Text("\(reference.artwork.images.count) of \(catalog.itemArtwork.count + catalog.units.filter { $0.portrait != nil }.count) images · Offline symbols fill gaps")
                    } else {
                        Text("Fetch the full set of item images from CommunityDragon until quit.")
                    }
                }.font(.caption)
            }
            if reference.refreshFailed {
                Label("Refresh failed. Using the last available data, which may be out of date.", systemImage: "exclamationmark.triangle")
            }
            if let refreshed = reference.refreshed {
                let source = reference.cached ? "Cached on this Mac" : "Fetched"
                Text("\(source) · \(refreshed.formatted(date: .abbreviated, time: .shortened))")
                if reference.cacheFailed {
                    Text("Couldn’t save this update for offline use. It’s available until you quit.")
                }
            } else if reference.catalog != nil {
                Text("Bundled snapshot")
            }
            Text("Refresh contacts CommunityDragon for public set data. Only public set data is saved on this Mac. Check the version against your game. Library recipes are a separate offline snapshot.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var controls: some View {
        VStack(spacing: 10) {
            HStack {
                Picker("Category", selection: $section) {
                    ForEach(Section.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden().pickerStyle(.segmented)
                if section == .units {
                    Picker("Add to", selection: $unitTarget) {
                        ForEach(Destination.allCases.filter { $0 != .augments }, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .frame(width: 174)
                }
            }
            TextField(section == .units ? "Find a unit or trait" : "Find a name or keyword", text: $query)
                .textFieldStyle(.roundedBorder)
        }
    }

    private func matches(_ text: String) -> Bool {
        query.isEmpty || text.localizedStandardContains(query)
    }

    @ViewBuilder private func browser(_ catalog: TFTCatalog) -> some View {
        switch section {
        case .units:
            let units = catalog.units.filter { matches(([$0.name, $0.role ?? ""] + $0.traits).joined(separator: " ")) }
            if units.isEmpty { empty }
            else {
                List(units) { unit in
                    HStack(spacing: 12) {
                        Text("\(unit.cost)g").monospacedDigit().foregroundStyle(.secondary)
                        TFTPortrait(unit:unit)
                        entry(unit.name, (unit.traits + [unit.role].compactMap { $0 }).joined(separator: " · "))
                        addButton(unit.name, to: unitTarget)
                    }.padding(.vertical, 4)
                }
            }
        case .items:
            let items = catalog.items.filter { matches(([$0.name] + $0.ingredients).joined(separator: " ")) }
            if items.isEmpty { empty }
            else {
                List(items) { item in
                    let recipe = item.ingredients.joined(separator: " + ")
                    HStack(spacing: 12) {
                        TFTItemIcon(name: item.name, size: 32)
                        entry(item.name, recipe)
                        if !recipe.isEmpty, let pin = TFTReferenceNote.pinText("\(item.name) = \(recipe)") {
                            Button { reference.setPin(pin, source: .catalog) } label: { Image(systemName: "pin") }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Pin \(item.name) recipe")
                                .help("Pin this recipe")
                        }
                        addButton(item.name, to: .offers)
                    }.padding(.vertical, 4)
                }
            }
        case .augments:
            let augments = catalog.augments.filter { matches($0.name + " " + ($0.detail ?? "")) }
            if augments.isEmpty { empty }
            else {
                List(augments) { augment in
                    HStack(spacing: 12) {
                        if let tier = augment.tier { Text("Tier " + String(tier)) }
                        entry(augment.name, augment.detail ?? "")
                        addButton(augment.name, to: .augments)
                    }.padding(.vertical, 4)
                }
            }
        }
    }

    private var empty: some View {
        ContentUnavailableView("No matches", systemImage: "magnifyingglass",
            description: Text("Try a shorter name or check whether this set includes the entry."))
    }

    private func entry(_ name: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: name).fontWeight(.semibold)
            if !detail.isEmpty {
                Text(verbatim: detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func addButton(_ name: String, to target: Destination) -> some View {
        Button {
            insert(name, into: target)
        } label: {
            Label(target.rawValue, systemImage: "plus")
        }
        .buttonStyle(.bordered)
        .accessibilityLabel("Add \(name) to \(target.rawValue)")
    }

    private func insert(_ name: String, into target: Destination) {
        let path: WritableKeyPath<TFTPlan, String>
        switch target {
        case .board: path = \.board
        case .bench: path = \.bench
        case .shop: path = \.shop
        case .wishList: path = \.wishList
        case .carry: path = \.carryName
        case .tank: path = \.tankName
        case .offers: path = \.offers
        case .augments: path = \.augments
        }
        let current = reference.plan[keyPath: path]
        let value = target == .carry || target == .tank ? name : TFTPlan.appending(name, to: current)
        guard let value, name.count <= 40, value.count <= 1024 else {
            update = "Couldn’t add \(name). Check the length and entries in \(target.rawValue)."
            return
        }
        reference.plan[keyPath: path] = value
        update = "\(target.rawValue) · \(name) added"
    }
}
