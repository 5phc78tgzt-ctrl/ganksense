import Foundation

/// A snapshot made from public pre-match data. No player or game input.
package struct TFTDeck: Identifiable, Equatable, Sendable {
    package struct Member: Identifiable, Equatable, Sendable {
        package let unit: TFTCatalog.Unit
        package let stars: Int
        package let core: Bool
        package let items: [String]
        package let recipes: [String]
        // An endboard can deliberately field two copies at different stars.
        package let slot: Int
        package var id: String { unit.id + "#" + String(slot) }
        package var name: String { unit.name }
        package var title: String { name + " " + String(repeating: "★", count: stars) }
    }
    package let id, name, tier, patch, date, rank: String
    package let average: Double
    package let sample: Int
    package let top4, wins, pick: Double?
    package let units: [Member]
    package let traits, carousel: [String]
    package var small: Bool { sample < 1000 }
    package var core: [Member] { units.filter(\.core) }
    package var shopping: [Member] { units.sorted { ($0.unit.cost,$0.id) < ($1.unit.cost,$1.id) } }

    /// User-specified practice heuristic for standard TFT (Set 19). Not OP.GG data or shop odds.
    package var plan: String {
        if isExample { return "Example plan · " + String(units.count) + " board slots" }
        if let focus = shopping.first(where: { $0.core && $0.stars == 3 && $0.unit.cost <= 3 }) {
            return "Example plan · Reroll for \(focus.name) at level \(focus.unit.cost + 4)"
        }
        return "Example plan · Fast " + (units.count > 8 ? "9" : "8")
    }

    /// Same 4 × 7 sketch grid as TFTFormation. An editable example, never read from the match.
    package var formation: [String] {
        var cells = Array(repeating: "", count: 28)
        for member in units.sorted(by: { $0.core && !$1.core }) {
            let role = member.unit.role?.lowercased() ?? ""
            let front = ["tank","front","fighter","bruiser"].contains(where: role.contains)
            let ranged = (member.unit.range ?? 0) > 1 || role.contains("caster") || role.contains("carry")
            let candidates = front ? [3,2,4,1,5,0,6] : (ranged ? [27,21,26,22,25,23,24] : [10,11,9,12,8])
            if let index = candidates.first(where: { cells[$0].isEmpty }) ?? cells.firstIndex(of: "") {
                cells[index] = member.name
            }
        }
        return cells
    }

    package func alternatives(in decks: [Self]) -> [String] {
        let own = Set(core.flatMap(\.items))
        let scores: [(String, Int)] = decks.compactMap { deck in
            guard deck.id != id, deck.patch == patch else { return nil }
            let score = own.intersection(deck.core.flatMap(\.items)).count
            return score > 0 ? (deck.name,score) : nil
        }
        return scores.sorted { $0.1 > $1.1 }.prefix(2).map(\.0)
    }

    private typealias Row = [String:Any]
    private static func label(_ value: Any?) -> String? {
        guard let raw = value as? String ?? (value as? NSNumber)?.stringValue,
              !raw.isEmpty, raw.count <= 120, !raw.contains(where: \.isNewline) else { return nil }
        return raw
    }
    private static func number(_ value: Any?) -> Double? {
        guard let raw = label(value), let result = Double(raw), result.isFinite else { return nil }
        return result
    }
    private static func payload(_ text: String) throws -> (Row,Any) {
        guard text.utf8.count <= 1_000_000 else { throw TFTCatalog.CatalogError.incomplete }
        let root: Any
        if let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) {
            root = json
        } else {
            let parsed = try OPGGParser.parse(text)
            func unpack(_ value: OPGGValue) -> Any {
                switch value {
                case let .string(s): return s
                case let .number(n): return n
                case let .bool(b): return b
                case .null: return NSNull()
                case let .array(list): return list.map(unpack)
                case let .object(name, args):
                    return Dictionary(zip(parsed.headers[name] ?? [], args.map(unpack)), uniquingKeysWith: { first,_ in first })
                }
            }
            root = unpack(parsed.root)
        }
        let envelope = root as? Row ?? [:]
        return (envelope, envelope["data"] ?? root)
    }
    private static func keys(_ list: Any?) -> [String] {
        (list as? [Any] ?? []).compactMap { part in
            let row = part as? Row
            return label(row?["key"] ?? row?["id"] ?? row?["itemId"] ?? part)
        }
    }

    package static func decode(_ text: String, catalog: TFTCatalog) throws -> [Self] {
        let (root, data) = try payload(text)
        let object = data as? Row
        guard let rows = (object?["decks"] ?? object?["comps"] ?? data) as? [Row], rows.count <= 250,
              let set = catalog.sourceSet else { return [] }
        let metadata = (root["metadata"] ?? object?["metadata"]) as? Row
        let champions = Dictionary(catalog.units.map { ($0.id, $0) }, uniquingKeysWith: { first,_ in first })
        let recipes = Dictionary(catalog.items.map { ($0.id, $0) }, uniquingKeysWith: { first,_ in first })
        var seen = Set<String>()
        return rows.compactMap { row -> TFTDeck? in
            guard let meta = row["metadata"] as? Row ?? metadata, let patch = label(meta["patch"]),
                  patch.hasPrefix("\(set)."), let id = label(row["id"]), !seen.contains(id),
                  let name = label((row["name"] as? Row)?["en_US"] ?? row["name"]),
                  let stat = row["stat"] as? Row, let labelStats = stat["label"] as? Row,
                  let average = number(labelStats["avgPlacement"]), (1...8).contains(average),
                  let count = number(labelStats["compsCount"]), (1...1_000_000_000).contains(count),
                  let sample = Int(exactly: count), let tier = label(stat["opTier"]),
                  let board = row["units"] as? [Row], (1...28).contains(board.count) else { return nil }
            var members = [Member](), components = [String:Int](), counts = [String:Int]()
            var distinct = Set<String>()
            for entry in board {
                guard let key = label(entry["key"]), let unit = champions[key],
                      let raw = number(entry["tier"]), let stars = Int(exactly: raw), (1...4).contains(stars) else { return nil }
                let core = entry["isCore"] as? Bool == true
                var gear = [String](), formulas = [String]()
                for item in keys(entry["items"]).prefix(3) {
                    guard let title = catalog.itemNames?[item] ?? recipes[item]?.name else { continue }
                    gear.append(title)
                    if let parts = recipes[item]?.ingredients, !parts.isEmpty {
                        formulas.append(title + " · " + parts.joined(separator: " + "))
                        if core { for part in parts { components[part, default:0] += 1 } }
                    } else { formulas.append(title) }
                }
                members.append(Member(unit: unit, stars: stars, core: core, items: gear, recipes: formulas, slot:members.count))
                if distinct.insert(key).inserted {
                    for trait in Set(unit.traits) { counts[trait, default:0] += 1 }
                }
            }
            guard members.contains(where: \.core) else { return nil }
            if let rawTraits = row["traits"] as? Row {
                for (id, value) in rawTraits {
                    if let name = catalog.traitNames?[id], let count = value as? Int, (1...28).contains(count) {
                        counts[name] = count
                    }
                }
            }
            let traits = counts.keys.sorted().map { catalog.progress($0, counts[$0] ?? 0) }
            let carousel = components.keys.sorted { (components[$0] ?? 0) > (components[$1] ?? 0)
                || (components[$0] == components[$1] && $0 < $1) }.map { "\($0) ×\(components[$0] ?? 0)" }
            func rate(_ key: String) -> Double? {
                guard let value = number(labelStats[key]), (0...100).contains(value) else { return nil }
                return value > 1 ? value / 100 : value
            }
            seen.insert(id)
            return Self(id:id, name:name, tier:tier, patch:patch, date:label(meta["gameStatDateTime"]) ?? "",
                        rank:label(meta["lobbyRank"]) ?? "", average:average, sample:sample,
                        top4:rate("top4Rate"), wins:rate("winRate"), pick:rate("pickRate"),
                        units:members, traits:traits, carousel:carousel)
        }
    }

    package static func carriers(_ text: String, catalog: TFTCatalog) throws -> [String] {
        let (_, data) = try payload(text)
        let rows = ((data as? Row)?["champions"] ?? data) as? [Row] ?? []
        return rows.prefix(50).compactMap { row in
            let id = label(row["characterId"] ?? row["key"] ?? row["championId"] ?? row["champion_id"] ?? row["id"])
            return catalog.units.first { $0.id == id }?.name
        }
    }

    static func builds(_ text: String, catalog: TFTCatalog) throws -> [String] {
        let (_, data) = try payload(text)
        let body = data as? Row
        let rows = (body?["builds"] ?? body?["itemBuilds"] ?? body?["items"] ?? data) as? [Row] ?? []
        return rows.prefix(50).compactMap { row -> String? in
            let names = keys(row["itemNames"] ?? row["items"] ?? row["itemIds"]).compactMap { catalog.itemNames?[$0] }
            guard names.count == 3 else { return nil }
            return names.joined(separator: " + ")
        }
    }
}

