import Foundation

/// picks the next item: base build (op.gg or class template) re-ranked against the enemy threat profile.
public struct CounterBuildEngine: Sendable {
    /// a new top item must score this much higher than the current suggestion to replace it.
    public static let hysteresisMargin = 0.15

    static let weights: [CounterCategory: Double] = [
        .antiHeal: 1.3, .armorPen: 1.0, .magicPen: 1.0, .armor: 0.7, .magicResist: 0.7, .tenacity: 0.6,
        .stasis: 0.6, .spellShield: 0.5, .antiCrit: 0.6, .antiShield: 0.6, .lifeline: 0.5,
    ]

    static let itemSlots = 0..<6
    static let finishedCostThreshold = 2200
    static let bootsMinGameTime = 300.0
    static let bootsBasePriority = 0.95
    /// score added per fraction of an item already owned as components (a half-built item gets +0.25).
    static let startedBonus = 0.5

    static let uniqueCategories: Set<CounterCategory> = [.antiHeal, .lifeline]

    // SR / ARAM, 16.24.1 itemGroups, including recipe components and transformed forms.
    // github.com/asasinmode/lolcalc/blob/5d49a3433131fab640dfe7b382e5c02ed8bb4cf9/packages/data/files/item.json
    static let uniqueGroups: [String: [Int]] = [
        "lastWhisper": [3033,3035,3036,3071,3302,6694],
        "hydra": [3074,3077,3748,6631,6698],
        "spellblade": [2510,3057,3078,3100,3508,3877,6662],
        "annul": [3102,3814,4632],
        "blight": [3135,3137,3302,4630,8010],
        "manaflow": [2526,3003,3004,3040,3042,3070,3119,3121],
        "quicksilver": [3139,3140],
        "immolate": [3068,6660,6664],
        "lifeline": [2525,3003,3040,3053,3155,3156,6673]
    ]

    enum DamageType { case physical, magic, none }

    struct Candidate {
        var item: DDItem
        var score: Double
        var basePriority: Double
        var answered: [(category: CounterCategory, value: Double)]
        var isBoots: Bool
        var bootsReasons: [String] = []
        var counterValue: Double { answered.reduce(0) { $0 + $1.value } }
    }

    struct Context {
        var me: Player
        var archetype: ChampionArchetype
        var damage: DamageType
        var base: BaseBuild
        var owned: [DDItem]
        var profile: ThreatProfile
        var need: [CounterCategory: Double]
        var gold: Double
        var gameTime: Double
        var enemies: [Player]
        /// ids sold on the map being played.
        var shop: Set<Int>
    }

    let catalog: ItemCatalog
    let champions: ChampionCatalog
    let classifier: ItemClassifier
    private let riftShop: Set<Int>
    private let abyssShop: Set<Int>
    private let groupsByID: [Int: Set<String>]

    public init(catalog: ItemCatalog, champions: ChampionCatalog) {
        self.catalog = catalog
        self.champions = champions
        classifier = ItemClassifier(catalog: catalog)
        riftShop = Set(catalog.shopItems.map(\.id))
        abyssShop = Set(catalog.abyssShopItems.map(\.id))
        var groups: [Int: Set<String>] = [:]
        for (group, ids) in Self.uniqueGroups {
            for id in ids { groups[id, default: []].insert(group) }
        }
        groupsByID = groups
    }

    /// legendary (or tier-2 boots) as far as suggestions go. `dditem.iscompleted` misses some legendaries
    /// whose `depth` is 2 in data dragon (infinity edge in 16.23), so finished-ness also accepts
    /// "builds into nothing and costs ≥ 2,200".
    static func isFinished(_ item: DDItem) -> Bool {
        if item.isBoots { return item.depth >= 2 }
        if item.tags.contains("Consumable") || item.tags.contains("Trinket") { return false }
        return item.isCompleted || (item.into.isEmpty && item.goldTotal >= finishedCostThreshold)
    }

    public func suggest(snapshot: LiveGameSnapshot, base: BaseBuild?, previous: BuildSuggestion?,
                        queue: [Int] = []) -> BuildSuggestion? {
        var choices = [ItemRef]()
        return suggest(snapshot: snapshot, base: base, previous: previous, queue: queue, choices: &choices)
    }

