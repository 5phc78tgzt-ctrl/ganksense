import Foundation
import Synchronization

public enum FlashSlot: String, Codable, Sendable, CaseIterable {
    case keep, d, f
}

public struct SpellPair: Codable, Equatable, Sendable {
    let spell1Id: Int
    let spell2Id: Int

    init?(_ first: Int?, _ second: Int?) {
        guard let first, let second, first > 0, second > 0, first != second else { return nil }
        spell1Id = first
        spell2Id = second
    }

    /// Keep the player's Flash key by default. Don't try to infer IDs from unrecognised display names.
    func recommendation(_ ids: [Int], flash: FlashSlot) -> SpellPair? {
        guard ids.count == 2, ids.allSatisfy({ OPGGClient.spellNames[$0] != nil }) else { return nil }
        if ids.contains(4) {
            let onD = flash == .d || (flash == .keep && (spell1Id == 4 || (spell2Id != 4 && ids[0] == 4)))
            if onD != (ids[0] == 4) { return SpellPair(ids[1], ids[0]) }
        }
        return SpellPair(ids[0], ids[1])
    }
}

/// A change between polls locks spells for the rest of this select, including trades and role swaps.
/// We never write twice, even if a successful PATCH lost its response.
final class SpellGuard: Sendable {
    private struct State {
        var original: SpellPair?
        var locked = false
    }

    // Polls and the in-flight request share this select's lock, even across a role swap.
    private let state = Mutex(State())

    func observe(_ spells: SpellPair?) {
        guard let spells else { return }
        state.withLock {
            if $0.original == nil { $0.original = spells }
            if $0.original != spells { $0.locked = true }
        }
    }

    func reserve(_ spells: SpellPair?) -> Bool {
        state.withLock {
            guard !$0.locked, let spells, $0.original == spells else { return false }
            $0.locked = true
            return true
        }
    }
}

public struct Loadout: Sendable {
    let selection: ChampSelectInfo
    let page: RunePage
    let spells: SpellPair?
    let items: ItemSetPlan?
    let spellGuard: SpellGuard
}

public struct LoadoutResult: Sendable, Equatable {
    public enum Outcome: String, Sendable {
        case applied, noSlot = "no free page", unavailable = "no recommendation"
        case preserved = "unchanged", changed = "selection changed"
        case conflict = "custom set or collection changed", failed = "client request failed"
        case unverified
    }
    public let runes: Outcome
    public let spells: Outcome
    public let items: Outcome

    public var succeeded: Bool { runes == .applied && spells == .applied && items == .applied }
    public var message: String {
        if succeeded { return "Runes, spells and items applied" }
        if runes == .changed && spells == .changed && items == .changed { return "Selection changed · Apply stopped" }
        return "Runes \(runes.rawValue) · Spells \(spells.rawValue) · Items \(items.rawValue)"
    }
}

/// Only a verified full loadout can mark the loadout button as applied.
public enum LoadoutFeedback: Sendable, Equatable {
    case applyingItems, applyingLoadout, preview
    case items(LoadoutResult.Outcome?)
    case loadout(LoadoutResult?)

    public var applying: Bool { self == .applyingItems || self == .applyingLoadout }
    public var itemsOnly: Bool {
        switch self {
        case .applyingItems, .items: true
        default: false
        }
    }

    public var loadoutApplied: Bool {
        if case .loadout(let result) = self { return result?.succeeded == true }
        return false
    }

    public var succeeded: Bool { self == .items(.applied) || loadoutApplied }

    public var message: String? {
        switch self {
        case .applyingItems, .applyingLoadout: nil
        case .preview: "Preview only · No changes made"
        case .items(.applied): "Items saved"
        case .items(let outcome): "Items · " + (outcome?.rawValue ?? "Client unavailable")
        case .loadout(let result): result?.message ?? "Couldn’t reach the client"
        }
    }
}

public struct ItemSetRequest: Sendable {
    let selection: ChampSelectInfo
    let plan: ItemSetPlan
}

