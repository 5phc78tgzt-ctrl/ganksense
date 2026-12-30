import Foundation

public enum CounterCategory: String, CaseIterable, Sendable {
    case antiHeal, armorPen, magicPen, armor, magicResist, tenacity, stasis, spellShield, antiCrit, antiShield, lifeline
}

/// classifies items by data dragon data (stats keys, tags, description keywords), with a small curated
/// override table for anything text detection misses. unknown ids classify as empty / no damage.
public struct ItemClassifier: Sendable {
    // SR / ARAM, Data Dragon 16.23.1. IDs also work with localized names.
    public static let overrides: [Int: Set<CounterCategory>] = [
        3071: [.armorPen], // Black Cleaver
        6695: [.antiShield], // Serpent's Fang
        3143: [.antiCrit], // Randuin's Omen
        3139: [.tenacity], // Mercurial Scimitar
        3140: [.tenacity], // Quicksilver Sash
        3814: [.spellShield], // Edge of Night
        3102: [.spellShield], // Banshee's Veil
        3157: [.stasis], // Zhonya's Hourglass
        3026: [.stasis], // Guardian Angel
        6609: [.antiHeal], // Chempunk Chainsword
        3075: [.antiHeal], // Thornmail
        3165: [.antiHeal], // Morellonomicon
        3033: [.antiHeal, .armorPen], // Mortal Reminder
    ]

    private let byID: [Int: Set<CounterCategory>]
    private let damage: [Int: (ad: Double, ap: Double)]

    public init(catalog: ItemCatalog) {
        var cats: [Int: Set<CounterCategory>] = [:]
        var dmg: [Int: (ad: Double, ap: Double)] = [:]
        for (id, item) in catalog.items {
            cats[id] = Self.classify(item)
            dmg[id] = Self.profile(item)
        }
        byID = cats
        damage = dmg
    }

    public func categories(_ id: Int) -> Set<CounterCategory> { byID[id] ?? [] }

    public func damageProfile(_ id: Int) -> (ad: Double, ap: Double) { damage[id] ?? (0, 0) }

    static func plainText(_ html: String) -> String {
        html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
    }

    static func classify(_ item: DDItem) -> Set<CounterCategory> {
        let text = plainText(item.description)
        let lower = text.lowercased()
        let tags = Set(item.tags)
        var c: Set<CounterCategory> = []
        if text.contains("Wounds") { c.insert(.antiHeal) }
        // Data Dragon 16.24, SR / ARAM. Flat penetration and lethality do
        // not counter stacking. Cleaver, Terminus and Bloodletter apply passives.
        if [3071,3302].contains(item.id) || lower.range(of: #"%\s+armor penetration"#, options: .regularExpression) != nil {
            c.insert(.armorPen)
        }
        if [3302,8010].contains(item.id) || lower.range(of: #"%\s+magic penetration"#, options: .regularExpression) != nil {
            c.insert(.magicPen)
        }
        if (item.stats["FlatArmorMod"] ?? 0) >= 30 { c.insert(.armor) }
        if (item.stats["FlatSpellBlockMod"] ?? 0) >= 30 { c.insert(.magicResist) }
        if tags.contains("Tenacity") || text.contains("Tenacity") || text.contains("Quicksilver")
            || lower.contains("cleanse") || lower.contains("remove all crowd control")
            || lower.contains("removes all crowd control") {
            c.insert(.tenacity)
        }
        if text.contains("Stasis") { c.insert(.stasis) }
        if lower.contains("spell shield") || lower.contains("spellshield") { c.insert(.spellShield) }
        if lower.contains("damage from critical strike") { c.insert(.antiCrit) }
        if lower.contains("reduces shields") || lower.contains("shield reaver") { c.insert(.antiShield) }
        if text.contains("Lifeline") { c.insert(.lifeline) }
        if let extra = overrides[item.id] { c.formUnion(extra) }
        return c
    }

    static func profile(_ item: DDItem) -> (ad: Double, ap: Double) {
        let s = item.stats
        let tags = Set(item.tags)
        var ad = (s["FlatPhysicalDamageMod"] ?? 0)
            + (s["FlatCritChanceMod"] ?? 0) * 100
            + (s["PercentAttackSpeedMod"] ?? 0) * 60
        var ap = s["FlatMagicDamageMod"] ?? 0
        // items whose damage stat is only in the text (e.g. sterak's bonus ad) still lean on their tags.
        if ad == 0, tags.contains("Damage") { ad = 20 }
        if ap == 0, tags.contains("SpellDamage") { ap = 20 }
        if item.isBoots {
            // boots: orientation only from their offensive tags, never from move speed.
            ad = tags.contains("AttackSpeed") ? 1 : 0
            ap = tags.contains("MagicPenetration") ? 1 : 0
        }
        let total = ad + ap
        guard total > 0 else { return (0, 0) }
        return (ad / total, ap / total)
    }
}
