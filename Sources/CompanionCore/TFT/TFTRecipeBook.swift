import Foundation

/// Ordinary components form one complete grid. Spatula and Frying Pan form a separate
/// two-component grid since their recipes with ordinary components change with the set.
public enum TFTComponent: String, CaseIterable, Sendable {
    case sword = "Sword", bow = "Bow", rod = "Rod", tear = "Tear"
    case vest = "Vest", cloak = "Cloak", belt = "Belt", gloves = "Gloves"
    case spatula = "Spatula", pan = "Pan"

    public static let standard: [Self] = [.sword, .bow, .rod, .tear, .vest, .cloak, .belt, .gloves]
    public static let special: [Self] = [.spatula, .pan]

    public var name: String {
        switch self {
        case .sword: "B.F. Sword"
        case .bow: "Recurve Bow"
        case .rod: "Needlessly Large Rod"
        case .tear: "Tear of the Goddess"
        case .vest: "Chain Vest"
        case .cloak: "Negatron Cloak"
        case .belt: "Giant’s Belt"
        case .gloves: "Sparring Gloves"
        case .spatula: "Spatula"
        case .pan: "Frying Pan"
        }
    }
}

public struct TFTRecipe: Identifiable, Hashable, Sendable {
    public let name: String
    public let first: TFTComponent
    public let second: TFTComponent
    /// Compact text for a grid cell. The full item name is always available to assistive technology.
    public let cell: String
    fileprivate let aliases: [String]
    public var id: String { name }
    public var ingredients: String { "\(first.rawValue) + \(second.rawValue)" }
    public var pinText: String { "\(name) = \(ingredients)" }

    fileprivate init(_ first: TFTComponent, _ second: TFTComponent, _ name: String, _ cell: String,
                     _ aliases: String...) {
        self.first = first
        self.second = second
        self.name = name
        self.cell = cell
        self.aliases = aliases
    }
}

/// Offline, manually selected reference. No per-game inputs or network calls.
/// Standard and Tactician recipes cross-checked on 2026-12-29 against the Set 19 snapshots
/// https://github.com/tianyixia55/tft-copilot/blob/c9e5dd668fda129ede71fb5df1f1ac53cd991d87/docs/items.json
/// https://github.com/vitalogism/tft-fight-lab/blob/88f0cbc229c0256799d2ba5e6473e886376d6f8d/public/data/set19_schema.json
/// Recheck the entire table and update the label together. Omit set-specific emblems.
public enum TFTRecipeBook {
    public static let snapshot = "Set 19 · Patch 19.2 · 29 Dec 2026"

