import Foundation

/// A manually populated planning sheet. There is deliberately no game-session input, scouting,
/// match prediction, live shop access or action API. Expenses are independent what-if scenarios.
public struct TFTPlan: Equatable, Sendable {
    public enum Style: String, CaseIterable, Sendable {
        case standard = "Standard", reroll = "Reroll", fast = "Fast 8"
    }

    public enum Threat: String, CaseIterable, Sendable {
        case mixed = "Mixed", physical = "Physical", magic = "Magic", dive = "Dive"
        case burst = "Burst", healing = "Healing", armor = "Armor"
    }

    public enum Carry: String, CaseIterable, Sendable {
        case physical = "Physical", caster = "Caster", fighter = "Fighter"
    }

    public var gold = 50
    public var reserve = 30
    public var level = 6
    /// XP remaining to next level. Zero means unknown.
    public var xpNeeded = 0
    public var stage = 3
    public var round = 2
    public var health = 100
    public var style = Style.standard
    public var threat = Threat.mixed
    public var carry = Carry.physical
    public var automaticRole = true

    private func unit(_ name: String, _ catalog: TFTCatalog?) -> TFTCatalog.Unit? {
        catalog?.units.first { $0.id == name || Self.key($0.name) == Self.key(name) }
    }

    package func effectiveCarry(_ catalog: TFTCatalog?) -> Carry {
        guard automaticRole, let role = unit(carryName, catalog)?.role?.lowercased() else { return carry }
        if role.contains("fighter") || role.contains("assassin") || role.contains("tank") { return .fighter }
        if role.contains("caster") || role.contains("magic") || role.hasPrefix("ap") { return .caster }
        return .physical
    }

    package func tankWarning(_ catalog: TFTCatalog?) -> String? {
        guard let role = unit(tankName, catalog)?.role?.lowercased(),
              !["tank", "front", "fighter", "juggernaut", "bruiser"].contains(where: role.contains) else { return nil }
        return "Check the tank choice · this unit has no frontline role."
    }
    public var carryName = ""
    public var tankName = ""
    public var board = ""
    public var bench = ""
    public var shop = ""
    public var wishList = ""
    public var offers = ""
    public var augments = ""
    public var components: [TFTComponent] = []

    public init() {}

    public struct Card: Identifiable, Equatable, Sendable {
        public let title: String
        public let lines: [String]
        public var id: String { title }

        init(_ title: String, _ details: [String]) {
            self.title = title
            lines = details.map {
                let text = TFTReferenceNote.compact($0)
                guard text.count > TFTReferenceNote.limit else { return text }
                return String(text.prefix(TFTReferenceNote.limit - 1)) + "…"
            }
        }
    }

    public func cards(catalog: TFTCatalog? = nil) -> [Card] {
        if automaticRole {
            var resolved = self
            resolved.carry = effectiveCarry(catalog)
            resolved.automaticRole = false
            return resolved.cards(catalog: catalog)
        }
        let team = Team(self, catalog: catalog)
        let items = itemOptions(catalog: catalog)
        return [
            Card("Economy", economy(team)),
            Card("Team", teamOptions(team, catalog: catalog)),
            Card("Matchup", matchup),
            Card("Items", crafting(items)),
            Card("Carousel & anvils", selections(items, team: team)),
            Card("Augments", augmentOptions(team, catalog: catalog))
        ]
    }

    private static func labels(_ input: String) -> [String] {
        let explicit = input.contains { $0 == ";" || $0.isNewline }
        return input.split { $0 == ";" || $0.isNewline || (!explicit && $0 == ",") }
            .map { TFTReferenceNote.compact(String($0)) }.filter { !$0.isEmpty }
    }

    public static func names(_ input: String) -> [String] {
        labels(input).prefix(24).filter { $0.count <= 40 }
    }

    public static func appending(_ name: String, to list: String) -> String? {
        let existing = labels(list)
        let clean = TFTReferenceNote.compact(name)
        guard !name.contains(where: { $0 == ";" || $0.isNewline }), !clean.isEmpty, clean.count <= 40,
              existing.count < 24, existing.allSatisfy({ $0.count <= 40 }) else { return nil }
        let combined = existing + [clean]
        if combined.contains(where: { $0.contains(",") }) {
            return combined.joined(separator: "; ") + ";"
        }
        return combined.joined(separator: ", ")
    }

    static func key(_ name: String) -> String {
        TFTReferenceNote.compact(name).lowercased().replacingOccurrences(of: "’", with: "'")
    }

