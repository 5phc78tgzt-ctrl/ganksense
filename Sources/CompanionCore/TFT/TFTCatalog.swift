import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Public reference data only. See docs/tft-planning.md for the two offline sources
/// and the CommunityDragon schema. No player, account or game input enters this adapter.
public struct TFTCatalog: Equatable, Codable, Sendable {
    public struct Unit: Identifiable, Hashable, Codable, Sendable {
        public let id: String
        public let name: String
        public let cost: Int
        public let traits: [String]
        public var role: String?
        public var range: Int?
        public var squareIcon: String?
        public var tileIcon: String?
        public var traitIDs: [String]?
        public var portrait: URL? { [squareIcon, tileIcon].compactMap { $0.flatMap(TFTItemArt.url) }.first }
    }

    public struct Item: Identifiable, Hashable, Codable, Sendable {
        public let id: String
        public let name: String
        public let ingredients: [String]

        /// A partial match is not a recipe. Keep repeated components for pairs like Bow + Bow.
        public var components: [TFTComponent] {
            guard ingredients.count == 2 else { return [] }
            func key(_ value: String) -> String { value.lowercased().filter { $0.isLetter || $0.isNumber } }
            let parts = ingredients.compactMap { name in TFTComponent.allCases.first { key($0.name) == key(name) } }
            return parts.count == 2 ? parts : []
        }
    }

    public struct Augment: Identifiable, Hashable, Codable, Sendable {
        public let id: String
        public let name: String
        public let detail: String?
        public var tier: String?
    }

    public let version: String
    public let units: [Unit]
    public let items: [Item]
    public let traits: [String]
    public let augments: [Augment]
    // Keep source metadata separate from the localized version label and local fetch time.
    package var sourceSet: Int?
    package var traitNames: [String: String]?
    package var thresholds: [String: [Int]]?
    package var itemNames: [String: String]?

    package func progress(_ name: String, _ count: Int) -> String {
        guard let id = traitNames?.first(where: { $0.value == name })?.key,
              let levels = thresholds?[id], let target = levels.first(where: { $0 >= count }) ?? levels.last
        else { return "\(name) ×\(count)" }
        return "\(name) \(count)/\(target)"
    }
    var sourceModified: Date?
    var iconPaths: [String: String]?
    var extraIcons: [String:String]?
    package var otherArtwork: [String:URL] {
        guard let extraIcons, extraIcons.count <= 2500 else { return [:] }
        return extraIcons.compactMapValues { TFTItemArt.url(for:$0) }
    }
    package var imageRevision:String {
        "\(sourceSet ?? 0)-\(Int(sourceModified?.timeIntervalSince1970 ?? 0))"
    }

    /// Revalidate the cached public paths and bound the batch independently of the feed.
    package var itemArtwork: [String: URL] {
        guard let iconPaths, iconPaths.count <= 210 else { return [:] }
        return iconPaths.compactMapValues { TFTItemArt.url(for: $0) }
    }

    private struct Snapshot: Decodable {
        let version: String
        let units: [Unit]
        let augments: [String: [String]]
        let traitNames: [String: String]?
        let thresholds: [String: [Int]]?
    }

