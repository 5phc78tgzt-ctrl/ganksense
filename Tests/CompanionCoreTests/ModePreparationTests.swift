import Testing
@testable import CompanionCore

private actor ModeSource: ClientSource, BaseBuildSource, ChampSelectAdviceSource {
    var selection: ChampSelectInfo
    var builds: [Bool] = []
    var ranked: [Role] = []
    var abyss = 0

    init(_ selection: ChampSelectInfo) { self.selection = selection }

    func phase() async throws -> GameflowPhase { .champSelect }
    func champSelect() async throws -> ChampSelectInfo? { selection }
    func recentMatches(count: Int) async throws -> [MatchSummary] { [] }
    func popularRole(championID: String) async -> Role? { .support }
    func baseBuild(championID: String, role: Role, aram: Bool) async -> BaseBuild? {
        builds.append(aram)
        return BaseBuild(champion: championID, role: role, starter: [1], core: [2], boots: nil,
                         situational: [], source: .opgg, patch: "16.21")
    }
    func augments(championKey: Int) async -> [AramAugment] { [] }
    func advice(championID: String, role: Role) async -> ChampionAdvice? {
        ranked.append(role)
        var advice = ChampionAdvice(runes: DraftFixtures.loadout.page)
        advice.spellIDs = [4, 14]
        return advice
    }
    func aramAdvice(championID: String) async -> ChampionAdvice? {
        abyss += 1
        return ChampionAdvice(runes: DraftFixtures.loadout.page,
                              counters: [CounterPick(championKey: 22, name: "Ashe", winRate: 0.6, play: 222)])
    }
    func matchupTip(championID: String, championName: String, opponentID: String, opponentName: String,
                    role: Role) async -> MatchupTip? {
        Issue.record("ARAM must never request lane tips")
        return nil
    }
}

@MainActor
@Suite struct ModePreparationTests {
    private func start(_ source: ModeSource) async throws -> Coordinator {
        let c = Coordinator(store: makeTempStore(), dataDragon: nil, makeClient: { source }, live: ControlledLive(),
                            buildSource: source, clock: FastClock())
        let (items, champions) = try #require(Coordinator.bundledCatalogs())
        await c.installCatalogs(items: items, champions: champions)
        c.leagueProcessChanged(clientRunning: true, gameRunning: false)
        for _ in 0..<1000 {
            if c.advisor.advice != nil && c.prefetchedBase != nil { break }
            try await Task.sleep(for: .milliseconds(2))
        }
        return c
    }

    @Test func aClickWithoutAClientConnectionLeavesTheSpellAttemptAvailable() async throws {
        let c = try await start(ModeSource(DraftFixtures.loadout.selection))
        defer { c.stop() }
        let page = DraftFixtures.loadout.page
        let first = try #require(c.loadoutForClick(page: page, matchup: false))
        // A failed connection means the first request never reached LCUClient.
        let retry = try #require(c.loadoutForClick(page: page, matchup: false))
        #expect(retry.spells == SpellPair(4, 14))
        #expect(retry.spellGuard.reserve(retry.selection.spells))
        #expect(!first.spellGuard.reserve(first.selection.spells))
    }

    @Test func benchUsesAbyssAdviceAndPrefetch() async throws {
        let raw = #"{"localPlayerCellId":3,"myTeam":[{"cellId":3,"championId":222}],"benchEnabled":true,"benchChampionIds":[22,22,0]}"#
        var info = try #require(LCUClient.decodeChampSelect(DraftFixtures.data(raw)))
        info.enemyLaner = 22
        let source = ModeSource(info)
        let c = try await start(source)
        defer { c.stop() }
        #expect(c.advisor.isARAM && c.advisor.banIdeas.isEmpty)
        #expect(c.benchRecords.map(\.name) == ["Ashe"])
        #expect(await source.abyss == 1)
        #expect(await source.ranked.isEmpty)
        #expect(await source.builds == [true])
    }

    @Test func blindOverrideSurvivesPolls() async throws {
        let source = ModeSource(.init(championKey: 222, role: nil))
        let c = try await start(source)
        defer { c.stop() }
        #expect(c.assumedRole == .support && !c.roleChosen)
        c.chooseBlindRole(.top)
        for _ in 0..<1000 {
            if c.advisor.advice != nil && c.prefetchedBase?.role == .top { break }
            try await Task.sleep(for: .milliseconds(2))
        }
        #expect(c.assumedRole == .top && c.roleChosen)
        #expect(await source.ranked == [.support, .top])
        #expect(await source.builds == [false, false])
    }

    @Test func swiftplayUsesOnlyLocalSlotsAndDistinctPages() {
        let raw = """
        {"gameConfig":{"queueId":490},"localMember":{"firstPositionPreference":"TOP","secondPositionPreference":"UTILITY",
        "playerSlots":[{"championId":103,"positionPreference":"MIDDLE"},{"championId":22}]},
        "members":[{"playerSlots":[{"championId":33}]}]}
        """
        let picks = LCUClient.decodeLobby(DraftFixtures.data(raw))
        #expect(picks.map(\.championKey) == [103, 22])
        #expect(picks.map(\.role) == [.mid, .support])
        let first = PerkPage(id: 1, name: "ganksense Swiftplay 1", isEditable: true, isDeletable: true)
        #expect(RunePageApplier.plan(pages: [first], ownedPageCount: 2, target: .first) == .update(id: 1))
        #expect(RunePageApplier.plan(pages: [first], ownedPageCount: 2, target: .second) == .create)
        #expect(LCUClient.decodeLobby(DraftFixtures.data(#"{"gameConfig":{"queueId":420}}"#)).isEmpty)
    }
}