    func suggest(snapshot: LiveGameSnapshot, base: BaseBuild?, previous: BuildSuggestion?,
                 queue: [Int], choices: inout [ItemRef]) -> BuildSuggestion? {
        guard let ctx = context(snapshot: snapshot, base: base) else { return nil }
        // the loading screen already serves players with a game clock at 0: nothing to buy yet.
        guard ctx.gameTime > 0 else { return nil }
        if let starter = starterSuggestion(ctx) { return starter }
        let list = ranked(ctx)
        guard let top = list.first else {
            // A short online build can run out before all six slots are finished.
            // Re-rank legal template choices once, keeping the same inventory and conflict checks.
            if base?.source == .opgg {
                return suggest(snapshot: snapshot, base: nil, previous: previous, queue: queue, choices: &choices)
            }
            return nil
        }

        choices = list.map { ItemRef($0.item) }
        var chosen = top
        if let previous, previous.next.id != top.item.id,
           let kept = list.first(where: { $0.item.id == previous.next.id }) {
            let threshold = kept.score > 0 ? kept.score * (1 + Self.hysteresisMargin) : kept.score + Self.hysteresisMargin
            if top.score < threshold { chosen = kept }
        }

        let planned = queue.compactMap { id in list.first { $0.item.id == id } }
        if let first = planned.first { chosen = first }
        let then = (planned + list).first { $0.item.id != chosen.item.id && !conflicts($0, chosen) }
        let cost = chosen.item.goldTotal
        let credit = ownedCredit(for: chosen.item, owned: ctx.owned)
        let remaining = max(0, cost - credit)
        let reasons = planned.isEmpty ? chips(for: chosen, profile: ctx.profile) : ["your queue"]
        var result = BuildSuggestion(
            next: ItemRef(chosen.item),
            reasons: reasons,
            then: then.map { ItemRef($0.item) },
            costRemaining: max(0, remaining - Int(ctx.gold)),
            goldProgress: cost > 0 ? min(1, max(0, Double(credit) + max(0, ctx.gold)) / Double(cost)) : 1,
            isCounter: planned.isEmpty && !reasons.isEmpty)
        result.optionalComponent = earlyHealCut(ctx)
        return result
    }

    /// gold value of owned items that are already part of `item`'s recipe (each owned copy counts once; an owned
    /// component covers its whole sub-tree), so buying a component lowers what is left to pay.
    func ownedCredit(for item: DDItem, owned: [DDItem]) -> Int {
        var pool = owned.map(\.id)
        func walk(_ parts: [Int]) -> Int {
            var total = 0
            for id in parts {
                if let i = pool.firstIndex(of: id) {
                    pool.remove(at: i)
                    total += catalog.item(id)?.goldTotal ?? 0
                } else if let part = catalog.item(id) {
                    total += walk(part.from)
                }
            }
            return total
        }
        return walk(item.from)
    }

    /// right after the game starts, before anything is bought: the base build's starting item.
    private func starterSuggestion(_ ctx: Context) -> BuildSuggestion? {
        guard ctx.gameTime < 150,
              !ctx.owned.contains(where: { !$0.tags.contains("Trinket") && !$0.tags.contains("Consumable") })
                || ctx.owned.isEmpty,
              let id = ctx.base.starter.first, let item = catalog.item(id), ctx.shop.contains(id) else { return nil }
        let then = ctx.base.starter.dropFirst().compactMap { catalog.item($0) }.first
            ?? ctx.base.core.compactMap { catalog.item($0) }.first {
                ctx.shop.contains($0.id) && !classifier.categories($0.id).contains(.antiHeal)
            }
        return BuildSuggestion(
            next: ItemRef(item), reasons: ["starting item"], then: then.map { ItemRef($0) },
            costRemaining: max(0, item.goldTotal - Int(ctx.gold)),
            goldProgress: item.goldTotal > 0 ? min(1, max(0, ctx.gold) / Double(item.goldTotal)) : 1,
            isCounter: false)
    }

