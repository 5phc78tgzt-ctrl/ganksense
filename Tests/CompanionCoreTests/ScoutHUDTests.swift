import Foundation
import Testing
@testable import CompanionCore

@Test func junglePinSurvivesCrowdedLaneAndExplicitMomentChoices() {
    let order: [OverlayModule] = [.vision, .nextBuy, .shopping, .goal, .jungler]
    for moment in [OverlayMoment.alive, .start] {
        let cards = moment.cards(preset: .standard, ordered: order, pins: [.vision, .nextBuy, .jungler],
                                 available: Set(order), custom: [:], alert: false)
        #expect(cards.contains(.jungler))
        // Explicit additional lane cards participate in per-edge fitting.
        #expect(Set(cards) == [.vision, .nextBuy, .jungler])
    }
    let shop = OverlayMoment.shop.cards(preset: .standard, ordered: order, pins: [],
                                       available: Set(order), custom: ["shop.jungler": true], alert: false)
    #expect(shop == [.nextBuy, .jungler])
    let tab = OverlayMoment.tab.cards(preset: .standard, ordered: order, pins: [],
                                     available: Set(order), custom: ["tab.jungler": false], alert: false)
    #expect(!tab.contains(.jungler))
}

@Test func reenableJungleFromPinAfterDisablingSource() {
    var settings = Settings(showJunglerLine: false)
    settings.togglePin(.jungler)
    #expect(settings.showJunglerLine && settings.persistentCards.contains(.jungler))
}

@Test func missingResultsDoNotCreatePerfectOrZeroRates() throws {
    let winsOnly = try #require(soloRank(#"{"queues":[{"queueType":"RANKED_SOLO_5x5","tier":"GOLD","wins":55}]}"#))
    let lossesOnly = try #require(soloRank(#"{"queues":[{"queueType":"RANKED_SOLO_5x5","tier":"GOLD","losses":23}]}"#))
    #expect(winsOnly.winRatePercent == nil)
    #expect(lossesOnly.winRatePercent == nil)
    #expect(winsOnly.isRanked && lossesOnly.isRanked)
}

private actor WaitingScout: ScoutSource {
    var requested = false
    private var gate: CheckedContinuation<Void, Never>?
    func scoutRoster() async -> ScoutRoster? {
        .init(teams: [.init(title: "Blue team", players: [
            .init(id: "one", championKey: 103, gameName: "Mid", tagLine: "EUW", puuid: "one")
        ])])
    }
    func scoutRank(puuid: String) async -> ScoutRank? {
        requested = true
        await withCheckedContinuation { gate = $0 }
        return .init(tier: "GOLD", wins: 14, losses: 6)
    }
    func release() { gate?.resume(); gate = nil }
}

@MainActor @Test func rosterAppearsBeforeRanksAndAnOldResponseCannotReplaceANewGame() async throws {
    let source = WaitingScout(), scout = ScoutTracker()
    scout.phase(.inProgress, env: .init(scout: source, pool: nil, poolEnabled: false, sleep: { _ in }))
    for _ in 0..<1000 {
        if await source.requested { break }
        try await Task.sleep(for: .milliseconds(1))
    }
    #expect(await source.requested)
    #expect(scout.board?.players.first?.championKey == 103)
    #expect(scout.loadingRanks)
    scout.reset()
    let fresh = ScoutBoard(teams: [.init(title: "New team", players: [])])
    scout.showPreview(fresh)
    await source.release()
    try await Task.sleep(for: .milliseconds(10))
    #expect(scout.board == fresh)
}

@Test func tabRetainsJungleWhenTimersAndItemsWouldCrowdItOut() {
    let rails = OverlayRails(cards: [.timers, .nextBuy, .jungler], placements: [:], anchor: .rightUpper,
                             visible: CGRect(x: 0, y: 0, width: 1280, height: 720), requestedScale: 1,
                             width: 260, padding: 12, scoreboard: true, timer: false,
                             heights: [.timers: 244, .nextBuy: 64, .jungler: 64], readable: true)
    #expect(rails.main.cards == [.timers, .jungler])
}

@Test func scoutClosesOnInteractionOrAfterOpeningAndNeverReturnsMidMatch() {
    let scout = ScoutOpening()
    #expect(scout.visible(phase: .inGame, running: false, time: nil))
    #expect(scout.visible(phase: .client(.inProgress), running: false, time: 0))
    #expect(scout.visible(phase: .inGame, running: true, time: 1))
    #expect(scout.visible(phase: .inGame, running: true, time: 11.9))
    #expect(!scout.visible(phase: .inGame, running: true, time: 12))
    #expect(!scout.visible(phase: .postGame, running: false, time: nil))
    #expect(!scout.visible(phase: .inGame, running: true, time: nil))
    #expect(!scout.visible(phase: .inGame, running: true, time: 600))
    #expect(!ScoutOpening(dismissed: true).visible(phase: .inGame, running: true, time: 3))
}

