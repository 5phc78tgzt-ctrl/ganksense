import Foundation
import Observation

/// loading screen scout: both teams of the running game with solo/duo ranks, from the local client only. fetched
/// once per game when the client reports it in progress (one retry later if the first try came up short), never
/// per poll. champion pools come from op.gg only when a row is opened. everything lives in memory and is dropped
/// when the game ends: no riot id is ever written to disk or to a log.
@MainActor @Observable
public final class ScoutTracker {
    struct Env {
        var scout: ScoutSource?
        var pool: ChampionPoolSource?
        var poolEnabled: Bool
        var sleep: @Sendable (Duration) async throws -> Void
    }

    public private(set) var board: ScoutBoard?
    package private(set) var opening = ScoutOpening()

    package func dismissOpening() {
        if !opening.dismissed { opening.dismissed = true }
    }

    private(set) var roleSamples = [Role: TierPace]()
    /// ranks are still being looked up. once false, a player without a rank stays unknown for this game.
    public private(set) var loadingRanks = false
    /// champion pools of the rows opened this game, by player id.
    public private(set) var pools: [String: ScoutPool] = [:]

    static let retryDelay: Duration = .seconds(15)

    @ObservationIgnored private var started = false
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var poolTasks: [String: Task<Void, Never>] = [:]

    public init() {}

    /// one client poll. only the first in-progress poll of a game does any work.
    func phase(_ p: GameflowPhase, env: Env) {
        switch p {
        case .inProgress: begin(env)
        case .gameStart, .reconnect, .unknown: break
        default: reset()
        }
    }

    /// the game ended: drop the data but keep the once-per-game latch (the client may still report in progress).
    func clearData() {
        task?.cancel(); task = nil
        if loadingRanks { loadingRanks = false }
        clearPools()
        if board != nil { board = nil }
        if opening.dismissed { opening = ScoutOpening() }
        roleSamples = [:]
    }

    func clearPools() {
        for t in poolTasks.values { t.cancel() }
        poolTasks = [:]
        if !pools.isEmpty { pools = [:] }
    }

    /// a new game may scout again.
    func reset() {
        clearData()
        started = false
    }

    /// fixed preview data (debug popover preview).
    public func showPreview(_ board: ScoutBoard, pools: [String: ScoutPool] = [:]) {
        started = true
        self.board = board
        self.pools = pools
    }

    private func begin(_ env: Env) {
        guard !started, let source = env.scout else { return }
        started = true
        loadingRanks = true
        let sleep = env.sleep
        task = Task { [weak self] in
            var histories: [String: [MatchSummary]]?
            for attempt in 0..<2 {
                guard !Task.isCancelled, let self else { return }
                if attempt > 0 {
                    // A missing roster needs a quick retry within the loading screen.
                    let delay: Duration = self.board == nil ? .seconds(2) : Self.retryDelay
                    do { try await sleep(delay) } catch { return }
                }
                guard !Task.isCancelled else { return }
                let complete = await self.attempt(source)
                guard !Task.isCancelled else { return }
                if complete || attempt == 1 { self.loadingRanks = false }
                guard let current = self.board else { continue }
                // Do not wait for a missing player's rank before showing everyone's streaks.
                // Keep one set of samples for this task only, including a possible rank retry.
                if histories == nil {
                    histories = await Self.recentGames(source, ids: Set(current.players.compactMap(\.puuid)))
                }
                guard !Task.isCancelled, let histories else { return }
                self.roleSamples = TierPace.samples(board: current, histories: histories)
                let flagged = ScoutFlags.compute(board: current, histories: histories)
                if flagged != current { self.board = flagged }
                if complete { break }
            }
        }
    }

    private static func recentGames(_ source: ScoutSource, ids: Set<String>) async -> [String: [MatchSummary]] {
        var histories: [String: [MatchSummary]] = [:]
        await withTaskGroup(of: (String, [MatchSummary]?).self) { group in
            for puuid in ids { group.addTask { (puuid, await source.scoutHistory(puuid: puuid)) } }
            for await (puuid, games) in group { if let games { histories[puuid] = games } }
        }
        return histories
    }

    /// true when the board is complete: a roster, and a rank for every player the client gave an id for.
    private func attempt(_ source: ScoutSource) async -> Bool {
        var current = board
        if current == nil {
            guard let roster = await source.scoutRoster(), !Task.isCancelled else { return false }
            current = ScoutBoard(teams: roster.teams, region: roster.region)
            // A single slow rank endpoint must not hide both teams during loading.
            board = current
        }
        guard var next = current else { return false }
        let missing = Set(next.players.filter { $0.rank == nil }.compactMap(\.puuid))
        await withTaskGroup(of: (String, ScoutRank?).self) { group in
            for puuid in missing { group.addTask { (puuid, await source.scoutRank(puuid: puuid)) } }
            for await (puuid, rank) in group {
                guard !Task.isCancelled, let rank else { continue }
                for t in next.teams.indices {
                    for p in next.teams[t].players.indices where next.teams[t].players[p].puuid == puuid {
                        next.teams[t].players[p].rank = rank
                    }
                }
                if board != next { board = next }
            }
        }
        guard !Task.isCancelled else { return false }
        return next.players.allSatisfy { $0.puuid == nil || $0.rank != nil }
    }

    /// loads one player's champion pool from op.gg (a row was opened). cached for the game; a failed lookup can
    /// be retried by opening the row again.
    func loadPool(playerID: String, env: Env) {
        guard env.poolEnabled, let source = env.pool, let board,
              let player = board.players.first(where: { $0.id == playerID }),
              pools[playerID] == nil || pools[playerID] == .unavailable, poolTasks[playerID] == nil else { return }
        guard player.canLookUpPool, let region = board.region, !region.isEmpty else {
            pools[playerID] = .unavailable
            return
        }
        pools[playerID] = .loading
        let name = player.gameName, tag = player.tagLine
        poolTasks[playerID] = Task { [weak self] in
            guard !Task.isCancelled else { return }
            let pool = await source.championPool(gameName: name, tagLine: tag, region: region)
            guard !Task.isCancelled, let self else { return }
            self.poolTasks[playerID] = nil
            self.pools[playerID] = pool.map(ScoutPool.loaded) ?? .unavailable
        }
    }
}