    func context(snapshot: LiveGameSnapshot, base: BaseBuild?) -> Context? {
        guard snapshot.isReady, snapshot.hasLiveFeatures, let me = snapshot.me else { return nil }
        let gameTime = snapshot.gameData?.gameTime ?? 0
        let champ = champions.champion(id: me.championID) ?? champions.champion(displayName: me.championName)
            ?? DDChampion(id: me.championID, key: 0, name: me.championName)
        let role = me.position.flatMap { Role(livePosition: $0) } ?? .mid
        let aram = snapshot.isHowlingAbyss
        let shop = aram ? abyssShop : riftShop
        let build = resolvedBase(base, champion: champ, role: role, aram: aram, shop: shop)
        let damage = damageType(of: build, champion: champ, archetype: ChampionArchetype(champion: champ))
        let archetype = Self.archetype(ChampionArchetype(champion: champ), following: damage, champion: champ)

        let enemies = snapshot.enemies
        let profile = ThreatProfile.analyze(enemies: enemies, catalog: catalog, champions: champions,
                                            gameTime: gameTime, classifier: classifier)
        var need = needs(profile, damage: damage, archetype: archetype)
        if let value = need[.antiHeal], snapshot.allies.contains(where: { ally in
            ally.items.contains { classifier.categories($0.itemID).contains(.antiHeal) }
        }) {
            need[.antiHeal] = value * 0.4 // Ranking weight, not a game stat.
        }
        return Context(me: me, archetype: archetype, damage: damage, base: build,
                       owned: me.items.compactMap { catalog.item($0.itemID) }, profile: profile,
                       need: need,
                       gold: snapshot.activePlayer?.currentGold ?? 0, gameTime: gameTime, enemies: enemies,
                       shop: shop)
    }

    /// the class the item filter uses follows the build's damage: an ap teemo or gwen is a mage, an ad mage pick a
    /// fighter. tanks and enchanters keep their class.
    static func archetype(_ a: ChampionArchetype, following damage: DamageType, champion: DDChampion) -> ChampionArchetype {
        switch (a, damage) {
        case (.marksman, .magic), (.assassinAD, .magic), (.fighter, .magic): return .mage
        case (.mage, .physical):
            if champion.tags.contains("Marksman") { return .marksman }
            return champion.tags.contains("Assassin") ? .assassinAD : .fighter
        default: return a
        }
    }

    /// the given base is used only while it still resolves to legal core items (op.gg drift / unknown ids).
    private func resolvedBase(_ base: BaseBuild?, champion: DDChampion, role: Role, aram: Bool,
                              shop: Set<Int>) -> BaseBuild {
        if let base, base.core.contains(where: { isLegalBaseItem($0, shop: shop) }) { return base }
        return ClassTemplates.baseBuild(for: champion, role: role, aram: aram, catalog: catalog, patch: catalog.version)
    }

    private func damageType(of build: BaseBuild, champion: DDChampion, archetype: ChampionArchetype) -> DamageType {
        var ad = 0.0, ap = 0.0
        for id in build.core where catalog.item(id) != nil {
            let d = classifier.damageProfile(id)
            ad += d.ad; ap += d.ap
        }
        if ad == 0 && ap == 0 {
            switch archetype {
            case .tank: return .none
            case .mage, .enchanter: return .magic
            default: return champion.dealsMostlyMagic ? .magic : .physical
            }
        }
        return ad >= ap ? .physical : .magic
    }

    func needs(_ p: ThreatProfile, damage: DamageType, archetype: ChampionArchetype) -> [CounterCategory: Double] {
        var n: [CounterCategory: Double] = [:]
        if p.healing >= 0.45 { n[.antiHeal] = p.healing }
        if damage == .physical, p.armorStack >= 1.1 { n[.armorPen] = min(1, p.armorStack / 1.6) }
        if damage == .magic, p.mrStack >= 1.1 { n[.magicPen] = min(1, p.mrStack / 1.6) }
        var armor = p.adShare >= 0.6 ? (p.adShare - 0.5) * 2 : 0
        if p.critCarry { armor = max(armor, 0.5) }
        if armor > 0 { n[.armor] = armor }
        if p.adShare <= 0.4 { n[.magicResist] = (0.5 - p.adShare) * 2 }
        if p.critCarry { n[.antiCrit] = 0.7 }
        if !p.burstAssassins.isEmpty, archetype == .mage || archetype == .marksman {
            let v = min(1, 0.5 + 0.15 * Double(p.burstAssassins.count - 1))
            n[.stasis] = v
            n[.lifeline] = v
            n[.spellShield] = v * 0.8
        }
        if p.heavyCC { n[.tenacity] = 0.7 }
        if p.shields >= 0.45 { n[.antiShield] = p.shields }
        return n
    }

