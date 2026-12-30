import Foundation

/// Player-selected constraints for a static plan. No match state is accepted.
package struct TFTPreferences: Sendable, Codable, Equatable {
    package var required = Set<String>()
    package var excluded = Set<String>()
    package var traits = Set<String>()
    package var roles = [String:String]()
    package var slots = 8
    package var fill = true
    package var tempo = ""
    package var damage = ""
    package var budget = ""
    package var difficulty = ""
    package init() {}

    package func matches(_ decks:[TFTDeck], catalog:TFTCatalog, alternatives:Bool = false) -> [TFTDeck] {
        let eligible = decks.filter { deck in
            let units = Set(deck.units.map(\.unit.id))
            guard excluded.isDisjoint(with:units), deck.patch.hasPrefix("\(catalog.sourceSet ?? 0).") else { return false }
            let active = deck.activeTraits(catalog)
            let full = units.isSuperset(of:required) && active.isSuperset(of:traits)
            guard alternatives ? !full && (!units.isDisjoint(with:required) || !active.isDisjoint(with:traits)) : full else { return false }
            return (tempo.isEmpty || deck.plan.contains(tempo)) &&
                (damage.isEmpty || damage == deck.damageStyle) &&
                (difficulty.isEmpty || difficulty == deck.complexity) &&
                (budget.isEmpty || budget == deck.priceBand)
        }
        let scored = eligible.map { deck in
            let present = Set(deck.units.map(\.unit.id)).intersection(required).count
            let chosen = Set(deck.core.map(\.unit.id)).intersection(required).count
            let active = deck.activeTraits(catalog).intersection(traits).count
            return (deck,(present+active)*100 + chosen)
        }
        return scored.sorted { a,b in
            if a.1 != b.1 { return a.1 > b.1 }
            if a.0.small != b.0.small { return !a.0.small }
            if a.0.average != b.0.average { return a.0.average < b.0.average }
            return a.0.id < b.0.id
        }.map(\.0)
    }

    /// Show complementary traits found on real matching endboards. Count decks, not games.
    package func partners(_ decks:[TFTDeck],catalog:TFTCatalog) -> [String] {
        let candidates = matches(decks,catalog:catalog)
        var frequencies = [String:Int]()
        for deck in candidates {
            for trait in deck.activeTraits(catalog).subtracting(traits) { frequencies[trait,default:0] += 1 }
        }
        return frequencies.keys.sorted {
            let a = frequencies[$0,default:0], b = frequencies[$1,default:0]
            return a == b ? $0 < $1 : a > b
        }.prefix(5).map { "\($0) · \(frequencies[$0,default:0])/\(candidates.count)" }
    }

    /// Offline example, never assigned a provider rating. Fill desired traits first,
    /// preferring a single unit that completes more than one active breakpoint.
    package func example(catalog c:TFTCatalog) -> TFTDeck? {
        guard !required.isEmpty || !traits.isEmpty, (1...10).contains(slots), required.count <= slots,
              Set(c.traits).isSuperset(of:traits), required.isDisjoint(with:excluded) else { return nil }
        var pool = c.units.filter { !excluded.contains($0.id) }
        var units = pool.filter { required.contains($0.id) }
        guard units.count == required.count else { return nil }
        pool.removeAll { required.contains($0.id) }
        var counts = [String:Int]()
        func add(_ unit:TFTCatalog.Unit) {
            for t in Set(unit.traits) { counts[t,default:0] += 1 }
        }
        for u in units { add(u) }
        let levels = c.traitLevels
        if fill {
            while units.count < slots && !pool.isEmpty {
                func score(_ u:TFTCatalog.Unit) -> Int {
                    u.traits.reduce(0) { total,t in
                        let have = counts[t,default:0]
                        let wanted = traits.contains(t) && have < (levels[t]?.first ?? 1)
                        let breakpoint = levels[t]?.contains(have+1) == true
                        return total + (wanted ? 40 : 0) + (breakpoint ? 9 : 0) + (have > 0 ? 2 : 0) + (traits.contains(t) ? 2 : 0)
                    }
                }
                let scored = pool.map { score($0) }
                guard let best = pool.indices.max(by:{ a,b in
                    if scored[a] != scored[b] { return scored[a] < scored[b] }
                    if pool[a].cost != pool[b].cost { return pool[a].cost > pool[b].cost }
                    return pool[a].id > pool[b].id
                }), scored[best] > 0 else { break }
                let chosen = pool.remove(at:best)
                units.append(chosen)
                add(chosen)
            }
        }
        guard !units.isEmpty else { return nil }
        var parts = [String:Int]()
        let members = units.enumerated().map { index,u -> TFTDeck.Member in
            let core = required.contains(u.id) || (required.isEmpty && index < 3)
            let gear = core ? Array(Self.items(u,catalog:c,role:roles[u.id]).prefix(3)) : []
            let recipes = gear.map { item -> String in
                for piece in item.ingredients { parts[piece,default:0] += 1 }
                return item.name + " · " + item.ingredients.joined(separator:" + ")
            }
            return .init(unit:u,stars:2,core:core,items:gear.map(\.name),recipes:recipes,slot:index)
        }
        let list = counts.keys.sorted().map { c.progress($0,counts[$0,default:0]) }
        let priorities = parts.keys.sorted {
            let a = parts[$0,default:0], b = parts[$1,default:0]
            return a == b ? $0 < $1 : a > b
        }.map { "\($0) ×\(parts[$0,default:0])" }
        let name = members.filter(\.core).prefix(3).map(\.name).joined(separator:" + ")
        let id = "local:" + members.map { $0.unit.id + (roles[$0.unit.id] ?? "") }.joined(separator:"|")
        return TFTDeck(id:id,name:name,tier:"◇",patch:c.version,date:"",rank:"",average:0,sample:0,
                       top4:nil,wins:nil,pick:nil,units:members,traits:list,carousel:priorities)
    }

    package static func items(_ unit:TFTCatalog.Unit,catalog:TFTCatalog,role:String?) -> [TFTCatalog.Item] {
        var p = TFTPlan()
        p.carryName = unit.id
        let inferred = unit.role?.lowercased() ?? ""
        if role == "Support" || (role == nil && inferred.contains("support")) {
            // Static utility examples, TFT Set 19.2 (bundled CommunityDragon snapshot).
            // Only keep recipes that still exist in the selected catalog.
            let utility = ["Morellonomicon", "Red Buff", "Ionic Spark", "Evenshroud", "Sunfire Cape",
                           "Protector’s Vow", "Spear of Shojin"]
            return utility.compactMap { name in
                catalog.items.first { TFTPlan.key($0.name) == TFTPlan.key(name) && $0.components.count == 2 }
            }
        }
        let defensive = role == "Tank" || (role == nil && (inferred.contains("tank") || inferred.contains("front")))
        let names = p.itemOptions(catalog:catalog).filter { $0.holder == (defensive ? p.front : p.dealer) }.map(\.name)
        return names.compactMap { name in catalog.items.first { $0.name == name } }
    }
}