    var dealer: String {
        let name = String(TFTReferenceNote.compact(carryName).prefix(40))
        return name.isEmpty ? "Carry" : name
    }

    var front: String {
        let name = String(TFTReferenceNote.compact(tankName).prefix(40))
        return name.isEmpty ? "Tank" : name
    }

    struct Team {
        let units: [String: TFTCatalog.Unit]
        var traits = [String: Int]()
        var field = Set<String>()
        var copies = [String: Int]()
        var names = [String: String]()
        var wants = Set<String>()
        var stock = [String: Int]()
        var incomplete = false

        init(_ plan: TFTPlan, catalog: TFTCatalog?) {
            // Different sets or special variants can share a name. Never guess its traits or cost.
            units = Dictionary(grouping: catalog?.units ?? [], by: { key($0.name) })
                .compactMapValues { $0.count == 1 ? $0[0] : nil }
            for (list, onBoard) in [(plan.board, true), (plan.bench, false)] {
                for piece in TFTPlan.names(list) {
                    let parts = piece.components(separatedBy: "*")
                    let name = TFTReferenceNote.compact(parts[0])
                    let id = key(name)
                    let stars = parts.count == 1 ? "1" : parts[1]
                    guard parts.count <= 2, !id.isEmpty, ["1", "2", "3"].contains(stars) else {
                        incomplete = true
                        continue
                    }
                    names[id] = name
                    copies[id, default: 0] += stars == "3" ? 9 : stars == "2" ? 3 : 1
                    if onBoard, field.insert(id).inserted {
                        guard let unit = units[id] else { incomplete = true; continue }
                        for trait in Set(unit.traits) { traits[trait, default: 0] += 1 }
                    }
                }
            }
            for name in TFTPlan.names(plan.wishList) + [plan.carryName, plan.tankName] {
                let label = TFTReferenceNote.compact(name)
                guard !label.isEmpty, label.count <= 40 else { continue }
                names[key(label)] = label
                wants.insert(key(label))
            }
            for name in TFTPlan.names(plan.shop) {
                stock[key(name), default: 0] += 1
                names[key(name)] = name
            }
        }

        func overlap(_ id: String) -> String? {
            guard !field.contains(id), let unit = units[id] else { return nil }
            return unit.traits.sorted().compactMap { trait in
                traits[trait].map { "\(trait) \($0)→\($0 + 1)" }
            }.first
        }

        func upgrade(_ id: String, available: Int) -> String? {
            let count = copies[id] ?? 0
            guard count > 0 || available >= 3 else { return nil }
            guard count < 9 else { return "3★ copies owned" }
            let target = count < 3 ? 3 : 9
            let star = target == 3 ? "2★" : "3★"
            let needed = target - count
            return needed <= available ? "+\(needed) → \(star)" : "\(count)/\(target) toward \(star)"
        }

        /// Examples with the same role and at least one of the original unit's traits.
        /// Show why they are comparable, without treating role metadata as a power ranking.
        func alternatives(_ name: String) -> [String] {
            guard let primary = units[key(name)], let role = primary.role else { return [] }
            let candidates = units.values.filter {
                $0.id != primary.id && $0.role == role && !Set($0.traits).isDisjoint(with: primary.traits)
            }.sorted { ($0.cost, $0.name) < ($1.cost, $1.name) }
            return candidates.prefix(2).compactMap { unit in
                guard let trait = unit.traits.first(where: primary.traits.contains) else { return nil }
                return "Alternative to \(primary.name) · \(unit.name) (\(unit.cost)g) · \(role) · \(trait)"
            }
        }

        var close: [String] { copies.keys.filter { copies[$0] == 2 || copies[$0] == 8 }.sorted() }
    }

    private func interest(_ amount: Int) -> Int { min(5, max(amount, 0) / 10) }

    private func expense(_ cost: Int) -> String {
        let left = gold - cost
        guard left >= 0 else { return "\(cost)g · short \(-left)g" }
        let loss = interest(gold) - interest(left)
        let change = loss == 0 ? "" : " · −\(loss) interest"
        return "\(cost)g → \(left)g left\(change)" + (left < reserve ? " · below reserve" : "")
    }