    public static let bundled: TFTCatalog? = {
        guard let url = CoreResources.bundle.url(forResource: "tft-set19", withExtension: "json", subdirectory: "Fixtures"),
              let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) else { return nil }
        let items = TFTRecipeBook.all.map {
            Item(id: $0.name, name: $0.name, ingredients: [$0.first.name, $0.second.name])
        }
        let augments = snapshot.augments.keys.sorted().map { name in
            let tags = snapshot.augments[name] ?? []
            return Augment(id: name, name: name, detail: tags.isEmpty ? nil : "Keywords · " + tags.joined(separator: " · "))
        }
        return TFTCatalog(version: snapshot.version, units: snapshot.units, items: items,
                          traits: Set(snapshot.units.flatMap(\.traits)).sorted(), augments: augments,
                          sourceSet: 19, traitNames: snapshot.traitNames, thresholds: snapshot.thresholds)
    }()

    enum CatalogError: Error { case unavailable, incomplete, ambiguous }

    /// The caller opts in. Only the normalized public tables may be cached by the caller.
    public static func fetch() async throws -> TFTCatalog {
        let url = URL(string: "https://raw.communitydragon.org/latest/cdragon/tft/en_us.json")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        request.setValue("ganksense/0.2.1 (https://github.com/5phc78tgzt-ctrl/ganksense)",forHTTPHeaderField:"User-Agent")
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.host == url.host, http.url?.scheme == "https" else { throw CatalogError.unavailable }
        return try decode(data, modified: http.value(forHTTPHeaderField: "Last-Modified"))
    }

    private typealias Object = [String: Any]

    /// Use the set-specific item and augment lists. The global list also contains old sets,
    /// summoned units, game modes and internal entries that are not normal shop offerings.
    static func decode(_ data: Data, modified: String? = nil) throws -> TFTCatalog {
        guard data.count <= 40_000_000, let root = try JSONSerialization.jsonObject(with: data) as? Object,
              let sets = root["setData"] as? [Object], let entries = root["items"] as? [Object],
              let latest = sets.compactMap({ number($0["number"]) }).max(), (19...99).contains(latest)
        else { throw CatalogError.incomplete }

        let candidates = sets.filter { number($0["number"]) == latest }
        let main = candidates.filter { $0["mutator"] as? String == "TFTSet\(latest)" }
        let choices = main.isEmpty ? candidates : main
        guard choices.count == 1, let set = choices.first else { throw CatalogError.ambiguous }
        guard let champions = set["champions"] as? [Object], let itemIDs = set["items"] as? [String],
              let augmentIDs = set["augments"] as? [String], let traits = set["traits"] as? [Object]
        else { throw CatalogError.incomplete }

        let validTraits = Set(traits.compactMap { label($0["name"]) })
        var traitNames = [String: String](), traitIDs = [String: String](), levels = [String: [Int]]()
        for row in traits {
            guard let id = label(row["apiName"]), let name = label(row["name"]) else { continue }
            traitNames[id] = name
            traitIDs[name] = id
            let effects = row["effects"] as? [Object] ?? []
            levels[id] = Set(effects.compactMap { number($0["minUnits"]) }.filter { (1...99).contains($0) }).sorted()
        }
        var units = [Unit]()
        var seen = Set<String>()
        for row in champions {
            guard let id = label(row["apiName"]), let name = label(row["name"]),
                  let cost = number(row["cost"]), (1...10).contains(cost),
                  let names = row["traits"] as? [String], !names.isEmpty,
                  validTraits.isSuperset(of: names), seen.insert(id).inserted else { continue }
            units.append(Unit(id: id, name: name, cost: cost, traits: names, role: label(row["role"]),
                              range: number((row["stats"] as? Object)?["range"]),
                              squareIcon: row["squareIcon"] as? String, tileIcon: row["tileIcon"] as? String,
                              traitIDs: names.compactMap { traitIDs[$0] }))
        }
        // Some sets have variants with one display name. Disambiguate with their traits.
        let counts = Dictionary(grouping: units, by: \.name)
        units = units.map { unit in
            guard (counts[unit.name]?.count ?? 0) > 1 else { return unit }
            let name = unit.name + " (" + unit.traits.joined(separator: ", ") + ")"
            return Unit(id: unit.id, name: name, cost: unit.cost, traits: unit.traits, role: unit.role, range: unit.range,
                        squareIcon: unit.squareIcon, tileIcon: unit.tileIcon, traitIDs: unit.traitIDs)
        }
        var index = [String: Object]()
        let included = Set(itemIDs + augmentIDs)
        for entry in entries {
            guard let id = label(entry["apiName"]), included.contains(id) else { continue }
            guard index.updateValue(entry, forKey: id) == nil else { throw CatalogError.ambiguous }
        }

        let recipes = Set(itemIDs).sorted().compactMap { id -> Item? in
            guard let row = index[id], let name = label(row["name"]),
                  row["isAugment"] as? Bool != true, let parts = row["composition"] as? [String],
                  parts.count == 2 else { return nil }
            let ingredients = parts.compactMap { label(index[$0]?["name"]) }
            let item = Item(id: id, name: name, ingredients: ingredients)
            return item.components.count == 2 ? item : nil
        }
        // Mode-specific objects can reuse the same pair. Keep it only if the result agrees.
        let items = Dictionary(grouping: recipes, by: { $0.components.map(\.rawValue).sorted() })
            .values.compactMap { rows in Set(rows.map(\.name)).count == 1 ? rows.first : nil }
        let augments = Set(augmentIDs).sorted().compactMap { id -> Augment? in
            guard let row = index[id], let name = label(row["name"]),
                  row["isAugment"] as? Bool != false else { return nil }
            return Augment(id: id, name: name, detail: tooltip(row["desc"] as? String), tier: label(row["tier"]) ?? number(row["tier"]).map(String.init))
        }
        // A prior live feed shipped a set with two playable champions. Never claim a
        // refresh succeeded if the normal roster or its central tables are missing.
        guard (40...250).contains(units.count), (20...200).contains(items.count),
              (20...2_000).contains(augments.count) else { throw CatalogError.incomplete }

        var version = "Set \(latest) · CommunityDragon"
        var sourceModified: Date?
        if let modified {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
            sourceModified = formatter.date(from: modified)
            if let date = sourceModified { version += " · " + date.ISO8601Format().prefix(10) }
        }
        var extras = [String:String]()
        for row in traits {
            if let name = label(row["name"]), let path = row["icon"] as? String, TFTItemArt.url(for:path) != nil {
                extras["trait:" + name] = path
            }
        }
        for augment in augments {
            if let path = index[augment.id]?["icon"] as? String, TFTItemArt.url(for:path) != nil {
                extras["augment:" + augment.id] = path
            }
        }
        var icons = [String: String]()
        for id in Set(itemIDs).sorted() {
            guard let row = index[id], let name = label(row["name"]), let path = row["icon"] as? String,
                  TFTItemArt.url(for: path) != nil else { continue }
            let key = TFTItemArt.key(name)
            if icons[key] == nil, icons.count < 210 { icons[key] = path }
        }
        let allowed = Set(itemIDs)
        return TFTCatalog(version: version, units: units.sorted { $0.name < $1.name },
                          items: items.sorted { ($0.name, $0.id) < ($1.name, $1.id) }, traits: validTraits.sorted(),
                          augments: augments.sorted { $0.name < $1.name },
                          sourceSet: latest, traitNames: traitNames, thresholds: levels,
                          itemNames: index.filter { allowed.contains($0.key) }.compactMapValues { label($0["name"]) },
                          sourceModified: sourceModified, iconPaths: icons.isEmpty ? nil : icons, extraIcons:extras.isEmpty ? nil : extras)
    }

    private static func number(_ raw: Any?) -> Int? {
        guard let n = raw as? NSNumber, String(cString: n.objCType) != "c" else { return nil }
        return raw as? Int
    }

    private static func label(_ raw: Any?) -> String? {
        guard let value = raw as? String, (1...120).contains(value.count),
              !value.hasPrefix("{"), !value.contains("<"), TFTReferenceNote.compact(value) == value else { return nil }
        return value
    }

    private static func tooltip(_ raw: String?) -> String? {
        guard let raw, raw.count < 2_000 else { return nil }
        // Never show unresolved numbers or present substituted guesses as game facts.
        let plain = raw.replacingOccurrences(of: "<[^>]*>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "@[^@]*@", with: "…", options: .regularExpression)
        let result = TFTReferenceNote.compact(plain)
        guard !result.isEmpty, !result.contains("@"), !result.contains("{"), !result.contains("%i:") else { return nil }
        return String(result.prefix(400))
    }
}