extension TFTCatalog {
    package var traitLevels: [String:[Int]] {
        var result = [String:[Int]]()
        for (id,name) in traitNames ?? [:] { result[name] = thresholds?[id] }
        return result
    }
}

extension TFTDeck {
    package var isExample:Bool { sample == 0 }
    package func activeTraits(_ catalog:TFTCatalog) -> Set<String> {
        var counts = [String:Int]()
        var seen = Set<String>()
        for member in units where seen.insert(member.unit.id).inserted {
            for trait in Set(member.unit.traits) { counts[trait,default:0] += 1 }
        }
        let levels = catalog.traitLevels
        return Set(counts.compactMap { key,value in
            guard let first = levels[key]?.first, value >= first else { return nil }
            return key
        })
    }

    /// UI filter heuristics, separate from provider tier, placement and sample size.
    package var damageStyle:String {
        let roles = core.compactMap { $0.unit.role?.lowercased() }
        let ap = roles.contains { $0.hasPrefix("ap") || $0.contains("caster") }
        let ad = roles.contains { $0.hasPrefix("ad") || $0.contains("physical") || $0.contains("attack") }
        return ap && ad ? "Mixed" : (ap ? "AP" : ad ? "AD" : "—")
    }
    package var priceBand:String { units.contains { $0.unit.cost >= 5 } ? "Legendary" : "Budget" }
    package var complexity:String { units.count > 8 || core.filter({ $0.stars >= 3 }).count > 1 ? "Advanced" : "Simple" }
}
