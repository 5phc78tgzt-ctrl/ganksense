import Foundation

extension TFTPlan {
    struct Option {
        var name: String
        var ingredients: [TFTComponent]
        var missing: [TFTComponent]
        var holder: String?
        var reason: String?
        var order = Int.max

        var formula: String { ingredients.map(\.rawValue).joined(separator: " + ") }
        var fit: String { [name, holder, reason].compactMap { $0 }.joined(separator: " · ") }
    }

    /// The catalog controls every pairing. Named examples affect explanation and order only.
    /// Unknown or changed recipes are never reconstructed using the older bundled ingredients.
    func itemOptions(catalog: TFTCatalog?) -> [Option] {
        let carry = effectiveCarry(catalog)
        let damage: [String] = switch carry {
        case .physical: ["Guinsoo’s Rageblade", "Infinity Edge", "Last Whisper", "Deathblade", "Kraken’s Fury", "Giant Slayer"]
        case .caster: ["Spear of Shojin", "Jeweled Gauntlet", "Blue Buff", "Rabadon’s Deathcap",
                       "Archangel’s Staff", "Void Staff", "Nashor’s Tooth"]
        case .fighter: ["Bloodthirster", "Titan’s Resolve", "Sterak’s Gage", "Hand of Justice", "Striker’s Flail"]
        }
        let defense = ["Gargoyle Stoneplate", "Warmog’s Armor", "Sunfire Cape", "Protector’s Vow",
                       "Dragon’s Claw", "Bramble Vest", "Steadfast Heart", "Spirit Visage",
                       "Adaptive Helm", "Ionic Spark", "Evenshroud", "Crownguard"]
        let counter: [String] = switch threat {
        case .physical: ["Bramble Vest", "Steadfast Heart"]
        case .magic: ["Dragon’s Claw", "Adaptive Helm"]
        case .dive: ["Edge of Night", "Quicksilver"]
        case .burst: ["Edge of Night", "Steadfast Heart"]
        case .healing: ["Sunfire Cape", carry == .caster ? "Morellonomicon" : "Red Buff"]
        case .armor: carry == .caster ? ["Ionic Spark", "Void Staff"] : ["Last Whisper", "Evenshroud"]
        case .mixed: []
        }
        let tank = Set(defense.map(Self.key))
        let priority = (counter + damage + defense).map(Self.key)
        let pairs = catalog?.items.map { ($0.name, $0.components) }
            ?? TFTRecipeBook.standard.map { ($0.name, [$0.first, $0.second]) }
        var options = [Option]()
        for (name, pair) in pairs where pair.count == 2 && pair.allSatisfy(TFTComponent.standard.contains) {
            var held = components
            var missing = [TFTComponent]()
            for part in pair {
                if let index = held.firstIndex(of: part) { held.remove(at: index) }
                else { missing.append(part) }
            }
            let key = Self.key(name)
            var choice = Option(name: name, ingredients: pair, missing: missing)
            if let index = priority.firstIndex(of: key) {
                choice.order = index
                choice.holder = tank.contains(key) ? front : dealer
                choice.reason = tank.contains(key) ? "frontline" : carry.rawValue.lowercased()
                if index < counter.count {
                    choice.reason = threat == .armor && carry == .caster ? "magic route" : "vs \(threat.rawValue.lowercased())"
                }
            }
            options.append(choice)
        }
        return options.sorted { a, b in
            a.order == b.order ? a.name < b.name : a.order < b.order
        }
    }

    func crafting(_ items: [Option]) -> [String] {
        guard !items.isEmpty else { return ["No verified standard pairs in this catalog. Check the in-game recipe."] }
        var rows = items.filter { $0.missing.isEmpty }.map { "Ready · \($0.fit) · \($0.formula)" }
        if components.isEmpty {
            rows.append("Select loose components to see builds and one-piece gaps.")
        } else if rows.isEmpty {
            rows.append("No complete standard recipe with these components.")
        }
        let gaps = items.filter { $0.missing.count == 1 && $0.holder != nil }
        rows += gaps.prefix(5).map { "Add \($0.missing[0].rawValue) · \($0.fit) · \($0.formula)" }
        for holder in [dealer, front] {
            if let item = items.first(where: { $0.holder == holder && $0.missing.count == 2 }) {
                rows.append("Example · \(item.fit) · \(item.formula)")
            }
        }
        rows.append("Alternative recipes may share the same component. Check holder roles and effects in the client.")
        return rows
    }

    func selections(_ items: [Option], team: Team) -> [String] {
        let labels = Self.names(offers)
        guard !labels.isEmpty else {
            var seen = Set<TFTComponent>()
            var rows = [String]()
            for item in items where item.missing.count == 1 && item.holder != nil {
                if seen.insert(item.missing[0]).inserted {
                    rows.append("Component · \(item.missing[0].rawValue) completes \(item.fit)")
                }
            }
            rows.append("Enter component, champion or full item choices. Example carousel entry · Ahri + Sword")
            return rows
        }
        func part(_ name: String) -> TFTComponent? {
            TFTComponent.standard.first { Self.key($0.name) == Self.key(name) || Self.key($0.rawValue) == Self.key(name) }
        }
        func unit(_ name: String) -> String? {
            let id = Self.key(name)
            guard team.units[id] != nil || team.names[id] != nil else { return nil }
            if let upgrade = team.upgrade(id, available: 1) { return "\(name) · \(upgrade)" }
            if let shared = team.overlap(id) { return "\(name) · \(shared)" }
            return "\(name) · " + (team.wants.contains(id) ? "planned" : "compare role and board space")
        }
        return labels.map { name in
            if let item = items.first(where: { Self.key($0.name) == Self.key(name) }) {
                return item.holder == nil ? "\(name) · check holder fit in the tooltip" : item.fit
            }
            let parts = name.components(separatedBy: "+").map(TFTReferenceNote.compact)
            if parts.count <= 2, let label = parts.last, let component = part(label) {
                let match = items.first { $0.missing == [component] }
                let unitLabel = parts.count == 2 ? (unit(parts[0]) ?? parts[0]) + " · " : ""
                let effect = match.map { " → \($0.fit)" } ?? " · no one-piece gap"
                return "\(unitLabel)\(component.rawValue)\(effect)"
            }
            return unit(name) ?? "\(name) · unknown choice, check spelling or catalog coverage"
        }
    }
}
