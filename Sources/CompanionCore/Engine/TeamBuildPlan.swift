import Foundation

/// Inventory and loadouts describe possible tools. They do not establish range or readiness.
package enum DefensiveTools {
    private static let items: [Int: String] = [
        3157: "Zhonya’s", 3190: "Locket", 3107: "Redemption", 3222: "Mikael’s",
        3140: "QSS", 3139: "Mercurial", 2065: "Shurelya’s", 3814: "Edge spell shield",
        3102: "Banshee spell shield", 3026: "Guardian Angel", 3156: "Maw shield", 6673: "Shieldbow"
    ]
    private static let actives: Set<Int> = [3157, 3190, 3107, 3222, 3140, 3139, 2065]
    private static let spells = ["heal", "barrier", "cleanse", "exhaust", "heilung", "barriere", "läuterung", "erschöpfen"]

    private static func defenses(_ player: Player) -> [String] {
        player.summonerSpellNames.enumerated().compactMap { i, label in
            let key = player.spellKeys.indices.contains(i) ? player.spellKeys[i] : ""
            if !key.isEmpty { return key == "SummonerSmite" ? nil : label }
            return spells.contains(label.lowercased()) || label.lowercased() == "heilen" ? label : nil
        }
    }

    static func lowHealth(_ player: Player) -> String? {
        // List equipped options without claiming that a particular effect can save the player.
        let candidates = player.items.filter { (0..<6).contains($0.slot) && actives.contains($0.itemID) }
        let order = [3157, 3190, 3107, 3222, 3140, 3139, 2065]
        let options = order.compactMap { id -> String? in
            guard let item = candidates.first(where: { $0.itemID == id }), let name = items[id] else { return nil }
            return "\(name) · Slot \(item.slot + 1)"
        }
        let names = options + defenses(player)
        guard !names.isEmpty else { return nil }
        return "Check CD · " + names.prefix(2).joined(separator: " / ")
    }

    static func equipment(_ player: Player) -> String? {
        let names = player.items.compactMap { items[$0.itemID] } + defenses(player)
        return names.isEmpty ? nil : names.joined(separator: " · ")
    }
}