    func ranked(snapshot: LiveGameSnapshot, base: BaseBuild?) -> [Candidate] {
        guard let ctx = context(snapshot: snapshot, base: base) else { return [] }
        return ranked(ctx)
    }

    func ranked(_ ctx: Context) -> [Candidate] {
        // boots count too, unless they sit outside the six item slots (bot lane's quest moves them out).
        // unfinished items don't: they are built into the next one or sold.
        let taken = ctx.me.items.filter { owned in
            Self.itemSlots.contains(owned.slot) && catalog.item(owned.itemID).map(Self.isFinished) == true
        }
        if taken.count >= Self.itemSlots.count { return [] }

        let ownedIDs = Set(ctx.owned.map(\.id))
        let priority = basePriorities(ctx.base)
        var pool: [Int: Candidate] = [:]

        func consider(_ item: DDItem, basePriority: Double, fromBase: Bool) {
            guard let candidate = candidate(for: item, basePriority: basePriority, fromBase: fromBase,
                                            ctx: ctx, ownedIDs: ownedIDs) else { return }
            if let existing = pool[item.id], existing.score >= candidate.score { return }
            pool[item.id] = candidate
        }

        for (id, p) in priority {
            if let item = catalog.item(id) { consider(item, basePriority: p, fromBase: true) }
        }
        if !ctx.need.isEmpty {
            for id in ctx.shop where priority[id] == nil {
                if let item = catalog.item(id) { consider(item, basePriority: 0, fromBase: false) }
            }
        }
        if let boots = bootsCandidate(ctx) { pool[boots.item.id] = boots }

        return pool.values.sorted {
            if $0.score != $1.score { return $0.score > $1.score }
            if $0.basePriority != $1.basePriority { return $0.basePriority > $1.basePriority }
            return $0.item.id < $1.item.id
        }
    }

    /// earlier base items weigh more; situational ones start lower and fade faster.
    private func basePriorities(_ base: BaseBuild) -> [Int: Double] {
        var priority: [Int: Double] = [:]
        for (i, id) in base.core.enumerated() {
            priority[id] = max(priority[id] ?? 0, max(0.5, 1.0 - 0.1 * Double(i)))
        }
        for (i, id) in base.situational.enumerated() {
            priority[id] = max(priority[id] ?? 0, max(0.2, 0.4 - 0.02 * Double(i)))
        }
        return priority
    }

    private func hasCore(_ ctx: Context) -> Bool {
        ctx.owned.contains { !$0.isBoots && Self.isFinished($0) }
    }

    private func earlyHealCut(_ ctx: Context) -> ItemRef? {
        guard !hasCore(ctx), (ctx.need[.antiHeal] ?? 0) >= 0.45,
              ctx.enemies.contains(where: { enemy in
                  ThreatProfile.sustainChampions.contains(enemy.championID) &&
                  (enemy.scores.kills > 0 || enemy.items.contains { part in
                      guard let item = catalog.item(part.itemID) else { return false }
                      return !item.tags.contains("Consumable") && !item.tags.contains("Trinket") && item.goldTotal > 0
                  })
              }) else { return nil }
        // SR / ARAM, Data Dragon 16.24.1. Bramble Vest, Oblivion Orb, Executioner's Calling.
        let id = ctx.archetype == .tank ? 3076 : ctx.damage == .magic ? 3916 : 3123
        guard ctx.shop.contains(id), let item = catalog.item(id),
              !ctx.owned.contains(where: { classifier.categories($0.id).contains(.antiHeal) }) else { return nil }
        return ItemRef(item)
    }

