import Foundation

/// A queue- and role-specific comparison. Rates must have explicit units in the response.
public struct TierPace: Equatable, Codable, Sendable {
    let queue: Int
    let role: Role
    let tier: String
    let cs: Double?
    let gold: Double?
    let cc: Double?
    let vision: Double?
    var sampleSize: Int?
    var playerCount: Int?

    /// Fallback for client versions without career averages. Use only the already-loaded
    /// Solo/Duo histories of players currently one tier up. Do not retain individual rows.
    static func samples(board: ScoutBoard, histories: [String: [MatchSummary]]) -> [Role: Self] {
        let mine = board.players.filter(\.isMe)
        guard mine.count == 1, let tier = above(mine[0].rank?.tier) else { return [:] }
        let players = Set(board.players.filter { !$0.isMe && $0.rank?.tier == tier }.compactMap(\.puuid))
        var result = [Role: Self]()
        for role in Role.allCases {
            var samples = [(Scoreline, Double)]()
            var contributors = 0
            for player in players.sorted() {
                var seen = Set<Int>()
                for game in histories[player] ?? [] {
                    guard game.queueId == 420, game.sampleRole == role, !game.remake, game.gameId > 0,
                          (600...7200).contains(game.durationSec), let score = game.sampleScore,
                          seen.insert(game.gameId).inserted else { continue }
                    samples.append((score, Double(game.durationSec) / 60))
                }
                if !seen.isEmpty { contributors += 1 }
            }
            guard samples.count >= 5, contributors >= 2 else { continue }
            func mean(_ reading: (Scoreline) -> Int?) -> Double? {
                let rates = samples.compactMap { score, minutes in reading(score).map { Double($0) / minutes } }
                guard rates.count == samples.count else { return nil }
                return rates.reduce(0, +) / Double(rates.count)
            }
            result[role] = Self(queue: 420, role: role, tier: tier, cs: mean { $0.cs }, gold: mean { $0.goldEarned },
                                cc: mean { $0.ccSeconds }, vision: mean { $0.vision },
                                sampleSize: samples.count, playerCount: contributors)
        }
        return result
    }

    static func above(_ tier: String?) -> String? {
        let tiers = ["IRON", "BRONZE", "SILVER", "GOLD", "PLATINUM", "EMERALD", "DIAMOND",
                     "MASTER", "GRANDMASTER", "CHALLENGER"]
        guard let tier, let index = tiers.firstIndex(of: tier.uppercased()), index + 1 < tiers.count else { return nil }
        return tiers[index + 1]
    }

    var label: String {
        let name = "\(tier.capitalized) \(role.rawValue.uppercased())"
        if let sampleSize, let playerCount { return "\(name) · \(sampleSize) games from \(playerCount) players" }
        return name + (queue == 420 ? " · Solo/Duo" : " · Flex")
    }
}

public struct Performance: Equatable, Sendable {
    public struct Row: Equatable, Sendable {
        public let name: String
        public let current: String
        public let target: String?
        public let gap: String?
    }
    public let reference: String
    public let rows: [Row]
    public let tip: String?

    /// Compare final rates with final rates. A missing metric is never zero and no rank is inferred.
    public static func review(_ record: GameRecord, history: [GameRecord]) -> Self? {
        guard !record.isVoid, let score = record.score, record.durationSec >= 300 else { return nil }
        let minutes = record.durationSec / 60
        let tier = record.tierPace.flatMap {
            $0.role == record.role && $0.queue == record.queueID ? $0 : nil
        }
        let prior = history.filter { $0.date < record.date && $0.id != record.id && $0.durationSec >= 300 }
        var rows = [Row]()
        var personalMetrics = [String]()
        var hasTier = false
        var tips = [(Double, String)]()
        func add(_ name: String, _ amount: Int?, _ rate: Double?, _ key: (Scoreline) -> Int?, _ action: String) {
            guard let amount, (0...1_000_000).contains(amount) else { return }
            let actual = Double(amount) / minutes
            var target = rate
            if rate == nil {
                target = PersonalPace.baseline(prior, champion: record.champion, role: record.role) { game in
                    guard let score = game.score, let amount = key(score), (0...1_000_000).contains(amount),
                          record.queueID == nil || game.queueID == record.queueID else { return nil }
                    return Double(amount) * 60 / game.durationSec
                }?.average
                if target != nil { personalMetrics.append(name) }
            } else {
                hasTier = true
            }
            func display(_ value: Double) -> String { String(format: name == "Gold" ? "%.0f" : "%.2f", value) }
            let gap = target.map { String(format: "%+.1f", (actual - $0) * 10) }
            rows.append(.init(name: name, current: display(actual), target: target.map(display), gap: gap))
            if let target, target > actual, target.isFinite, target <= 5000,
               display(target) != display(actual), !(record.role == .support && name == "CS") {
                let more = max(1, Int(((target - actual) * 10 - 0.00001).rounded(.up)))
                tips.append(((target - actual) / target, "Gap per 10 min · \(more) \(name). \(action)"))
            }
        }
        add("CS", score.cs, tier?.cs, { $0.cs }, record.role == .jungle
            ? "Review idle time between camps." : "Check the waves you missed on recalls.")
        add("Gold", score.goldEarned, tier?.gold, { $0.goldEarned }, "Review missed income before your first two purchases.")
        add("CC seconds", score.ccSeconds, tier?.cc, { $0.ccSeconds }, "Check whether your disables overlapped with allied CC.")
        add("Vision", score.vision, tier?.vision, { $0.vision }, "Review ward uptime around objectives.")
        var reference = "No comparison data yet"
        if hasTier, let tier {
            reference = (tier.sampleSize == nil ? "League client · " : "Solo sample · ") + tier.label
            if !personalMetrics.isEmpty {
                reference += " · Your history for " + personalMetrics.joined(separator: ", ")
            }
        } else if !personalMetrics.isEmpty {
            reference = "Your prior games in this role"
        }
        let tip = tips.max { $0.0 < $1.0 }?.1
        return Self(reference: reference, rows: rows, tip: tip)
    }

    /// The live API has spendable gold, not gold earned or CC time. Never compare the wallet
    /// to a full-game gold rate. Use a matched opponent for CS when rank averages are missing.
    static func live(_ snapshot: LiveGameSnapshot, target: TierPace?) -> String? {
        guard let me = snapshot.me, me.hasCreepScore, let seconds = snapshot.gameData?.gameTime,
              seconds >= 180, let role = me.position.flatMap(Role.init(livePosition:)),
              snapshot.isSummonersRift else { return nil }
        if let target, target.role == role, let cs = target.cs {
            let source = target.sampleSize == nil ? "avg" : "sample"
            return String(format: "%@ %@ · %.1f CS/min", target.tier.capitalized, source, cs)
        }
        let opponents = snapshot.enemies.filter { $0.position.flatMap(Role.init(livePosition:)) == role }
        guard opponents.count == 1, let enemy = opponents.first, enemy.hasCreepScore,
              (0...10000).contains(enemy.scores.creepScore), (0...10000).contains(me.scores.creepScore) else { return nil }
        let gap = me.scores.creepScore - enemy.scores.creepScore
        return "vs \(enemy.championName) · \(gap > 0 ? "+" : "")\(gap) CS"
    }
}
