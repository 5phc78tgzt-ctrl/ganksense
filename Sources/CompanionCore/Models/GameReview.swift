import Foundation

public struct Scoreline: Codable, Equatable, Sendable {
    public let kills, deaths, assists, cs: Int
    public var goldEarned, ccSeconds, vision: Int?
    public var kda: String { "\(kills)/\(deaths)/\(assists)" }
}

public struct RankedResult: Codable, Equatable, Sendable {
    public let tier: String?
    public let division: String?
    public let points: Int?
    public let change: Int?
}

public struct ReviewTimeline: Codable, Equatable, Sendable {
    public struct Difference: Codable, Equatable, Sendable {
        public let seconds: Double
        public let gold, xp: Int
    }

    public struct Location: Codable, Equatable, Sendable {
        public let seconds: Double
        public let x, y: Int
    }

    /// Keep only differences and the player's own death positions. No participant IDs or movement trails.
    public var lane: [Difference] = []
    public var deaths: [Location] = []
}

extension GameRecord {
    public var csPerMinute: Double? {
        guard let score, durationSec > 0 else { return nil }
        return Double(score.cs) * 60 / durationSec
    }

    public var earlyDeaths: Int? {
        guard hasDeathLog else { return nil }
        return deaths.filter { $0.time < GamePatterns.earlyLimit }.count
    }

    public var hasDeathLog: Bool {
        guard let score else { return true }
        return score.deaths == deaths.count
    }

    public var canReview: Bool { !deaths.isEmpty || (!isVoid && (score != nil || paceMinutes?.isEmpty == false)) }
}

/// The local player's completed game. The numeric game ID stays in memory during the lookup.
public struct ClientResult: Sendable {
    let gameID: Int
    let championKey: Int
    let queue: Int?
    let role: Role?
    let win: Bool?
    let score: Scoreline?
}

public struct TimelineResult: Sendable {
    var timeline = ReviewTimeline()
    var score: Scoreline?
    var cs: [Int: Int] = [:]
}

public protocol PostGameSource: Sendable {
    func result(for record: GameRecord, championKey: Int) async -> ClientResult?
    func timeline(for game: ClientResult) async -> TimelineResult?
    func rankedResult(for game: ClientResult) async -> RankedResult?
}

public enum GameReview {
    /// Compare only with earlier, non-remake games. Include raw readings when the baseline is too small.
    public static func findings(for record: GameRecord, history: [GameRecord]) -> [String] {
        let previous = history.filter { $0.date < record.date && $0.id != record.id }
        var findings: [String] = []
        func add(_ label: String, _ reading: (GameRecord) -> Double?) {
            guard findings.count < 3, let value = reading(record) else { return }
            var line = label + " · " + String(format: "%g", (value * 10).rounded() / 10)
            if let baseline = PersonalPace.baseline(previous, champion: record.champion, role: record.role, value: reading) {
                line += " · Your \(baseline.scope) average \(String(format: "%.1f", baseline.average)) (\(baseline.count) games)"
            }
            findings.append(line)
        }
        add("CS at 10:00") { $0.checkpoints?[10].map { Double($0.cs) } }
        add("Deaths before 14:00") { $0.earlyDeaths.map(Double.init) }
        add("CS at 15:00") { $0.checkpoints?[15].map { Double($0.cs) } }
        add("CS per minute") { $0.csPerMinute }
        add("Assists") { $0.score.map { Double($0.assists) } }
        add("Kills") { $0.score.map { Double($0.kills) } }
        return findings
    }

    public static func nextGoal(records: [GameRecord], settings: Settings) -> Goal {
        let preset = GamePatterns.compute(records: records)?.suggestion?.preset ?? .csAt10
        let goal = Goal(preset: preset, target: settings.target(for: preset), minutes: settings.minutes(for: preset))
        guard let target = PersonalPace.target(goal: goal, records: records)?.target,
              preset == .csAt10, target <= 120 else { return goal }
        return Goal(preset: preset, target: target, minutes: goal.minutes)
    }
}