    private func economy(_ team: Team) -> [String] {
        guard (0...999).contains(gold), (0...999).contains(reserve), (0...999).contains(xpNeeded),
              (1...10).contains(level), (1...8).contains(stage), (1...7).contains(round) else {
            return ["Check the entered stage, round, level, gold, reserve and XP."]
        }
        let income = interest(gold)
        let next = income == 5 ? "at normal cap" : "\(10 - gold % 10)g to next interest"
        let rolls = max(0, gold - reserve) / 2
        var rows = [
            levelRoute(team),
            "Hold \(gold)g · +\(income) interest · \(next)",
            "Reserve \(reserve)g · \(rolls) refreshes at 2g before purchases · \(gold - rolls * 2)g left"
        ]
        if xpNeeded > 0 {
            let cost = ((xpNeeded + 3) / 4) * 4
            rows.append("Level · \(xpNeeded) XP at 4g per 4 XP · " + expense(cost))
        } else {
            rows.append("Enter remaining XP for the cost to level and the interest trade-off.")
        }
        if health <= 35 {
            rows.append("Low health · compare immediate upgrades with the extra unit from leveling. Saving risks another loss.")
        } else if !team.close.isEmpty {
            rows.append("One copy away · a roll can miss. Holding keeps interest and a natural shop refresh.")
        } else {
            rows.append("No near upgrades entered · leveling adds a slot. Holding preserves flexibility for the next shop.")
        }
        rows.append("Standard economy examples. Check XP, shop cost, modifiers and extra slots in your game.")
        return rows
    }

    /// Illustrative tempo routes, not set-specific shop odds or forecasts.
    private func levelRoute(_ team: Team) -> String {
        let now = stage * 10 + round
        let route = [(11, 1), (21, 4), (25, 5), (32, 6), (41, 7), (style == .fast ? 42 : 45, 8), (55, 9)]
        if style == .reroll, now >= 31 {
            if let cost = team.units[Self.key(dealer)]?.cost, (1...3).contains(cost) {
                return "Reroll example · \(dealer) (\(cost)g) at level \(cost + 4) · compare shop odds before leveling."
            }
            return "Reroll example · 1g at level 5, 2g at 6, 3g at 7. Check the shop odds for your target."
        }
        let typical = route.last { $0.0 <= now }?.1 ?? 1
        let next = route.first { $0.0 > now }.map { " · \($0.1) at \($0.0 / 10)-\($0.0 % 10)" } ?? ""
        return "\(style.rawValue) example · \(stage)-\(round) level \(typical)\(next) · entered level \(level)"
    }

    private func teamOptions(_ team: Team, catalog: TFTCatalog?) -> [String] {
        var rows = [String]()
        // Keep every trait and target visible even if the group needs several pins.
        func list(_ label: String, _ values: [String], separator: String) {
            var line = label
            for value in values {
                if line != label && line.count + separator.count + value.count > TFTReferenceNote.limit {
                    rows.append(line)
                    line = label
                }
                line += (line == label ? "" : separator) + value
            }
            if line != label { rows.append(line) }
        }
        let traits = team.traits.keys.sorted().map { catalog?.progress($0, team.traits[$0] ?? 0) ?? "\($0) ×\(team.traits[$0] ?? 0)" }
        list("Distinct units · ", traits, separator: " · ")
        if team.incomplete { rows.append("Partial count · check *2 / *3 suffixes and catalog coverage. Only known units add traits.") }
        list("One copy away · ", team.close.compactMap { team.names[$0] }, separator: ", ")
        let missing = team.wants.filter { team.copies[$0] == nil }.sorted()
        list("Still looking for · ", missing.compactMap { team.names[$0] }, separator: ", ")
        for id in team.stock.keys.sorted() {
            let available = team.stock[id] ?? 1
            let count = team.copies[id] ?? 0
            let needed = min(available, max(0, (count < 3 ? 3 : 9) - count))
            var details = [team.names[id] ?? id]
            if team.wants.contains(id) { details.append("planned") }
            if let role = team.units[id]?.role { details.append(role) }
            if let upgrade = team.upgrade(id, available: available) { details.append(upgrade) }
            if let overlap = team.overlap(id) { details.append(overlap) }
            if details.count == 1 { details.append("new option") }
            if let cost = team.units[id]?.cost, (1...10).contains(cost), needed > 0, (0...999).contains(gold) {
                details.append("×\(needed) " + expense(cost * needed))
            }
            rows.append(details.joined(separator: " · "))
        }
        for id in team.copies.keys.sorted() where !team.field.contains(id) {
            var details = ["Bench · \(team.names[id] ?? id)"]
            if team.wants.contains(id) { details.append("planned") }
            if let overlap = team.overlap(id) { details.append(overlap) }
            if let upgrade = team.upgrade(id, available: 0) { details.append(upgrade) }
            if let role = team.units[id]?.role { details.append(role) }
            if details.count == 1 { details.append("compare stars and role before swapping") }
            rows.append(details.joined(separator: " · "))
        }
        rows += team.alternatives(carryName)
        if Self.key(carryName) != Self.key(tankName) { rows += team.alternatives(tankName) }
        if team.copies.isEmpty { rows.append("Board and bench accept repeats. Unit*2 counts as three copies, Unit*3 as nine.") }
        if team.stock.isEmpty { rows.append("Enter shop names to compare upgrade paths, shared traits and individual costs.") }
        else { rows.append("Each row assumes the same starting gold. Extra traits show counts before any swap or emblem.") }
        return rows
    }