struct ItemSetPlan: Sendable {
    struct Block: Equatable, Sendable {
        let title: String
        let ids: [Int]

        var json: [String: Any] {
            ["type": title, "hideIfSummonerSpell": "", "showIfSummonerSpell": "",
             "items": ids.map { ["id": String($0), "count": 1] }]
        }
    }

    // One stable, app-specific UUID. A matching title alone could be a player's hand-made set.
    static let uid = "87c07d1e-6770-47c2-9614-cff211b29b7a"
    let champion: Int
    let map: Int
    let blocks: [Block]

    init?(champion: Int, map: Int, build: BaseBuild, catalog: ItemCatalog) {
        guard champion > 0, [11, 12].contains(map) else { return nil }
        let abyssMapKnown = map == 12 && catalog.items.values.contains(where: \.onHowlingAbyss)
        func usable(_ id: Int) -> Bool {
            guard id > 0, let item = catalog.item(id), item.inStore, item.purchasable else { return false }
            return (abyssMapKnown ? item.onHowlingAbyss : item.onSummonersRift)
                && (item.requiredChampion == nil || item.requiredChampion == build.champion)
        }
        let core = build.core.filter(usable)
        guard let first = core.first else { return nil }
        self.champion = champion
        self.map = map
        let back = catalog.item(first)?.from.filter(usable) ?? []
        let choices = (build.situational + core).filter(usable)
        func options(_ category: CounterCategory) -> [Int] {
            var seen = Set<Int>()
            return choices.filter { id in
                guard seen.insert(id).inserted, let item = catalog.item(id) else { return false }
                return ItemClassifier.classify(item).contains(category)
            }
        }
        blocks = [
            Block(title: "Start", ids: build.starter.filter(usable)),
            Block(title: "First back", ids: back),
            Block(title: "Core", ids: core),
            Block(title: "Boots", ids: [build.boots].compactMap { $0 }.filter(usable)),
            Block(title: "Against armor", ids: options(.armorPen)),
            Block(title: "Against healing", ids: options(.antiHeal)),
        ].filter { !$0.ids.isEmpty }
    }

    /// Retain the full envelope, set ordering, custom slots and unknown fields. Fail closed on collisions.
    func merging(_ data: Data, accountID: Int) -> Data? {
        guard var root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              accountID > 0, root["accountId"] as? Int == accountID,
              var sets = root["itemSets"] as? [[String: Any]] else { return nil }
        var index: Int?
        for (i, set) in sets.enumerated() {
            guard let title = set["title"] as? String else { return nil }
            let uid = set["uid"] as? String
            if title == "ganksense" || uid == Self.uid {
                guard title == "ganksense", uid == Self.uid, index == nil else { return nil }
                index = i
            }
        }
        var own: [String: Any] = index.map { sets[$0] } ?? [
            "title": "ganksense", "type": "custom", "uid": Self.uid, "map": "any", "mode": "any",
            "preferredItemSlots": [], "sortrank": 0, "startedFrom": "blank",
        ]
        own["associatedChampions"] = [champion]
        own["associatedMaps"] = [map]
        own["blocks"] = blocks.map(\.json)
        if let index { sets[index] = own } else { sets.append(own) }
        root["itemSets"] = sets
        return try? JSONSerialization.data(withJSONObject: root)
    }

    static func matches(_ expected: Data, _ actual: Data, afterWrite: Bool) -> Bool {
        guard var left = try? JSONSerialization.jsonObject(with: expected) as? [String: Any],
              var right = try? JSONSerialization.jsonObject(with: actual) as? [String: Any] else { return false }
        if afterWrite {
            left.removeValue(forKey: "timestamp")
            right.removeValue(forKey: "timestamp")
        }
        guard let lhs = try? JSONSerialization.data(withJSONObject: left, options: [.sortedKeys]),
              let rhs = try? JSONSerialization.data(withJSONObject: right, options: [.sortedKeys]) else { return false }
        return lhs == rhs
    }
}

