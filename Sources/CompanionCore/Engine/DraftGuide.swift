import Foundation

public enum DraftStep: Sendable, Equatable {
    case ban, pick, finish

    struct Action: Decodable {
        let type: String?
        let actorCellId: Int?
        let championId: Int?
        let completed: Bool?
        let isInProgress: Bool?
    }

    /// Filter the whole list before limiting the number shown so teammate hovers never displace valid options.
    public static func bans(_ counters: [CounterPick], info: ChampSelectInfo) -> [CounterPick] {
        guard info.isDraft else { return [] }
        var excluded = info.unavailable.union(info.allies)
        if let mine = info.championKey { excluded.insert(mine) }
        return Array(counters.filter { excluded.insert($0.championKey).inserted }.prefix(3))
    }

    /// The timer can cover both bans and picks. Prefer the active action, then the earliest unfinished turn.
    static func resolve(phase: String?, actions: [[Action]], cell: Int, picked: Bool) -> DraftStep {
        let phase = phase?.uppercased()
        if phase == "FINALIZATION" || phase == "GAME_START" { return .finish }
        let turns = actions.joined().filter { action in
            ["pick", "ban"].contains(action.type?.lowercased() ?? "")
        }
        let pending = turns.filter { $0.completed != true }
        let active = pending.first { $0.isInProgress == true } ?? pending.first
        if active?.type?.lowercased() == "ban" || phase == "BAN" { return .ban }
        if picked && turns.contains(where: {
            $0.type?.lowercased() == "pick" && $0.actorCellId == cell && $0.completed == true
        }) { return .finish }
        if active != nil || phase == "PLANNING" || phase == "PICK" { return .pick }
        return picked ? .finish : .pick
    }
}

public struct PickIdea: Sendable, Equatable, Identifiable {
    public let id: Int
    public let name: String
    public let record: PersonalRecord
    public let damage: String
    public let reason: String

    public static func pool(_ records: [GameRecord], info: ChampSelectInfo, catalog: ChampionCatalog,
                            opponent: String?) -> [PickIdea] {
        let excluded = info.unavailable.union(info.allies)
        var games: [Int: [GameRecord]] = [:]
        for record in records where !record.isVoid && record.win != nil {
            guard let champion = catalog.champion(id: record.champion) ?? catalog.champion(displayName: record.champion),
                  !excluded.contains(champion.key) else { continue }
            games[champion.key, default: []].append(record)
        }
        // Prefer familiar picks for the assigned lane. The selection stays entirely local.
        let allies = info.allies.compactMap { catalog.champion(key: $0) }
        let candidates = games.compactMap { key, history -> (idea: PickIdea, lane: Int)? in
            guard let champion = catalog.champion(key: key) else { return nil }
            let lane = history.filter { $0.role != nil && $0.role == info.role }.count
            let tally = PersonalRecord.compute(records: history, championID: champion.id, opponent: opponent)
            let team = allies + [champion]
            let magic = team.filter(\.dealsMostlyMagic).count
            let damage: String
            if allies.isEmpty {
                damage = champion.dealsMostlyMagic ? "Adds magic damage" : "Adds physical damage"
            } else {
                damage = magic == team.count ? "All magic so far" : magic == 0 ? "All physical so far" : "Mixed damage"
            }
            let reason = lane > 0 ? "Played in role" : "Played before"
            return (PickIdea(id: key, name: champion.name, record: tally, damage: damage, reason: reason), lane)
        }
        return candidates.sorted { lhs, rhs in
            if lhs.lane != rhs.lane { return lhs.lane > rhs.lane }
            if lhs.idea.record.champion.games != rhs.idea.record.champion.games {
                return lhs.idea.record.champion.games > rhs.idea.record.champion.games
            }
            return lhs.idea.id < rhs.idea.id
        }.prefix(5).map(\.idea)
    }
}

public protocol CurrentRunesSource: Sendable {
    func currentRunes() async -> CurrentRunes?
}

extension LCUClient: CurrentRunesSource {}

public enum DraftSample {
    public static let fewGames = 150
    public static let fewPersonalGames = 5

    public static func rate(_ rate: Double, games: Int, patch: String?) -> String {
        let verdict = games < fewGames ? "few games" : String(format: "%.1f%%", rate * 100)
        return "\(verdict) · \(games.formatted()) games · OP.GG \(patch ?? "patch unknown")"
    }

    public static func personal(_ record: PersonalRecord.Tally) -> String {
        let result = "\(record.wins)W \(record.games - record.wins)L"
        let summary = record.games < fewPersonalGames ? "\(result) · few games" : "\(record.winRate)% · \(record.games) games"
        return summary + " · local · all patches"
    }
}
