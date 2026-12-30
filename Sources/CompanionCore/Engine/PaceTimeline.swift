import Foundation

/// Only the local player's scoreboard values. Gold is consistently the wallet plus item
/// estimate, including after the client supplies the separate, final gold-earned figure.
public struct PaceSample: Equatable, Codable, Sendable {
    var cs: Int?
    var gold: Int?
    var vision: Int?

    static func reading(_ snapshot: LiveGameSnapshot, me: Player, catalog: ItemCatalog?) -> Self {
        Self(cs: me.hasCreepScore ? me.scores.creepScore : nil,
             gold: FarmCheckpoint.gold(snapshot, me, catalog),
             vision: me.hasWardScore && (0...10000).contains(me.scores.wardScore)
                 ? Int(me.scores.wardScore.rounded(.down)) : nil)
    }

    subscript(_ metric: PaceMetric) -> Int? {
        let amount: Int?
        switch metric {
        case .cs: amount = cs
        case .gold: amount = gold
        case .vision: amount = vision
        }
        guard let amount, (0...(metric == .gold ? 1_000_000 : 10000)).contains(amount) else { return nil }
        return amount
    }
}

public enum PaceMetric: String, CaseIterable, Sendable {
    case cs = "CS", gold = "Gold ≈", vision = "Vision"

    func rate(in tier: TierPace?) -> Double? {
        let value: Double?
        switch self {
        case .cs: value = tier?.cs
        case .gold: value = tier?.gold
        case .vision: value = tier?.vision
        }
        guard let value, (0...2500).contains(value) else { return nil }
        return value
    }

    func rate(in practice: PracticeRates?) -> Double? {
        guard let practice else { return nil }
        switch self {
        case .cs: return (0.5...20).contains(practice.cs) ? practice.cs : nil
        case .gold: return (25...1500).contains(practice.gold) ? Double(practice.gold) : nil
        case .vision: return nil
        }
    }

    func observation(_ record: GameRecord, minute: Int) -> Int? {
        if let legacy = record.checkpoints?[minute] {
            if self == .cs, (0...10000).contains(legacy.cs) { return legacy.cs }
            if self == .gold, let gold = legacy.gold, (0...1_000_000).contains(gold) { return gold }
        }
        return record.paceMinutes?[minute]?[self]
    }

    /// Interpolate between adjacent observations in a single match. Only games recorded
    /// before per-minute sampling use the longer five-minute intervals.
    func reading(_ record: GameRecord, seconds: Double) -> Double? {
        guard (60...86400).contains(seconds) else { return nil }
        let interval = record.paceMinutes == nil ? 5 : 1
        let minute = Int(seconds / 60) / interval * interval
        guard let first = observation(record, minute: minute) else { return nil }
        let elapsed = seconds - Double(minute * 60)
        if elapsed == 0 { return Double(first) }
        guard let second = observation(record, minute: minute + interval) else { return nil }
        return Double(first) + Double(second - first) * elapsed / Double(interval * 60)
    }

    func average(_ records: [GameRecord], seconds: Double) -> (target: Int, count: Int)? {
        let values = records.compactMap { reading($0, seconds: seconds) }
        guard values.count >= 5 else { return nil }
        return (Int((values.reduce(0, +) / Double(values.count)).rounded()), values.count)
    }
}

/// Visible in the companion window and after the game. Missing minute samples stay missing.
/// Tier rates are projections, never measured observations at the given minute.
public struct PaceTimeline: Equatable, Sendable {
    public struct Point: Equatable, Sendable {
        public let minute: Int
        public let value: Int
        public let sampleSize: Int?
        /// Give each uninterrupted stretch its own line. A missing minute breaks the graph.
        public let segment: Int
    }

    public struct Series: Equatable, Sendable {
        public let metric: PaceMetric
        public let actual: [Point]
        public let previous: [Point]
        public let projected: [Point]
    }

    public let series: [Series]
    public let tierLabel: String?

    /// History is stored oldest first. Select games before filtering individual measurements.
    static func recent(_ history: [GameRecord], role: Role?, queue: Int?) -> [GameRecord] {
        guard let role, let queue else { return [] }
        return Array(history.reversed().lazy.filter {
            $0.queueID == queue && $0.role == role && !$0.isVoid
        }.prefix(20))
    }

    public static func review(_ record: GameRecord, history: [GameRecord]) -> Self? {
        guard !record.isVoid else { return nil }
        var minutes = record.paceMinutes ?? [:]
        for (minute, checkpoint) in record.checkpoints ?? [:] {
            var sample = minutes[minute] ?? PaceSample()
            sample.cs = checkpoint.cs
            sample.gold = checkpoint.gold ?? sample.gold
            minutes[minute] = sample
        }
        return make(minutes: minutes, role: record.role, queue: record.queueID, tier: record.reviewTier,
                    history: history.filter { $0.date < record.date && $0.id != record.id })
    }

    static func make(minutes: [Int: PaceSample], role: Role?, queue: Int?, tier: TierPace?,
                     history: [GameRecord]) -> Self? {
        guard let last = minutes.keys.filter({ (1...1440).contains($0) }).max() else { return nil }
        let recent = recent(history, role: role, queue: queue)
        let tier = tier.flatMap { $0.role == role && $0.queue == queue ? $0 : nil }
        var series = [Series]()
        for metric in PaceMetric.allCases {
            let rate = metric.rate(in: tier)
            var actual = [Point](), previous = [Point](), projected = [Point]()
            func append(_ points: inout [Point], minute: Int, value: Int, count: Int? = nil) {
                let segment = points.last.flatMap { $0.minute == minute - 1 ? $0.segment : nil } ?? minute
                points.append(Point(minute: minute, value: value, sampleSize: count, segment: segment))
            }
            for minute in 1...last {
                if let value = minutes[minute]?[metric] {
                    append(&actual, minute: minute, value: value)
                }
                let values = recent.compactMap { metric.observation($0, minute: minute) }
                if !values.isEmpty {
                    let mean = Double(values.reduce(0, +)) / Double(values.count)
                    append(&previous, minute: minute, value: Int(mean.rounded()), count: values.count)
                }
                if let rate {
                    append(&projected, minute: minute, value: Int((rate * Double(minute)).rounded()))
                }
            }
            guard !actual.isEmpty else { continue }
            series.append(Series(metric: metric, actual: actual, previous: previous, projected: projected))
        }
        return series.isEmpty ? nil : Self(series: series, tierLabel: tier?.label)
    }
}
