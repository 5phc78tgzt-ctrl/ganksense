import Foundation

public enum OverlayPreset: String, CaseIterable, Codable, Sendable {
    case minimal, standard, everything
}

public enum OverlayModule: String, CaseIterable, Codable, Sendable {
    case vision, defense, insights, timers, goal, nextBuy, shopping, pace, augments, damage, spike, jungler, gold, spells, coaching

    public var title: String {
        switch self {
        case .coaching: "Coaching tip"
        case .pace: "Live pace"
        case .spells: "Enemy spell loadouts"
        case .insights: "Match and respawn"
        case .timers: "Buffs and objectives"
        case .vision: "Play style and vision"
        case .goal: "Goal"
        case .nextBuy: "Next item"
        case .shopping: "Shopping and components"
        case .augments: "Augments"
        case .damage: "Team builds and damage"
        case .defense: "Defensive tools"
        case .spike: "Spike"
        case .jungler: "Jungler"
        case .gold: "Item value"
        }
    }

    package static let recommended: Set<Self> = [.jungler, .nextBuy]

    public static func ordered(_ saved: [Self]) -> [Self] {
        var seen = Set<Self>()
        return (saved + allCases).filter { seen.insert($0).inserted }
    }
}

public enum OverlayMoment: String, Sendable, Equatable {
    case alive, tab, dead, shop, start

    public static func resolve(tab: Bool, dead: Bool, time: Double, starting: Bool, shop: Bool = false) -> Self {
        if tab { return .tab }
        if dead { return .dead }
        if shop { return .shop }
        if starting, time > 0, time < 90 { return .start }
        return .alive
    }

    public func modules(_ preset: OverlayPreset) -> Set<OverlayModule> {
        switch self {
        case .alive: []
        case .start: [.nextBuy]
        case .shop: [.nextBuy, .shopping]
        case .dead where preset == .minimal: [.insights, .shopping]
        case .dead: [.insights, .timers, .coaching, .shopping]
        case .tab where preset == .minimal: [.timers, .nextBuy, .gold]
        case .tab where preset == .standard: [.gold, .damage, .timers, .nextBuy, .jungler]
        case .tab: Set(OverlayModule.allCases)
        }
    }

    package func includes(_ module: OverlayModule, preset: OverlayPreset, pins: Set<OverlayModule>,
                          custom: [String: Bool]) -> Bool {
        pins.contains(module) || (custom[rawValue + "." + module.rawValue] ?? modules(preset).contains(module))
    }

    package func cards(preset: OverlayPreset, ordered: [OverlayModule], pins: Set<OverlayModule>,
                       available: Set<OverlayModule>, custom: [String: Bool], alert: Bool) -> [OverlayModule] {
        let cap = switch self {
        case .alive, .shop, .start: 2
        case .dead: 4
        case .tab: preset == .everything ? Int.max : 6
        }
        let order = OverlayModule.ordered(ordered).filter { available.contains($0) }
        let pinned = order.filter { pins.contains($0) }
        let rest = order.filter { !pins.contains($0) && includes($0, preset: preset, pins: pins, custom: custom) }
        // A selected jungle card must survive an older saved order with more pins
        // than slots. Keep the order of the surviving cards and the moment's cap.
        let candidates = pinned + rest
        var result = Array(candidates.prefix(cap))
        if !result.contains(.jungler), candidates.contains(.jungler) {
            result[result.count - 1] = .jungler
        }
        if alert, available.contains(.spike), !result.contains(.spike) { result.append(.spike) }
        return result
    }
}

public enum ShoppingPlan {
    package static func affordable(_ items: [ItemRef], gold: Int) -> [ItemRef] {
        guard gold > 0 else { return [] }
        // Keep the lexicographically earliest recipe indices on equal spend.
        // Each occurrence is a distinct, already inventory-adjusted recipe branch.
        var plans: [Int: [Int]] = [0: []]
        for (index, item) in items.enumerated() where item.cost > 0 && item.cost <= gold {
            for (spent, picks) in plans where spent <= gold - item.cost {
                let total = spent + item.cost
                let choice = picks + [index]
                if let prior = plans[total], !choice.lexicographicallyPrecedes(prior) { continue }
                plans[total] = choice
            }
        }
        return (plans[plans.keys.max() ?? 0] ?? []).map { items[$0] }
    }

    /// Spend each owned component once, including duplicate branches of a recipe.
    public static func components(target: Int, catalog: ItemCatalog, inventory: [Int]) -> [ItemRef] {
        guard let item = catalog.item(target) else { return [] }
        var owned = inventory
        func remaining(_ id: Int, path: Set<Int>) -> Int {
            guard !path.contains(id), let part = catalog.item(id) else { return 0 }
            if let i = owned.firstIndex(of: id) { owned.remove(at: i); return 0 }
            var cost = part.goldTotal
            for child in part.from {
                let left = remaining(child, path: path.union([id]))
                cost -= (catalog.item(child)?.goldTotal ?? 0) - left
            }
            return max(cost, 0)
        }
        return item.from.compactMap { id in
            let cost = remaining(id, path: [target])
            guard cost > 0, let part = catalog.item(id) else { return nil }
            return ItemRef(id: id, name: part.name, cost: cost)
        }
    }
}