extension LCUClient {
    private func lockedPick(matching selection: ChampSelectInfo) async -> ChampSelectInfo? {
        guard !Task.isCancelled, let current = try? await champSelect(),
              current.sameLockedPick(as: selection), !Task.isCancelled else { return nil }
        return current
    }

    public func applyLoadout(_ request: Loadout) async -> LoadoutResult {
        let selection = request.selection
        var lostSelection = false
        func stillSelected() async -> ChampSelectInfo? {
            guard !lostSelection, let current = await lockedPick(matching: selection) else {
                lostSelection = true
                return nil
            }
            request.spellGuard.observe(current.spells)
            return current
        }
        guard await stillSelected() != nil else {
            return LoadoutResult(runes: .changed, spells: .changed, items: .changed)
        }
        let result = await saveRunePage(request.page, target: .standard) { await stillSelected() != nil }
        let runes: LoadoutResult.Outcome
        switch result {
        case .applied: runes = .applied
        case .invalidPage: runes = .unavailable
        case .noFreeSlot: runes = .noSlot
        case .failed: runes = .failed
        case .unverified: runes = .unverified
        case .selectionChanged:
            return LoadoutResult(runes: .changed, spells: .changed, items: .changed)
        }

        func applySpells() async -> LoadoutResult.Outcome {
            guard let spells = request.spells else { return .preserved }
            guard let fresh = await stillSelected() else { return .changed }
            if fresh.spells == spells { return .applied }
            guard fresh.spells != nil, fresh.spells == selection.spells else { return .preserved }
            guard let body = try? JSONEncoder().encode(spells) else { return .failed }
            // Only consume the one attempt when dispatching the PATCH. A failed preflight is safe to retry.
            guard !Task.isCancelled, request.spellGuard.reserve(fresh.spells) else { return .preserved }
            guard let (_, status) = try? await send("PATCH", "/lol-champ-select/v1/session/my-selection", body: body),
                  (200..<300).contains(status) else { return .failed }
            return await stillSelected()?.spells == spells ? .applied : .unverified
        }

        let spells = await applySpells()
        let items: LoadoutResult.Outcome
        if lostSelection {
            items = .changed
        } else if let plan = request.items {
            items = await writeItems(plan) { await stillSelected() != nil }
        } else {
            items = .unavailable
        }
        return LoadoutResult(runes: runes, spells: spells, items: items)
    }

    /// The built-in build works even when no rune recommendation is available.
    public func applyItems(_ request: ItemSetRequest) async -> LoadoutResult.Outcome {
        func stillSelected() async -> Bool {
            await lockedPick(matching: request.selection) != nil
        }
        guard await stillSelected() else { return .changed }
        return await writeItems(request.plan, stillSelected: stillSelected)
    }

    private func writeItems(_ plan: ItemSetPlan, stillSelected: () async -> Bool) async -> LoadoutResult.Outcome {
        struct Summoner: Decodable { let summonerId: Int; let accountId: Int }
        guard let (user, status) = try? await get("/lol-summoner/v1/current-summoner"),
              (200..<300).contains(status), let me = try? JSONDecoder().decode(Summoner.self, from: user),
              me.summonerId > 0 else { return .failed }
        let path = "/lol-item-sets/v1/item-sets/\(me.summonerId)/sets"
        func read() async -> Data? {
            guard let (data, status) = try? await get(path), (200..<300).contains(status) else { return nil }
            return data
        }
        guard let before = await read() else { return .failed }
        guard let body = plan.merging(before, accountID: me.accountId) else { return .conflict }
        guard await stillSelected() else { return .changed }
        if ItemSetPlan.matches(body, before, afterWrite: false) { return .applied }
        // PUT replaces every set. Never retry a stale snapshot or roll back over newer edits.
        guard let latest = await read(), ItemSetPlan.matches(before, latest, afterWrite: false) else { return .conflict }
        guard await stillSelected(), !Task.isCancelled else { return .changed }
        guard let (_, code) = try? await send("PUT", path, body: body), (200..<300).contains(code) else { return .failed }
        guard let after = await read(), ItemSetPlan.matches(body, after, afterWrite: true) else { return .unverified }
        return .applied
    }
}