    public static let standard: [TFTRecipe] = [
        .init(.sword, .sword, "Deathblade", "Blade", "db"),
        .init(.sword, .bow, "Giant Slayer", "Slayer", "gs"),
        .init(.sword, .rod, "Hextech Gunblade", "Gunblade", "gb"),
        .init(.sword, .tear, "Spear of Shojin", "Shojin", "sos"),
        .init(.sword, .vest, "Edge of Night", "Edge", "eon"),
        .init(.sword, .cloak, "Bloodthirster", "BT", "bt"),
        .init(.sword, .belt, "Sterak’s Gage", "Sterak"),
        .init(.sword, .gloves, "Infinity Edge", "IE", "ie"),

        .init(.bow, .bow, "Red Buff", "Red"),
        .init(.bow, .rod, "Guinsoo’s Rageblade", "Guinsoo", "rb"),
        .init(.bow, .tear, "Void Staff", "Void"),
        .init(.bow, .vest, "Titan’s Resolve", "Titan"),
        .init(.bow, .cloak, "Kraken’s Fury", "Kraken"),
        .init(.bow, .belt, "Nashor’s Tooth", "Nashor"),
        .init(.bow, .gloves, "Last Whisper", "LW", "lw"),

        .init(.rod, .rod, "Rabadon’s Deathcap", "Cap", "dcap", "raba"),
        .init(.rod, .tear, "Archangel’s Staff", "Arch", "aa"),
        .init(.rod, .vest, "Crownguard", "Guard"),
        .init(.rod, .cloak, "Ionic Spark", "Spark"),
        .init(.rod, .belt, "Morellonomicon", "Morello"),
        .init(.rod, .gloves, "Jeweled Gauntlet", "JG", "jg"),

        .init(.tear, .tear, "Blue Buff", "Blue", "bb"),
        .init(.tear, .vest, "Protector’s Vow", "Vow"),
        .init(.tear, .cloak, "Adaptive Helm", "Helm"),
        .init(.tear, .belt, "Spirit Visage", "Visage"),
        .init(.tear, .gloves, "Hand of Justice", "HoJ", "hoj"),

        .init(.vest, .vest, "Bramble Vest", "Bramble"),
        .init(.vest, .cloak, "Gargoyle Stoneplate", "Stone"),
        .init(.vest, .belt, "Sunfire Cape", "Sunfire"),
        .init(.vest, .gloves, "Steadfast Heart", "Heart"),

        .init(.cloak, .cloak, "Dragon’s Claw", "Claw", "dclaw"),
        .init(.cloak, .belt, "Evenshroud", "Shroud"),
        .init(.cloak, .gloves, "Quicksilver", "QSS", "qss"),

        .init(.belt, .belt, "Warmog’s Armor", "Warmog"),
        .init(.belt, .gloves, "Striker’s Flail", "Flail"),
        .init(.gloves, .gloves, "Thief’s Gloves", "Thief", "tg"),
    ]

    public static let special: [TFTRecipe] = [
        .init(.spatula, .spatula, "Tactician’s Crown", "Crown"),
        .init(.spatula, .pan, "Tactician’s Cape", "Cape"),
        .init(.pan, .pan, "Tactician’s Shield", "Shield"),
    ]

    public static let all = (standard + special).sorted { $0.name < $1.name }

    public static func recipe(_ a: TFTComponent, _ b: TFTComponent) -> TFTRecipe? {
        all.first { ($0.first == a && $0.second == b) || ($0.first == b && $0.second == a) }
    }

    /// Understand straight and typographic apostrophes, component pairs in either order,
    /// short names (e.g. IE) and pieces of item or component names.
    public static func search(_ query: String) -> [TFTRecipe] {
        let terms = query.lowercased().split { $0.isWhitespace || $0 == "+" }
            .map { $0.filter { $0.isLetter || $0.isNumber } }
            .filter { !$0.isEmpty }
        guard !terms.isEmpty else { return all }

        // An exact abbreviation should win over a substring (IE also occurs in Thief and Shield).
        if terms.count == 1, let match = all.first(where: { $0.aliases.contains(terms[0]) }) {
            return [match]
        }

        let parts = query.contains("+") ? query.components(separatedBy: "+") : terms
        if parts.count == 2, let first = component(parts[0]), let second = component(parts[1]) {
            return recipe(first, second).map { [$0] } ?? []
        }

        return all.filter { recipe in
            let fields = [recipe.name, recipe.first.name, recipe.second.name].map(normalize)
            return terms.allSatisfy { term in
                recipe.aliases.contains(term) || fields.contains { $0.contains(term) }
            }
        }
    }

    private static func component(_ text: String) -> TFTComponent? {
        let key = normalize(text)
        return TFTComponent.allCases.first { normalize($0.name) == key || normalize($0.rawValue) == key }
    }

    private static func normalize(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}

/// Keep user-written references on one line. Refuse an overlong pin instead of silently cutting it off.
public enum TFTReferenceNote {
    public static let limit = 120

    public static func compact(_ text: String) -> String {
        text.split { character in
            character.isWhitespace || character.unicodeScalars.contains { $0.properties.generalCategory == .control }
        }.joined(separator: " ")
    }

    public static func pinText(_ text: String) -> String? {
        let value = compact(text)
        guard !value.isEmpty, value.count <= limit else { return nil }
        return value
    }
}
