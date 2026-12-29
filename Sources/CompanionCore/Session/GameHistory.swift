import Foundation

public struct HistoryFilter: Sendable {
    public var queue: Int?
    public var champion: String?
    public var role: Role?

    public init(queue: Int? = nil, champion: String? = nil, role: Role? = nil) {
        self.queue = queue
        self.champion = champion
        self.role = role
    }

    public func apply(to records: [GameRecord]) -> [GameRecord] {
        records.filter {
            (queue == nil || $0.queueID == queue) && (champion == nil || $0.champion == champion)
                && (role == nil || $0.role == role)
        }
    }
}

public struct ChampionHistory: Identifiable, Sendable {
    public var id: String
    public let games: Int
    public let results: String
    public let csPerMinute: Double?
    public let csGames: Int
    public let deathsPerGame: Double

    public static func summarize(_ records: [GameRecord]) -> [Self] {
        let groups = Dictionary(grouping: records.filter { !$0.isVoid }, by: \.champion)
        return groups.map { champion, games in
            let cs = games.compactMap(\.csPerMinute)
            let deaths = games.reduce(0) { $0 + ($1.score?.deaths ?? $1.deaths.count) }
            return Self(id: champion, games: games.count, results: wins(in: games),
                        csPerMinute: cs.isEmpty ? nil : cs.reduce(0, +) / Double(cs.count),
                        csGames: cs.count, deathsPerGame: Double(deaths) / Double(games.count))
        }.sorted { ($0.games, $1.id) > ($1.games, $0.id) }
    }

    /// Unknown outcomes never count as losses.
    public static func wins(in games: [GameRecord]) -> String {
        let known = games.filter { !$0.isVoid }.compactMap(\.win)
        guard !known.isEmpty else { return "—" }
        let wins = known.filter { $0 }.count
        if known.count < 10 { return "\(wins) of \(known.count)" }
        return "\(Int((100 * Double(wins) / Double(known.count)).rounded()))%"
    }
}

public struct HistoryPage: Sendable {
    let records: [GameRecord]
    let count: Int

    /// Client game creation includes loading time. Match the live start within a small window,
    /// retaining the richer local goal and event log rather than adding a second, partial record.
    func additions(to existing: [GameRecord]) -> [GameRecord] {
        var new: [GameRecord] = []
        for record in records {
            func matches(_ other: GameRecord) -> Bool {
                other.id == record.id || (other.champion.caseInsensitiveCompare(record.champion) == .orderedSame
                    && abs(other.date.timeIntervalSince(record.date)) < 180)
            }
            if !existing.contains(where: matches) && !new.contains(where: matches) { new.append(record) }
        }
        return new
    }
}

public protocol HistorySource: Sendable {
    func historyPage(offset: Int, catalog: ChampionCatalog) async -> HistoryPage?
}

extension GameRecord {
    public var queueName: String {
        switch queueID {
        case 400: "Draft"
        case 420: "Ranked Solo/Duo"
        case 430: "Blind"
        case 440: "Ranked Flex"
        case 490: "Quickplay"
        case 700: "Clash"
        case nil: "Unknown queue"
        case .some(let id): "Queue \(id)"
        }
    }
}
