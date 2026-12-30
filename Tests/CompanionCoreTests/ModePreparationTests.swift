import Testing
@testable import CompanionCore

private actor ModeSource: ClientSource, BaseBuildSource, ChampSelectAdviceSource {
    var selection: ChampSelectInfo
    var builds: [Bool] = []
    var ranked: [Role] = []
    var abyss = 0

    let matchupOnly: Bool

    init(_ selection: ChampSelectInfo, matchupOnly: Bool = false) {
        self.selection = selection
        self.matchupOnly = matchupOnly
    }

    func phase() async throws -> GameflowPhase { .champSelect }
    func champSelect() async throws -> ChampSelectInfo? { selection }
    func recentMatches(count: Int) async throws -> [MatchSummary] { [] }
    func popularRole(championID: String) async -> Role? { .support }
    func baseBuild(championID: String, role: Role, aram: Bool) async -> BaseBuild? {
        builds.append(aram)
        // Simulate the shared ARAM file first cached in champion select, before the live role is known.
        return BaseBuild(champion: championID, role: aram ? .mid : role, starter: [1], core: [2], boots: nil,
                         situational: [], source: .opgg, patch: "16.21")
    }
    func augments(championKey: Int) async -> [AramAugment] { [] }
    func advice(championID: String, role: Role) async -> ChampionAdvice? {
        ranked.append(role)
        if matchupOnly { return nil }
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
        if matchupOnly {
            return MatchupTip(verdict: .even, opponent: opponentName, tip: nil,
                              runes: DraftFixtures.loadout.page, coreItemIDs: [3031])
        }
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
            if (c.advisor.advice != nil || c.advisor.matchup != nil) && c.prefetchedBase != nil { break }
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

    @Test func missingOrStaleProviderCoreStillProvidesTheDisplayedSet() async throws {
        let c = try await start(ModeSource(DraftFixtures.loadout.selection))
        defer { c.stop() }
        let build = try #require(c.draftBuild(matchup: false))
        #expect(build.source == .template && !build.core.isEmpty)
        let request = try #require(c.loadoutForClick(page: DraftFixtures.loadout.page, matchup: false))
        #expect(request.items?.blocks.first(where: { $0.title == "Core" })?.ids == build.core)
        var settings = c.settings
        settings.useOPGG = false
        c.updateSettings(settings)
        let only = try #require(c.itemsForClick(matchup: false))
        #expect(only.plan.blocks.first(where: { $0.title == "Core" })?.ids == build.core)
        #expect(c.loadoutForClick(page: DraftFixtures.loadout.page, matchup: false) == nil)
    }

    @Test func matchupPageWorksWithoutStandardAdviceOrSpellRecommendation() async throws {
        var info = DraftFixtures.loadout.selection
        info.enemyLaner = 22
        let c = try await start(ModeSource(info, matchupOnly: true))
        defer { c.stop() }
        #expect(c.advisor.advice == nil)
        let choice = DraftRuneChoice(standard: c.advisor.advice?.runes, matchup: c.advisor.matchup?.runes,
                                     preferMatchup: false)
        let page = try #require(choice.page)
        #expect(choice.usesMatchup && !choice.canSwitch)
        let request = try #require(c.loadoutForClick(page: page, matchup: choice.usesMatchup))
        #expect(request.spells == nil && request.page == page)
        #expect(request.items?.blocks.first(where: { $0.title == "Core" })?.ids == [3031])
        #expect(c.loadoutForClick(page: page, matchup: false) == nil)
        var other = page
        other.primaryIDs[0] = 8124
        #expect(c.loadoutForClick(page: other, matchup: true) == nil)
        let normal = DraftRuneChoice(standard: other, matchup: page, preferMatchup: false)
        #expect(normal.canSwitch && !normal.usesMatchup && normal.page == other)
        let same = DraftRuneChoice(standard: page, matchup: page, preferMatchup: true)
        #expect(!same.canSwitch && !same.usesMatchup && same.page == page)
    }

    @Test(arguments: [false, true])
    func aramCacheUsesTheLiveRole(withPrefetch: Bool) async throws {
        var info = ChampSelectInfo(championKey: 222, role: nil)
        info.mapID = 12
        let source = ModeSource(info)
        let live = ControlledLive()
        let c = Coordinator(store: makeTempStore(), dataDragon: nil, makeClient: { source }, live: live,
                            buildSource: source, clock: FastClock())
        defer { c.stop() }
        let (items, champions) = try #require(Coordinator.bundledCatalogs())
        await c.installCatalogs(items: items, champions: champions)
        if withPrefetch {
            c.leagueProcessChanged(clientRunning: true, gameRunning: false)
            for _ in 0..<1000 where c.prefetchedBase == nil { try await Task.sleep(for: .milliseconds(2)) }
            let cached = try #require(c.prefetchedBase)
            #expect(cached.role == .mid)
            #expect(cached.forLiveRole(.adc, aram: false) == nil)
        }
        var aram = try midgame(time: 900)
        aram.gameData?.mapNumber = 12
        live.set(.snap(aram))
        c.leagueProcessChanged(clientRunning: false, gameRunning: true)
        for _ in 0..<1000 {
            if c.baseBuild?.source == .opgg && live.calls >= 3 { break }
            try await Task.sleep(for: .milliseconds(2))
        }
        #expect(c.baseBuild?.source == .opgg && c.baseBuild?.role == .adc)
        #expect(await source.builds == [true])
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

extension ModePreparationTests {
    @Test func activityFollowsDraftAndRoleChangesWithoutRepeatingEveryPoll() async throws {
        var info = ChampSelectInfo(championKey: 222, role: nil)
        info.step = .pick
        info.gameID = 123456789
        let source = ModeSource(info)
        let activity = ProviderActivity()
        let c = Coordinator(store: makeTempStore(), dataDragon: nil, makeClient: { source }, live: ControlledLive(),
                            buildSource: source, clock: FastClock(), providerActivity: activity)
        defer { c.stop() }
        let (items, champions) = try #require(Coordinator.bundledCatalogs())
        await c.installCatalogs(items: items, champions: champions)
        c.leagueProcessChanged(clientRunning: true, gameRunning: false)
        for _ in 0..<1000 where c.assumedRole == nil { try await Task.sleep(for: .milliseconds(2)) }
        #expect(activity.report.contains("estimating role"))
        #expect(activity.report.contains("Pick · hover · SUPPORT estimated"))
        c.chooseBlindRole(.top)
        for _ in 0..<10 { activity.observe(c) }
        #expect(activity.entries.filter { $0.message.contains("TOP chosen") }.count == 1)
        #expect(!activity.report.contains("123456789"))
        let probe = activity.begin(.test)
        activity.finish(probe, resource: .test, status: 200, result: .usable)
        activity.hit(.items(.top), fallback: false, result: .usable)
        #expect(activity.matchSummary?.contains("0 requests · 1 cache hit") == true)
        var settings = c.settings
        settings.useOPGG = false
        c.updateSettings(settings)
        #expect(activity.entries.last?.message == "OP.GG disabled")
    }
}