    private var matchup: [String] {
        let placement = carry == .fighter ? "second row behind the tank" : "back row away from the first target"
        let defense = switch threat {
        case .mixed: "Mixed · a central tank can draw focus. Split secondary damage to limit splash."
        case .physical: "Physical · test an armor holder opposite their damage lane and keep support units off the front."
        case .magic: "Magic · magic resistance on the first target buys time. Spread damage dealers against large spells."
        case .dive: "Dive · compare a side guard beside your carry with a corner decoy. Leave the carry an escape hex."
        case .burst: "Burst · a second frontliner and staggered backline reduce the cost of the first cast."
        case .healing: "Healing · a durable wound holder helps sustain coverage. Repeated wounds may overlap."
        case .armor: "Armor · compare physical armor reduction with a secondary magic damage source."
        }
        return ["\(front) · front row", "\(dealer) · \(placement)", defense,
                "Contested carry · compare a backup with the same item needs against spending more on copies."]
    }

    private func augmentOptions(_ team: Team, catalog: TFTCatalog?) -> [String] {
        let options = Self.names(augments)
        let effects = Dictionary(grouping: catalog?.augments ?? [], by: { Self.key($0.name) })
        let healthPressure = health <= 35 || stage >= 5
        let econ = healthPressure ? "delayed value has less time to pay back" : "delayed value can fund later levels"
        let roll = style == .reroll || !team.close.isEmpty ? "supports repeated shops for upgrades" : "needs a clear copy target"
        let xp = style == .fast ? "supports the planned early level 8" : "another slot can change shop odds for rerolls"
        let tank = "\(front) uptime gives \(dealer) more time"
        let damage = carry == .caster ? "compare cast speed and spell scaling" : "compare attack uptime and damage scaling"
        let item = components.isEmpty ? "flexibility depends on future drops" : "compare with missing recipe components"
        guard !options.isEmpty else {
            return ["Rolls · \(roll)", "XP · \(xp)", "Gold · \(econ)", "Durability · \(tank)", "Damage · \(damage)", "Items · \(item)"]
        }
        let traits = (catalog?.traits ?? []).sorted { $0.count > $1.count }
        let lines = options.map { name in
            if let trait = traits.first(where: { Self.key(name).hasPrefix(Self.key($0) + " ") }) {
                let count = team.traits[trait] ?? 0
                let planned = team.wants.filter { !team.field.contains($0) && team.units[$0]?.traits.contains(trait) == true }
                return "\(name) · \(catalog?.progress(trait, count) ?? trait) on board · \(planned.count) planned additions"
            }
            let matches = effects[Self.key(name)] ?? []
            let detail = matches.count == 1 ? matches.first?.detail : nil
            // Manual categories are useful even offline. Never infer effects from an
            // unknown title such as “Gold Destiny” just because it includes “gold”.
            let text = Self.key(detail ?? (name.contains(" ") ? "" : name))
            let words = Set(text.split { !$0.isLetter }.map(String.init))
            let value: String
            if !words.isDisjoint(with: ["refresh", "refreshes", "reroll", "rerolls", "rolling", "rolldown"]) { value = roll }
            else if !words.isDisjoint(with: ["xp", "experience", "level", "leveling"]) { value = xp }
            else if !words.isDisjoint(with: ["item", "items", "component", "components", "anvil", "anvils", "forge"]) { value = item }
            else if !words.isDisjoint(with: ["gold", "interest", "economy", "money"]) { value = econ }
            else if !words.isDisjoint(with: ["tank", "shield", "resist", "armor", "durability"]) { value = tank }
            else if !words.isDisjoint(with: ["damage", "attack", "ap", "ad"]) { value = damage }
            else { value = "check the tooltip for holders, trait conditions and timing" }
            return "\(name) · \(value)"
        }
        return lines + ["Keyword prompts only. Check each tooltip for the actual effect and its conditions."]
    }
}