@Test func scoreboardMatchesTaggedPlayersAndRejectsAmbiguousOrConflictingIdentities() {
    let player = Player(championName: "Ahri", team: .order, riotIdGameName: "Same", riotIdTagLine: "EUW")
    let other = Player(championName: "Lux", team: .chaos, riotId: "Same#NA1")
    let scout = ScoutPlayer(id: "one", championKey: 103, gameName: "same", tagLine: "euw",
                            rank: .init(tier: "GOLD", wins: 22, losses: 18),
                            flags: [.newOnChampion, .streak(won: false, count: 4)])
    func form(_ live: Player, _ entries: [ScoutPlayer]) -> ScoutForm? {
        let board = ScoutBoard(teams: [.init(title: "Players", players: entries)])
        return ScoutLookup([other, player], board: board).form(for: live, championKey: 103)
    }
    let result = form(player, [scout])
    #expect(result?.percent == 55 && result?.games == 40)
    #expect(result?.streak == .streak(won: false, count: 4))
    #expect(form(other, [scout]) == nil)
    #expect(form(player, [scout, scout]) == nil)
    var changed = scout
    changed.tagLine = ""
    #expect(form(player, [changed]) == nil)
    changed = scout
    changed.championKey = 22
    #expect(form(player, [changed]) == nil)
    changed = scout
    changed.rank = .unranked
    changed.flags = [.streak(won: true, count: 3)]
    #expect(form(player, [changed])?.percent == nil)
    #expect(form(player, [changed])?.streak == .streak(won: true, count: 3))
    changed.flags = []
    #expect(form(player, [changed]) == nil)
}

@Test func jungleSourceAndMomentControlsAgreeAfterAPreferenceChange() {
    var s = Settings()
    s.jungleLineEnabled = false
    #expect(!s.isSelected(.jungler, for: .alive) && !s.isSelected(.jungler, for: .tab))
    s.select(.jungler, for: .tab, enabled: true)
    #expect(s.showJunglerLine && s.isSelected(.jungler, for: .tab))
    s.select(.jungler, for: .alive, enabled: false)
    #expect(s.isSelected(.jungler, for: .tab) && !s.isSelected(.jungler, for: .alive))
    s.jungleLineEnabled = true
    #expect(s.isSelected(.jungler, for: .alive))
    #expect(!s.isSelected(.jungler, for: .dead) && !s.isSelected(.jungler, for: .shop))
}

private struct PartialStats: ScoutSource {
    func scoutRoster() async -> ScoutRoster? {
        .init(teams: [.init(title: "Blue team", players: [
            .init(id: "one", championKey: 103, gameName: "Mid", tagLine: "EUW", puuid: "one"),
            .init(id: "two", championKey: 22, gameName: "Bot", tagLine: "EUW", puuid: "two")
        ])])
    }
    func scoutRank(puuid: String) async -> ScoutRank? {
        puuid == "one" ? .init(tier: "GOLD", wins: 14, losses: 6) : nil
    }
    func scoutHistory(puuid: String) async -> [MatchSummary]? {
        puuid == "one" ? (1...3).map { scoutGame($0, champ: 103, win: true) } : nil
    }
}

@MainActor @Test func streakAppearsWhileAnotherPlayersRankIsAwaitingRetry() async throws {
    let scout = ScoutTracker()
    defer { scout.reset() }
    scout.phase(.inProgress, env: .init(scout: PartialStats(), pool: nil, poolEnabled: false,
                                        sleep: { _ in try await Task.sleep(for: .seconds(60)) }))
    for _ in 0..<500 where scout.board?.players.first?.flags.isEmpty != false {
        try await Task.sleep(for: .milliseconds(2))
    }
    #expect(scout.board?.players.first?.flags.contains(.streak(won: true, count: 3)) == true)
    #expect(scout.loadingRanks)
    scout.dismissOpening()
    #expect(scout.opening.dismissed)
    scout.reset()
    #expect(!scout.opening.dismissed && scout.board == nil)
}

@Test func emptyLegacyNamesDoNotMaskASplitRiotIDOnTheScoreboard() throws {
    let roster = try #require(scoutRoster("""
    {"gameData":{"teamOne":[{"gameName":" ","tagLine":"","riotIdGameName":"River",
    "riotIdTagLine":"EUW","championId":103,"puuid":"one"}]}}
    """))
    #expect(roster.teams.first?.players.first?.riotId == "River#EUW")
}