extension OPGGClient {
    /// Cache raw, bounded public deck responses only after validation. Revalidate on every read.
    package func tftDecks(_ catalog: TFTCatalog, file: URL?, refresh: Bool) async -> [TFTDeck]? {
        let generation = DownloadCache.shared.generation
        var cached: [TFTDeck]?
        if let file, let attrs = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
           let size = attrs.fileSize, size <= 1_000_000, let date = attrs.contentModificationDate,
           (0...Self.cacheMaxAge).contains(-date.timeIntervalSinceNow),
           let text = try? String(contentsOf: file, encoding: .utf8),
           let decks = try? TFTDeck.decode(text, catalog: catalog), !decks.isEmpty {
            if !refresh { return decks }
            cached = decks
        }
        let response:[TFTDeck]? = await request(.tft, tool: "tft_list_meta_decks", arguments: ["lang":"en_US"]) { text in
            let result = try TFTDeck.decode(text, catalog: catalog)
            guard !result.isEmpty else { return nil }
            if let file { DownloadCache.shared.write(Data(text.utf8), to:file, generation:generation) }
            return result
        }
        return response ?? cached
    }

    package func tftAlternatives(_ id: String, catalog: TFTCatalog) async -> [String]? {
        guard catalog.units.contains(where: { $0.id == id }) else { return nil }
        return await request(.tft, tool:"tft_get_champion_item_build", arguments:["champion_id":id]) { text in
            try TFTDeck.builds(text,catalog:catalog)
        }
    }

    package func tftCarriers(_ id: String, catalog: TFTCatalog) async -> [String]? {
        guard catalog.itemNames?[id] != nil else { return nil }
        return await request(.tft, tool:"tft_list_champions_for_item", arguments:["item_id":id]) { text in
            try TFTDeck.carriers(text,catalog:catalog)
        }
    }
}