package struct TeamBuildPlan: Equatable, Sendable {
    package let why: String?
    package let ourMix: String
    package let theirMix: String
    package let priorities: [String]
    package let equipment: [String]

    init?(snapshot: LiveGameSnapshot, enemy: ThreatProfile, suggestion: BuildSuggestion?,
          engine: CounterBuildEngine) {
        guard let me = snapshot.me, me.team != .unknown, !snapshot.enemies.isEmpty else { return nil }
        let allies = [me] + snapshot.allies
        let now = snapshot.gameData?.gameTime ?? 0
        let ours = ThreatProfile.analyze(enemies: allies, catalog: engine.catalog, champions: engine.champions,
                                         gameTime: now, classifier: engine.classifier)
        func mix(_ p: ThreatProfile) -> String {
            let percent = Int((p.adShare * 100).rounded())
            return "\(percent)% AD / \(100 - percent)% AP" + (p.heavyCC ? " · Heavy CC" : "")
        }
        ourMix = mix(ours)
        theirMix = mix(enemy)
        var tools = [String]()
        if let mine = DefensiveTools.equipment(me) { tools.append("You · " + mine) }
        for player in snapshot.enemies.prefix(5) where !player.isDead && !player.championName.isEmpty {
            if let names = DefensiveTools.equipment(player) { tools.append(player.championName + " · " + names) }
        }
        equipment = tools
        let classifier = engine.classifier
        func carriers(_ category: CounterCategory) -> [Player] {
            allies.filter { player in player.items.contains { classifier.categories($0.itemID).contains(category) } }
        }
        let antiHeal = carriers(.antiHeal)
        var plan = [String]()
        let known = allies.count == 5 && allies.allSatisfy { player in
            player.hasInventory && player.items.allSatisfy { engine.catalog.item($0.itemID) != nil }
        }
        if enemy.healing >= 0.45 {
            if antiHeal.isEmpty {
                plan.append(known ? "Anti-heal missing · Pick one reliable applier" : "Healing threat · Check anti-heal coverage")
            } else {
                let names = antiHeal.map { $0.championName }.filter { !$0.isEmpty }.prefix(2).joined(separator: ", ")
                plan.append("Anti-heal · " + (names.isEmpty ? "Equipped" : names) + " · Effects don’t stack")
                if antiHeal.allSatisfy(\.isDead) { plan.append("Current anti-heal carriers are dead") }
            }
        }
        if enemy.heavyCC { plan.append("Heavy CC · Tenacity for reducible effects") }
        let tags = engine.champions.champion(id: me.championID)?.tags ?? []
        let frontline = tags.contains("Tank") || tags.contains("Fighter")
        if frontline && enemy.adShare >= 0.6 { plan.append("Front line · Armor against physical damage") }
        if frontline && enemy.adShare <= 0.4 { plan.append("Front line · MR against magic damage") }
        if enemy.armorStack >= 1.1 { plan.append("AD carries · Check armor penetration") }
        if enemy.mrStack >= 1.1 { plan.append("AP carries · Check magic penetration") }
        if frontline && enemy.critCarry { plan.append("Front line · Consider crit reduction") }
        if enemy.shields >= 0.45 && carriers(.antiShield).isEmpty {
            plan.append("Shield threat · Check shield reduction on AD")
        }
        if ours.adShare >= 0.7 { plan.append("Our team leans AD · Watch for armor") }
        if ours.adShare <= 0.3 { plan.append("Our team leans AP · Watch for MR") }
        priorities = plan
        if let suggestion, let item = engine.catalog.item(suggestion.next.id) {
            why = Self.explain(item, classifier: classifier, enemy: enemy, owned: me.items,
                               covered: !antiHeal.isEmpty, reasons: suggestion.reasons)
        } else { why = nil }
    }

    static func explain(_ item: DDItem, classifier: ItemClassifier, enemy: ThreatProfile,
                        owned: [PlayerItem], covered: Bool, reasons: [String]) -> String {
        let cats = classifier.categories(item.id)
        if reasons.contains("starting item") { return "Starting purchase for your role and build" }
        if cats.contains(.antiHeal), enemy.healing >= 0.45 {
            return covered ? "Anti-heal already equipped · Extend coverage only" :
                "Grievous Wounds reduces " + (enemy.reasons[.antiHeal]?.first ?? "enemy healing")
        }
        if enemy.heavyCC && cats.contains(.tenacity) {
            return item.description.lowercased().contains("quicksilver") || [3140, 3139].contains(item.id)
                ? "Cleanse removable control effects" : "Tenacity shortens reducible CC, excluding knockups"
        }
        if enemy.armorStack >= 1.1 && cats.contains(.armorPen) { return "Physical damage against stacked armor" }
        if enemy.mrStack >= 1.1 && cats.contains(.magicPen) { return "Magic damage against stacked MR" }
        if enemy.critCarry && cats.contains(.antiCrit) { return "Reduces critical strike damage" }
        if enemy.shields >= 0.45 && cats.contains(.antiShield) { return "Reduces enemy shields" }
        if !enemy.burstAssassins.isEmpty && !cats.isDisjoint(with: [.spellShield, .stasis, .lifeline]) {
            return "Survive burst from " + enemy.burstAssassins.prefix(2).joined(separator: " / ")
        }
        if enemy.adShare >= 0.6 && (cats.contains(.armor) || item.id == 3047) { return "Armor against physical-heavy opponents" }
        if enemy.adShare <= 0.4 && (cats.contains(.magicResist) || item.id == 3111) { return "MR against magic-heavy opponents" }
        if item.from.contains(where: Set(owned.map(\.itemID)).contains) { return "Complete a component you already own" }
        if item.tags.contains("AttackSpeed") { return "Attack speed for sustained damage" }
        if item.tags.contains("CriticalStrike") { return "Crit chance for stronger basic attacks" }
        if item.isBoots { return "Movement speed for spacing and rotations" }
        let damage = classifier.damageProfile(item.id)
        if damage.ap > damage.ad { return "Ability power for your AP build" }
        if damage.ad > damage.ap { return "Attack damage for your AD build" }
        if item.tags.contains("Health") { return "Health to survive extended fights" }
        return reasons.contains("your queue") ? "First available item in your plan" : "Next eligible step in your build"
    }
}