    private func candidate(for item: DDItem, basePriority: Double, fromBase: Bool, ctx: Context,
                           ownedIDs: Set<Int>) -> Candidate? {
        guard ctx.shop.contains(item.id), Self.isFinished(item), !item.isBoots,
              !ownedIDs.contains(item.id), !conflictsWithOwned(item, owned: ctx.owned) else { return nil }
        if classifier.categories(item.id).contains(.antiHeal), !hasCore(ctx) { return nil }
        // base items are trusted (never dropped for class fit) but their counter value still scales with it.
        let itemFit = fromBase ? (opposesDamage(item, ctx.damage) ? 0 : max(0.5, fit(item, ctx))) : fit(item, ctx)
        guard itemFit > 0 else { return nil }

        let covered = coveredCategories(for: item, owned: ctx.owned)
        var answered: [(category: CounterCategory, value: Double)] = []
        var penalty = 0.0
        for category in classifier.categories(item.id) {
            guard let need = ctx.need[category], need > 0 else { continue }
            if covered.contains(category) { penalty = 0.5; continue }
            answered.append((category, need * (Self.weights[category] ?? 0.5) * itemFit))
        }
        answered.sort { $0.value != $1.value ? $0.value > $1.value : $0.category.rawValue < $1.category.rawValue }
        guard fromBase || !answered.isEmpty else { return nil }
        // an item whose components are already in the inventory is half bought: finishing it comes first.
        let started = item.goldTotal > 0 ? Double(ownedCredit(for: item, owned: ctx.owned)) / Double(item.goldTotal) : 0
        let score = basePriority + answered.reduce(0) { $0 + $1.value } - penalty + Self.startedBonus * started
        return Candidate(item: item, score: score, basePriority: basePriority, answered: answered, isBoots: false)
    }

    private func isLegalBaseItem(_ id: Int, shop: Set<Int>) -> Bool {
        guard let item = catalog.item(id) else { return false }
        return shop.contains(id) && Self.isFinished(item)
    }

    private func bootsCandidate(_ ctx: Context) -> Candidate? {
        guard ctx.gameTime >= Self.bootsMinGameTime else { return nil }
        if ctx.owned.contains(where: { $0.isBoots && $0.depth >= 2 }) { return nil }
        let p = ctx.profile
        let weight = { (category: CounterCategory) in (ctx.need[category] ?? 0) * (Self.weights[category] ?? 0) }
        var chosen: DDItem?
        var reasons: [String] = []
        var bonus = 0.0
        let frontline = ctx.archetype == .tank || ctx.archetype == .fighter
        if frontline, p.adShare >= 0.65, autoAttackerCount(ctx.enemies) >= 2, let steelcaps = catalog.item(named: "Plated Steelcaps") {
            chosen = steelcaps
            reasons = p.reasons[.armor].map { Array($0.prefix(1)) } ?? []
            bonus = weight(.armor)
        } else if frontline, p.heavyCC || p.adShare <= 0.35, let mercs = catalog.item(named: "Mercury's Treads") {
            chosen = mercs
            reasons = (p.heavyCC ? p.reasons[.tenacity] : p.reasons[.magicResist]).map { Array($0.prefix(1)) } ?? []
            bonus = (p.heavyCC ? weight(.tenacity) : 0) + weight(.magicResist)
        } else if let id = ctx.base.boots, [3047, 3111].contains(id),
                  ctx.archetype == .marksman || ctx.archetype == .mage {
            // Data Dragon 16.24.1, SR / ARAM. Keep offensive boots for carries.
            chosen = catalog.item(ctx.archetype == .marksman ? 3006 : 3020)
        } else if let id = ctx.base.boots, let b = catalog.item(id) {
            chosen = b
        }
        guard var boots = chosen, ctx.shop.contains(boots.id), boots.depth >= 2 else { return nil }
        if opposesDamage(boots, ctx.damage), let fallback = ctx.base.boots.flatMap({ catalog.item($0) }) {
            boots = fallback
            reasons = []; bonus = 0
        }
        return Candidate(item: boots, score: Self.bootsBasePriority + bonus, basePriority: Self.bootsBasePriority,
                         answered: [], isBoots: true, bootsReasons: reasons)
    }

    private func autoAttackerCount(_ enemies: [Player]) -> Int {
        enemies.filter { enemy in
            let champ = champions.champion(id: enemy.championID) ?? champions.champion(displayName: enemy.championName)
            if champ?.tags.first == "Marksman" { return true }
            return enemy.items.contains { item in
                let stats = catalog.item(item.itemID)?.stats
                return (stats?["PercentAttackSpeedMod"] ?? 0) > 0 || (stats?["FlatCritChanceMod"] ?? 0) > 0
            }
        }.count
    }

