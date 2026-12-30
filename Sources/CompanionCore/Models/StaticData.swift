import Foundation

private struct FlexInt: Decodable {
    let value: Int?
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let i = try? c.decode(Int.self) { value = i }
        else if let s = try? c.decode(String.self) { value = Int(s) }
        else { value = nil }
    }
}

public struct DDItem: Decodable, Sendable, Hashable {
    public let id: Int
    public let name: String
    public let description: String
    public let plaintext: String?
    public let from: [Int]
    public let into: [Int]
    public let goldTotal: Int
    public private(set) var sellPrice: Int?
    // Data Dragon 16.23–16.24, SR / ARAM. Upgrades can omit the Boots tag.
    public var isBoots: Bool { tags.contains("Boots") || derivesFromBoots }
    fileprivate var derivesFromBoots = false
    public let purchasable: Bool
    public let tags: [String]
    public let onSummonersRift: Bool
    public let onHowlingAbyss: Bool
    public let stats: [String: Double]
    public let depth: Int
    public let inStore: Bool
    public let requiredChampion: String?

    public init(id: Int, name: String, description: String = "", plaintext: String? = nil,
                from: [Int] = [], into: [Int] = [], goldTotal: Int = 0, purchasable: Bool = true,
                tags: [String] = [], onSummonersRift: Bool = true, onHowlingAbyss: Bool = false,
                stats: [String: Double] = [:], depth: Int = 1, inStore: Bool = true, requiredChampion: String? = nil) {
        self.id = id; self.name = name; self.description = description; self.plaintext = plaintext
        self.from = from; self.into = into; self.goldTotal = goldTotal; self.purchasable = purchasable
        self.tags = tags; self.onSummonersRift = onSummonersRift
        self.onHowlingAbyss = onHowlingAbyss; self.stats = stats
        self.depth = depth; self.inStore = inStore; self.requiredChampion = requiredChampion
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, description, plaintext, from, into, gold, tags, maps, stats, depth, inStore, requiredChampion
    }
    private struct Gold: Decodable {
        var total: Int?
        var sell: Int?
        var purchasable: Bool?
    }

    /// `id` is not part of the payload (it is the dictionary key); it defaults to 0 and is injected by the catalog.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(Int.self, forKey: .id)) ?? 0
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        description = (try? c.decode(String.self, forKey: .description)) ?? ""
        plaintext = try? c.decode(String.self, forKey: .plaintext)
        from = ((try? c.decode([FlexInt].self, forKey: .from)) ?? []).compactMap(\.value)
        into = ((try? c.decode([FlexInt].self, forKey: .into)) ?? []).compactMap(\.value)
        let gold = try? c.decode(Gold.self, forKey: .gold)
        goldTotal = gold?.total ?? 0
        sellPrice = gold?.sell
        purchasable = gold?.purchasable ?? true
        tags = (try? c.decode([String].self, forKey: .tags)) ?? []
        let maps = (try? c.decode([String: Bool].self, forKey: .maps)) ?? [:]
        onSummonersRift = maps["11"] ?? false
        onHowlingAbyss = maps["12"] ?? false
        stats = (try? c.decode([String: Double].self, forKey: .stats)) ?? [:]
        depth = (try? c.decode(Int.self, forKey: .depth)) ?? 1
        inStore = (try? c.decode(Bool.self, forKey: .inStore)) ?? true
        let rc = try? c.decode(String.self, forKey: .requiredChampion)
        requiredChampion = (rc?.isEmpty ?? true) ? nil : rc
    }

    func withID(_ newID: Int) -> DDItem {
        var result = DDItem(id: newID, name: name, description: description, plaintext: plaintext, from: from, into: into,
               goldTotal: goldTotal, purchasable: purchasable, tags: tags, onSummonersRift: onSummonersRift,
               onHowlingAbyss: onHowlingAbyss, stats: stats, depth: depth, inStore: inStore, requiredChampion: requiredChampion)
        result.sellPrice = sellPrice
        return result
    }
}

extension DDItem {
    public var isCompleted: Bool {
        if isBoots { return depth >= 2 }
        if tags.contains("Consumable") || tags.contains("Trinket") { return false }
        // not `depth >= 3`: some legendaries (infinity edge in 16.23) report depth 2.
        return into.isEmpty && goldTotal >= 2200
    }
}

public struct ItemCatalog: Sendable {
    public let version: String
    public let items: [Int: DDItem]

    public init(version: String, items: [Int: DDItem]) {
        self.version = version
        // Walk from basic boots to every descendant once. Cycles cannot loop.
        var upgrades = [Int: [Int]]()
        for item in items.values {
            for id in item.from { upgrades[id, default: []].append(item.id) }
        }
        var values = items
        var pending = [1001]
        var seen = Set<Int>()
        while let id = pending.popLast() {
            guard seen.insert(id).inserted else { continue }
            values[id]?.derivesFromBoots = true
            pending += upgrades[id] ?? []
        }
        self.items = values
    }

    public func item(_ id: Int) -> DDItem? { items[id] }

    /// case-insensitive name lookup; variants (extra ids >= 100000) lose to the lowest plain id.
    public func item(named name: String) -> DDItem? {
        let key = name.lowercased()
        return items.values.filter { $0.name.lowercased() == key }.min { $0.id < $1.id }
    }

