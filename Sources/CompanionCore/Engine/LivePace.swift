import Foundation

/// User-defined full-game rates when the client cannot supply a comparison for this role.
/// A zero rate leaves that row unscored.
public struct PracticeRates: Equatable, Codable, Sendable {
    public var cs: Double = 0
    public var gold: Int = 0
    public init() {}
}

public struct LivePace: Equatable, Sendable {
    public struct Row: Equatable, Sendable {
        public let metric: String
        public let current: Int?
        public let target: Int?
        public let inFive: Int?
        public let source: String?
        public var gap: Int? {
            guard let current, let target else { return nil }
            return current - target
        }
    }

    public let title: String
    public let detail: String
    public let rows: [Row]
    public var mixed: Bool { Set(rows.compactMap(\.source)).count > 1 }

    /// A straight training line through a full-game rate, never a measured tier percentile.
    /// Personal readings instead interpolate between recorded checkpoints in the same game.
    static func make(_ snapshot: LiveGameSnapshot, queue: Int?, tier: TierPace?, catalog: ItemCatalog?,
                     records: [GameRecord], rates: [String: PracticeRates]) -> Self? {
        guard snapshot.isSummonersRift || snapshot.isPracticeTool,
              let seconds = snapshot.gameData?.gameTime, (1...86400).contains(seconds),
              let me = snapshot.me else { return nil }
        let role = me.position.flatMap(Role.init(livePosition:))
        let minutes = seconds / 60
        let actual = PaceSample.reading(snapshot, me: me, catalog: catalog)
        let tier = tier.flatMap { snapshot.isSummonersRift && $0.queue == queue && $0.role == role ? $0 : nil }
        let practice = role.flatMap { rates[$0.rawValue] }
        let recent = snapshot.isSummonersRift ? PaceTimeline.recent(records, role: role, queue: queue) : []
        var rows = [Row]()
        var hasTier = false, hasPractice = false
        var counts = Set<Int>()
        for metric in PaceMetric.allCases {
            var target: Int?, inFive: Int?, source: String?
            if let tier, let rate = metric.rate(in: tier) {
                target = Int((minutes * rate).rounded())
                inFive = Int(((minutes + 5) * rate).rounded())
                source = tier.sampleSize.map { "Sample · \($0)" } ?? tier.tier.capitalized
                hasTier = true
            } else if let rate = metric.rate(in: practice) {
                target = Int((minutes * rate).rounded())
                inFive = Int(((minutes + 5) * rate).rounded())
                source = "Practice"
                hasPractice = true
            } else if let average = metric.average(recent, seconds: seconds) {
                target = average.target
                source = "You · \(average.count)"
                counts.insert(average.count)
            }
            if actual[metric] != nil || target != nil {
                rows.append(Row(metric: metric.rawValue, current: actual[metric], target: target,
                                inFive: inFive, source: source))
            }
        }
        let title: String
        var details = [String]()
        let lane = role?.rawValue.uppercased() ?? ""
        if hasTier, let tier {
            title = hasPractice || !counts.isEmpty ? "Mixed pace · \(lane)" :
                "\(tier.tier.capitalized) \(lane) · linear pace"
            details.append((tier.sampleSize == nil ? "League averages · " : "Solo sample · ") + tier.label)
        } else if hasPractice {
            title = counts.isEmpty ? "Practice · \(lane)" : "Practice + history · \(lane)"
        } else if let count = counts.first {
            title = counts.count == 1 ? "Your \(lane) · \(count) games" : "Your \(lane) history"
        } else {
            title = "Your pace"
            details.append("No targets available. Set practice rates below.")
        }
        if hasPractice { details.append("Practice uses your own per-minute goals.") }
        if !counts.isEmpty { details.append("Your same-queue history uses at least five games per stat.") }
        let detail = details.joined(separator: " ")
        return rows.isEmpty ? nil : Self(title: title, detail: detail, rows: rows)
    }
}

/// Show only what the scoreboard actually supplied. A spell name says nothing about readiness.
public struct MatchRow: Equatable, Sendable {
    public let champion: String
    public let role: String
    public let level: Int?
    public let spells: String
    public let kda: String?
    public let cs: Int?
    public let items: [Int]
    public let dead: Bool

    public init(_ player: Player) {
        champion = player.championName.isEmpty ? "Unknown" : player.championName
        role = player.position.flatMap(Role.init(livePosition:))?.rawValue.uppercased() ?? "—"
        level = (1...99).contains(player.level) ? player.level : nil
        spells = player.summonerSpellNames.filter { !$0.isEmpty }.prefix(2).joined(separator: " · ")
        let scores = player.scores
        kda = player.hasTakedowns && player.hasDeaths ? "\(scores.kills)/\(scores.deaths)/\(scores.assists)" : nil
        cs = player.hasCreepScore && scores.creepScore >= 0 ? scores.creepScore : nil
        items = player.items.prefix(7).map(\.itemID)
        dead = player.isDead
    }
}