    private func opposesDamage(_ item: DDItem, _ damage: DamageType) -> Bool {
        let d = classifier.damageProfile(item.id)
        guard d.ad + d.ap > 0 else { return false }
        switch damage {
        case .physical: return d.ap > d.ad
        case .magic: return d.ad > d.ap
        case .none: return false
        }
    }

    /// 0 = not for this champion; otherwise a multiplier on the counter value.
    func fit(_ item: DDItem, _ ctx: Context) -> Double {
        let d = classifier.damageProfile(item.id)
        let hasDamage = d.ad + d.ap > 0
        let isAD = hasDamage && d.ad >= d.ap
        let isAP = hasDamage && d.ap > d.ad
        let tags = Set(item.tags)
        let cats = classifier.categories(item.id)
        let isCrit = tags.contains("CriticalStrike")
        switch ctx.archetype {
        case .marksman:
            // crit / attack-speed items, or ad items whose point is staying alive (ga, maw, mercurial, shieldbow).
            guard isAD else { return 0 }
            if isCrit || tags.contains("AttackSpeed") { return 1 }
            return cats.isDisjoint(with: [.lifeline, .stasis, .tenacity, .magicResist]) ? 0 : 0.85
        case .assassinAD:
            guard isAD, !isCrit else { return 0 }
            if tags.contains("ArmorPenetration") { return 1 }
            return cats.isDisjoint(with: [.lifeline, .stasis, .spellShield, .magicResist]) ? 0.6 : 0.85
        case .fighter:
            if isAD { return isCrit ? 0 : 1 }
            return hasDamage ? 0 : 0.8
        case .mage:
            return isAP ? 1 : 0
        case .tank:
            return hasDamage ? 0 : 1
        case .enchanter:
            // supports rarely want damage items; utility items without damage stats are fine.
            if isAD { return 0 }
            return isAP ? 0.5 : (cats.isDisjoint(with: [.antiHeal]) ? 1 : 0)
        }
    }

    private func components(of item: DDItem) -> Set<Int> {
        var out: Set<Int> = []
        var stack = item.from
        while let id = stack.popLast() {
            guard out.insert(id).inserted, let c = catalog.item(id) else { continue }
            stack.append(contentsOf: c.from)
        }
        return out
    }

    /// categories already answered by owned items, not counting `item`'s own components (they get upgraded).
    private func coveredCategories(for item: DDItem, owned: [DDItem]) -> Set<CounterCategory> {
        let parts = components(of: item)
        var covered: Set<CounterCategory> = []
        for o in owned where !parts.contains(o.id) { covered.formUnion(classifier.categories(o.id)) }
        return covered
    }

    private func uniqueKeys(_ item: DDItem) -> Set<String> {
        var keys = groupsByID[item.id] ?? []
        for c in classifier.categories(item.id).intersection(Self.uniqueCategories) { keys.insert("cat:" + c.rawValue) }
        return keys
    }

    private func conflictsWithOwned(_ item: DDItem, owned: [DDItem]) -> Bool {
        let keys = uniqueKeys(item)
        guard !keys.isEmpty else { return false }
        let parts = components(of: item)
        return owned.contains { !parts.contains($0.id) && !uniqueKeys($0).isDisjoint(with: keys) }
    }

    private func conflicts(_ a: Candidate, _ b: Candidate) -> Bool {
        if a.isBoots && b.isBoots { return true }
        return !uniqueKeys(a.item).isDisjoint(with: uniqueKeys(b.item))
    }

    func chips(for c: Candidate, profile: ThreatProfile) -> [String] {
        if c.isBoots { return c.bootsReasons }
        var out: [String] = []
        for (category, _) in c.answered {
            guard let labels = profile.reasons[category], let first = labels.first else { continue }
            var chip = first
            for suffix in [" healing", " shields"] where labels.count >= 2 && labels[0].hasSuffix(suffix)
                && labels[1].hasSuffix(suffix) {
                chip = String(labels[0].dropLast(suffix.count)) + " + " + labels[1]
            }
            if !out.contains(chip) { out.append(chip) }
            if out.count == 3 { break }
        }
        return out
    }
}
