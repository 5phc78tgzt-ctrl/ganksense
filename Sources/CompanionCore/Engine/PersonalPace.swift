import Foundation

public struct FarmCheckpoint: Codable, Equatable, Sendable {
    public let cs: Int
    /// Estimated held gold plus item value, the same measure used by the gold goal.
    public let gold: Int?

    static let minutes = [5, 10, 15, 20]

    static func minute(at time: Double) -> Int? {
        minutes.first { (0...5).contains(time - Double($0 * 60)) }
    }

    static func gold(_ snapshot: LiveGameSnapshot, _ me: Player, _ catalog: ItemCatalog?) -> Int? {
        guard snapshot.activePlayer?.currentGold != nil, let catalog,
              me.items.allSatisfy({ catalog.item($0.itemID) != nil || $0.price != nil }) else { return nil }
        let value = GoalTracker.totalGold(snapshot, me: me, catalog: catalog)
        guard (0...1_000_000).contains(value) else { return nil }
        return Int(value.rounded())
    }
}

/// Comparisons use this player's stored games only. Never extrapolate across a missing observation.
public enum PersonalPace {
    public struct Target: Equatable, Sendable {
        public let average: Double
        public let target: Double
        public let games: Int
        public let scope: String
    }

    struct Baseline {
        let average: Double
        let scope: String
        let count: Int
    }

    static func baseline(_ records: [GameRecord], champion: String, role: Role?,
                         value: (GameRecord) -> Double?) -> Baseline? {
        guard let role else { return nil }
        var sameChampion = [Double](), sameRole = [Double]()
        for record in records where !record.isVoid && record.role == role {
            guard let reading = value(record) else { continue }
            sameRole.append(reading)
            if record.champion.caseInsensitiveCompare(champion) == .orderedSame { sameChampion.append(reading) }
        }
        let exact = sameChampion.count >= 5
        let readings = exact ? sameChampion : sameRole
        guard readings.count >= 5 else { return nil }
        let scope = (exact ? champion + " " : "") + role.rawValue.uppercased()
        return Baseline(average: readings.reduce(0, +) / Double(readings.count), scope: scope, count: readings.count)
    }

    private static func reading(_ record: GameRecord, time: Double, gold: Bool) -> Double? {
        guard let checkpoints = record.checkpoints, time >= 300, time <= 1200 else { return nil }
        func value(_ minute: Int) -> Double? {
            guard let sample = checkpoints[minute] else { return nil }
            return gold ? sample.gold.map(Double.init) : Double(sample.cs)
        }
        let lower = Int(time / 300) * 5
        guard let a = value(lower) else { return nil }
        let fraction = (time - Double(lower * 60)) / 300
        if fraction == 0 { return a }
        guard let b = value(lower + 5) else { return nil }
        return a + (b - a) * fraction
    }

    static func line(snapshot: LiveGameSnapshot, champion: String, role: Role?, records: [GameRecord],
                     catalog: ItemCatalog?, gold: Bool) -> String? {
        guard snapshot.isRecordable, let me = snapshot.me, me.isDead, me.scores.hasCreepScore,
              let seconds = snapshot.gameData?.gameTime.rounded(.down),
              let typical = baseline(records, champion: champion, role: role, value: {
                  reading($0, time: seconds, gold: gold)
              }) else { return nil }
        let current: String
        if gold {
            guard let value = FarmCheckpoint.gold(snapshot, me, catalog) else { return nil }
            current = "Gold ≈\(value)"
        } else {
            current = "CS \(me.scores.creepScore)"
        }
        let time = String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
        return "\(current) at \(time), usually ~\(Int(typical.average.rounded()))"
    }

    /// The next whole step above the mean, using the most recently played champion and role.
    public static func target(goal: Goal, records: [GameRecord]) -> Target? {
        guard let minute = goal.minutes, FarmCheckpoint.minutes.contains(minute),
              let latest = records.filter({ !$0.isVoid }).max(by: { $0.date < $1.date }) else { return nil }
        let step: Double
        switch goal.preset {
        case .csAt10: step = 5
        case .csPerMinAt20: step = 0.5
        case .goldAt15: step = 250
        default: return nil
        }
        guard let result = baseline(records, champion: latest.champion, role: latest.role, value: {
            reading($0, time: Double(minute * 60), gold: goal.preset == .goldAt15)
        }) else { return nil }
        let average = goal.preset == .csPerMinAt20 ? result.average / Double(minute) : result.average
        return Target(average: average, target: (floor(average / step) + 1) * step,
                      games: result.count, scope: result.scope)
    }
}
