import Foundation
import Observation

/// OP.GG's weak counters for the revealed opponent. Hover changes only re-filter the response.
@MainActor @Observable
package final class DraftCounters {
    private struct Key: Equatable {
        let gameID: Int?
        let enemy: Int
        let role: Role
        let version: String
    }

    package private(set) var opponent: String?
    package private(set) var estimated = false
    package private(set) var options: [CounterPick] = []
    @ObservationIgnored private var current: Key?
    @ObservationIgnored private var rows: [CounterPick] = []
    @ObservationIgnored private var excluded = Set<Int>()
    @ObservationIgnored private(set) var task: Task<Void, Never>?

    func reset() {
        guard current != nil else { return }
        task?.cancel()
        task = nil
        current = nil
        rows = []
        opponent = nil
        estimated = false
        options = []
    }

    func update(_ info: ChampSelectInfo, chosen: Int?, env: ChampSelectAdvisor.Env) {
        guard env.enabled, info.isDraft, !info.isARAM, info.step == .pick,
              let role = info.role, let catalog = env.catalog, let source = env.source else {
            reset()
            return
        }
        let explicit = chosen.flatMap { info.revealedEnemies.contains($0) ? $0 : nil } ?? info.enemyLaner
        let candidates = info.enemyPicks.compactMap { catalog.champion(key: $0) }
            .filter { LaneInference.preferences(for: $0).first == role }
        guard let id = explicit ?? (candidates.count == 1 ? candidates.first?.key : nil),
              info.revealedEnemies.contains(id), let enemy = catalog.champion(key: id) else {
            reset()
            return
        }
        let key = Key(gameID: info.gameID, enemy: id, role: role, version: catalog.version)
        excluded = info.unavailable.union(info.allies).union(info.revealedEnemies)
        if estimated != (explicit == nil) { estimated = explicit == nil }
        guard key != current else { refresh(catalog); return }
        task?.cancel()
        current = key
        opponent = enemy.name
        rows = []
        refresh(catalog)
        let sleep = env.sleep
        task = Task { [weak self] in
            do { try await sleep(.milliseconds(500)) } catch { return }
            let result = await ChampSelectAdvisor.retrying(sleep: sleep) {
                await source.advice(championID: enemy.id, role: role)
            }
            guard !Task.isCancelled, let self, self.current == key else { return }
            self.rows = result?.counters ?? []
            self.refresh(catalog)
        }
    }

    private func refresh(_ catalog: ChampionCatalog) {
        var seen = excluded
        let available: [CounterPick] = rows.compactMap { row in
            guard row.play >= DraftSample.fewGames, row.winRate > 0.5, row.winRate < 1,
                  seen.insert(row.championKey).inserted, let champ = catalog.champion(key: row.championKey) else { return nil }
            var pick = row
            pick.name = champ.name
            return pick
        }
        let best = Array(available.prefix(3))
        if options != best { options = best }
    }
}
