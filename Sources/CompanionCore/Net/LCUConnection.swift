import Foundation

/// the production client source: discovers league client credentials lazily, off the main actor, and caches
/// the connection until a request fails or the client quits (reset()).
///
/// coordinator calls makeclient on the main actor every client tick while it has no client, so handing it
/// this one shared actor keeps that call allocation-free; the expensive part (credential discovery, which
/// runs /bin/ps) runs here, at most once per discovery interval.
package actor LCUConnection: ClientSource, ClientEvents, LobbySource, CurrentRunesSource, RunePageWriter, ScoutSource, MatchmakingSource {
    struct NotConnected: Error {}

    static let discoveryInterval: Duration = .seconds(4)

    private let discover: @Sendable () async -> LCUClient?

    package init(discover: @escaping @Sendable () async -> LCUClient?) {
        self.discover = discover
    }

    private var client: LCUClient?
    private var lastDiscovery: ContinuousClock.Instant?

    package func reset() {
        client?.invalidate()
        client = nil
        lastDiscovery = nil
    }

    package func events() async throws -> AsyncStream<ClientEvent> {
        try await connected().events()
    }

    package func phase() async throws -> GameflowPhase {
        try await forward { try await $0.phase() }
    }

    package func champSelect() async throws -> ChampSelectInfo? {
        try await forward { try await $0.champSelect() }
    }

    package func recentMatches(count: Int) async throws -> [MatchSummary] {
        try await forward { try await $0.recentMatches(count: count) }
    }

    package func currentRunes() async -> CurrentRunes? {
        guard let c = try? await connected() else { return nil }
        return await c.currentRunes()
    }

    package func swiftplayPicks() async -> [LobbyPick] {
        guard let c = try? await connected() else { return [] }
        return await c.swiftplayPicks()
    }

    package func prepareLobbyRunes(_ page: RunePage, for pick: LobbyPick) async -> RuneApplyOutcome {
        guard let c = try? await connected() else { return .failed }
        return await c.prepareLobbyRunes(page, for: pick)
    }

    package func applyItems(_ request: ItemSetRequest) async -> LoadoutResult.Outcome? {
        guard let c = try? await connected() else { return nil }
        return await c.applyItems(request)
    }

    package func applyLoadout(_ request: Loadout) async -> LoadoutResult? {
        guard let c = try? await connected() else { return nil }
        return await c.applyLoadout(request)
    }

    package func applyRunePage(_ page: RunePage) async -> RuneApplyOutcome {
        guard let c = try? await connected() else { return .failed }
        return await c.applyRunePage(page)
    }

    package func scoutRoster() async -> ScoutRoster? {
        guard let c = try? await connected() else { return nil }
        return await c.scoutRoster()
    }

    package func scoutRank(puuid: String) async -> ScoutRank? {
        guard let c = try? await connected() else { return nil }
        return await c.scoutRank(puuid: puuid)
    }

    package func queueSearch() async -> QueueSearch? {
        guard let c = try? await connected() else { return nil }
        return await c.queueSearch()
    }

    package func acceptReadyCheck() async -> Bool {
        guard let c = try? await connected() else { return false }
        return await c.acceptReadyCheck()
    }

    package func scoutHistory(puuid: String) async -> [MatchSummary]? {
        guard let c = try? await connected() else { return nil }
        return await c.scoutHistory(puuid: puuid)
    }

    private func forward<T: Sendable>(_ op: (LCUClient) async throws -> T) async throws -> T {
        let c = try await connected()
        do {
            return try await op(c)
        } catch {
            if client === c, ClientRecovery.discard(error) { reset() }
            throw error
        }
    }

    private func connected() async throws -> LCUClient {
        if let client { return client }
        let now = ContinuousClock.now
        if let last = lastDiscovery, now - last < Self.discoveryInterval { throw NotConnected() }
        lastDiscovery = now
        guard let c = await discover() else { throw NotConnected() }
        guard !Task.isCancelled, lastDiscovery == now else { c.invalidate(); throw NotConnected() }
        client = c
        return c
    }
}

extension LCUConnection: PostGameSource {
    package func result(for record: GameRecord, championKey: Int) async -> ClientResult? {
        guard let c = try? await connected() else { return nil }
        return await c.result(for: record, championKey: championKey)
    }

    package func timeline(for game: ClientResult) async -> TimelineResult? {
        guard let c = try? await connected() else { return nil }
        return await c.timeline(for: game)
    }

    package func rankedResult(for game: ClientResult) async -> RankedResult? {
        guard let c = try? await connected() else { return nil }
        return await c.rankedResult(for: game)
    }
}

extension LCUConnection: HistorySource {
    package func historyPage(offset: Int, catalog: ChampionCatalog) async -> HistoryPage? {
        guard let c = try? await connected() else { return nil }
        return await c.historyPage(offset: offset, catalog: catalog)
    }
}

extension LCUConnection: TFTSource {
    package func gameSession() async -> TFTSession? {
        try? await forward { await $0.gameSession() }
    }

    package func tftResult() async -> TFTResult? {
        try? await forward { await $0.tftResult() }
    }
}

extension LCUConnection: PaceSource {
    package func nextTierPace(role: Role, queue: Int, tier: String?) async -> TierPace? {
        guard let c = try? await connected() else { return nil }
        return await c.nextTierPace(role: role, queue: queue, tier: tier)
    }
}

extension LCUConnection {
    func language() async -> String? {
        guard let client = try? await connected(),
              let data = await client.reviewData("/riotclient/region-locale") else { return nil }
        return LCUClient.object(data)?["locale"] as? String
    }
}