    /// Data Dragon 16.23, SR and ARAM. Exclude mode variants even without a plain namesake.
    public var shopItems: [DDItem] {
        items.values
            .filter { $0.id < 100_000 && $0.onSummonersRift && $0.purchasable && $0.inStore && $0.requiredChampion == nil }
            .sorted { $0.id < $1.id }
    }

    /// the rift shop without what aram doesn't sell (world atlas, jungle pets, guardian angel). not simply everything
    /// on map 12: data dragon also lists the items of legacy modes there. a catalog without map 12 data filters nothing.
    public var abyssShopItems: [DDItem] {
        guard items.values.contains(where: \.onHowlingAbyss) else { return shopItems }
        return shopItems.filter(\.onHowlingAbyss)
    }

    private struct File: Decodable {
        var data: [String: DDItem]
    }

    public static func decode(_ data: Data, version: String) throws -> ItemCatalog {
        let file = try JSONDecoder().decode(File.self, from: data)
        var items: [Int: DDItem] = [:]
        for (k, v) in file.data {
            guard let id = Int(k) else { continue }
            items[id] = v.withID(id)
        }
        return ItemCatalog(version: version, items: items)
    }
}

public struct DDChampion: Decodable, Sendable {
    public let id: String
    public let key: Int
    public let name: String
    public let tags: [String]
    public let attack: Int
    public let magic: Int
    public let defense: Int

    public init(id: String, key: Int, name: String, tags: [String] = [], attack: Int = 0, magic: Int = 0, defense: Int = 0) {
        self.id = id; self.key = key; self.name = name; self.tags = tags
        self.attack = attack; self.magic = magic; self.defense = defense
    }

    private enum CodingKeys: String, CodingKey { case id, key, name, tags, info }
    private struct Info: Decodable { var attack: Int?; var magic: Int?; var defense: Int? }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        if let i = try? c.decode(Int.self, forKey: .key) { key = i }
        else if let s = try? c.decode(String.self, forKey: .key), let i = Int(s) { key = i }
        else { key = 0 }
        name = (try? c.decode(String.self, forKey: .name)) ?? id
        tags = (try? c.decode([String].self, forKey: .tags)) ?? []
        let info = try? c.decode(Info.self, forKey: .info)
        attack = info?.attack ?? 0
        magic = info?.magic ?? 0
        defense = info?.defense ?? 0
    }
}

public struct ChampionCatalog: Sendable {
    public let version: String
    public let champions: [DDChampion]
    private let byID: [String: DDChampion]
    private let byKey: [Int: DDChampion]
    private let byNormalized: [String: DDChampion]

    public init(version: String, champions: [DDChampion]) {
        self.version = version
        self.champions = champions
        byID = Dictionary(champions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        byKey = Dictionary(champions.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        var n: [String: DDChampion] = [:]
        for c in champions {
            n[Self.normalize(c.name)] = n[Self.normalize(c.name)] ?? c
            n[Self.normalize(c.id)] = n[Self.normalize(c.id)] ?? c
        }
        byNormalized = n
    }

    static func normalize(_ s: String) -> String {
        String(s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }

    public func champion(id: String) -> DDChampion? { byID[id] }
    public func champion(key: Int) -> DDChampion? { byKey[key] }
    public func champion(displayName: String) -> DDChampion? { byNormalized[Self.normalize(displayName)] }

    private struct File: Decodable { var data: [String: DDChampion] }

    public static func decode(_ data: Data, version: String) throws -> ChampionCatalog {
        let file = try JSONDecoder().decode(File.self, from: data)
        return ChampionCatalog(version: version, champions: file.data.values.sorted { $0.id < $1.id })
    }
}

extension DDChampion {
    /// share of this champion's damage that is physical, 0…1. data dragon's `info` ratings describe auto-attack vs
    /// ability strength, not damage type, and some are placeholders (qiyana 0/4, vex 0/0), so champions whose rating
    /// misleads are listed by id. used by the archetype, the enemy damage split and the champ select team check.
    public var physicalShare: Double {
        if let share = Self.physicalShareOverrides[id] { return share }
        guard attack + magic > 0 else { return 0.5 }
        return Double(attack) / Double(attack + magic)
    }

    /// true when the champion mostly deals magic damage.
    public var dealsMostlyMagic: Bool { physicalShare < 0.5 }

    static let physicalShareOverrides: [String: Double] = [
        // physical damage, rated as ap-leaning or blank
        "Qiyana": 0.9, "Belveth": 0.9, "Akshan": 0.9,
        // magic damage, rated as ad-leaning, even or blank
        "Gwen": 0.1, "Vex": 0.05, "Seraphine": 0.1, "Teemo": 0.2, "Kayle": 0.35, "TwistedFate": 0.15,
        "Mordekaiser": 0.05, "Diana": 0.15, "Fizz": 0.2, "Ekko": 0.15, "Elise": 0.15, "Azir": 0.1, "Hwei": 0.05,
        "Kennen": 0.2, "Evelynn": 0.1, "Akali": 0.15, "Gragas": 0.15, "Nidalee": 0.3,
    ]
}
