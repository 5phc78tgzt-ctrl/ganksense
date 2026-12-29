import Testing
import Synchronization
@testable import CompanionCore

// no foundation import here: see coordinatortestsupport.swift.

/// polls `condition` every 1 ms of real time, up to the timeout.
@MainActor
private func eventually(_ timeoutMs: Int = 3000, _ condition: () -> Bool) async -> Bool {
    for _ in 0..<timeoutMs {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(1))
    }
    return condition()
}

@MainActor
private func realSleep(ms: Int) async {
    try? await Task.sleep(for: .milliseconds(ms))
}

@MainActor
@Suite struct CoordinatorTests {
    @Test func endOfGameCreatesRecordWithDeaths() async throws {
        let store = makeTempStore()
        let c = Coordinator.demo(store: store, clock: FastClock())
        var nudges: [String] = []
        c.onTiltNudge = { nudges.append($0) }
        c.start()
        c.leagueProcessChanged(clientRunning: true, gameRunning: true)
        #expect(await eventually { c.records.count == 1 })
        // the review waits for the game process to exit, so it never floats over the game
        #expect(c.pendingReview == nil)
        c.leagueProcessChanged(clientRunning: true, gameRunning: false)
        let r = try #require(c.pendingReview)
        #expect(r.champion == "Jinx")
        #expect(r.role == .adc)
        #expect(r.deaths.map(\.killer) == ["Zed", "Draven"])
        #expect(r.deaths.last?.assisters == ["Soraka"])
        #expect(r.win == false)
        #expect(!r.isVoid)
        #expect(r.durationSec == 900)
        #expect(r.goalResult?.state == .achieved)
        #expect(c.records.count == 1)
        #expect(c.goalStreak == 1)
        #expect(c.lastSession?.losses == 1)
        #expect(c.snapshot == nil && c.suggestion == nil)
        // back to the lobby after the end-of-game screen, without a second record
        #expect(await eventually { c.phase == .client(.lobby) })
        #expect(c.records.count == 1)
        // demo history now has 3 losses in a row, so one tilt nudge
        #expect(await eventually { c.tilt?.reason == .lossStreak(3) })
        #expect(nudges.count == 1)

        // the review closes by itself once the end-of-game flow is left, but the record stays reviewable
        #expect(c.pendingReview == nil)
        #expect(c.latestReviewableRecord?.id == r.id)
        // death causes feed the insight stats (2 deaths analysed)
        #expect(c.deathCauseStats.values.reduce(0, +) == 2)
        await c.flushPersistence()
        let stored = await store.records()
        #expect(stored.count == 1)
        #expect(stored.first?.context != nil)
        c.dismissReview()
        #expect(c.pendingReview == nil)
        c.stop()
    }

    @Test func storedDeathsHoldChampionNamesNotRiotIDs() async throws {
        var snap = try midgame(time: 900)
        snap.events = [
            GameEvent(id: 3, name: "ChampionKill", time: 410.5, killer: "ZedGod#NA1", victim: "poopdog#swag"),
            GameEvent(id: 7, name: "ChampionKill", time: 655, killer: "DravenKing#NA1", victim: "poopdog#swag",
                      assisters: ["SorakaHeal#NA1", "Stranger#0001"]),
        ]
        var end = snap
        end.events.append(GameEvent(id: 99, name: "GameEnd", time: 910, result: "Lose"))
        let live = ScriptedLive([.snap(snap), .snap(end)], then: .notRunning)
        let store = makeTempStore()
        let c = makeCoordinator(live: live, store: store)
        c.start()
        #expect(await eventually { c.itemCatalog != nil })
        c.leagueProcessChanged(clientRunning: false, gameRunning: true)
        #expect(await eventually { c.records.count == 1 })
        await c.flushPersistence()
        let stored = try #require(await store.records().first)
        #expect(stored.deaths.map(\.killer) == ["Zed", "Draven"])
        // an assister matching nobody on the playerlist is dropped, not kept raw
        #expect(stored.deaths[1].assisters == ["Soraka"])
        let json = jsonString(stored)
        for riotID in ["ZedGod", "DravenKing", "SorakaHeal", "Stranger", "poopdog", "#NA1", "#swag"] {
            #expect(!json.contains(riotID))
        }
        c.stop()
    }

    @Test func remakeIsVoid() async throws {
        let remake = try midgame(time: 180, ended: true, result: "Lose")
        let live = ScriptedLive([.snap(try midgame(time: 170)), .snap(remake)], then: .notRunning)
        let c = makeCoordinator(live: live)
        c.start()
        #expect(await eventually { c.itemCatalog != nil })
        c.setGoal(Goal(preset: .totalDeaths, target: 5))
        c.leagueProcessChanged(clientRunning: false, gameRunning: true)
        #expect(await eventually { c.records.count == 1 })
        let r = try #require(c.records.first)
        #expect(r.isVoid)
        #expect(r.goalResult == nil)
        #expect(c.goalStreak == 0)
        #expect(c.lastSession == nil)
        // the game process still reports running, but the finished game is not polled again
        #expect(c.phase == .postGame)
        #expect(await eventually { !c.hasActiveLoops })
        c.stop()
    }

    @Test func reconnectDoesNotDuplicateDeaths() async throws {
        let a = try midgame(time: 900), b = try midgame(time: 905)
        let end = try midgame(time: 910, ended: true)
        // a blip of 3 polls (under 10 s) without the api, then the same events again
        let live = ScriptedLive([.snap(a), .snap(a), .notRunning, .notRunning, .notRunning, .snap(b), .snap(b),
                                 .snap(end)], then: .notRunning)
        let c = makeCoordinator(live: live)
        c.start()
        #expect(await eventually { c.itemCatalog != nil })
        c.leagueProcessChanged(clientRunning: false, gameRunning: true)
        #expect(await eventually { c.records.count == 1 })
        #expect(c.records[0].deaths.map(\.id) == [3, 7])
        #expect(c.records[0].win == true)
        #expect(c.records[0].durationSec == 910)
        await realSleep(ms: 10)
        #expect(c.records.count == 1)
        c.stop()
    }

    @Test func shoppingListSurvivesOnlyTheSameMatchAndPlayer() async throws {
        let live = ControlledLive()
        let c = makeCoordinator(live: live)
        c.start()
        defer { c.stop() }
        await c.waitForSettings()
        let game = try midgame(time: 900)
        live.set(.snap(game))
        c.leagueProcessChanged(clientRunning: false, gameRunning: true)
        try #require(await eventually { !c.itemOptions.isEmpty && c.liveStatus == .connected })
        let pick = try #require(c.itemOptions.last)
        c.queueItem(pick.id)
        try #require(c.itemQueue == [pick])
        var missing = game
        missing.activePlayer = nil
        var noClock = game
        noClock.gameData = try decodeSnapshot(json: #"{"gameData":{"gameMode":"CLASSIC","mapNumber":11}}"#).gameData
        var shortRoster = game
        shortRoster.allPlayers.removeLast()
        // One missed poll retains the trusted frame. An ambiguous player still clears it immediately.
        for pause in [ScriptedLive.Item.notReady, .snap(shortRoster), .snap(noClock)] {
            live.set(pause)
            try #require(await eventually { c.pollGap != nil })
            #expect(c.snapshot == game && c.itemQueue == [pick])
            live.set(.snap(game))
            try #require(await eventually { c.pollGap == nil && c.liveStatus == .connected })
        }
        do {
            live.set(.snap(missing))
            try #require(await eventually { c.waitingForPlayer })
            #expect(c.gameClockRunning && c.records.isEmpty)
            #expect(c.itemQueue.isEmpty && c.itemOptions.isEmpty)
            live.set(.snap(game))
            try #require(await eventually { c.snapshot == game })
            #expect(c.itemQueue == [pick])
            #expect(c.suggestion?.next == pick)
        }
        var purchased = game
        let index = try #require(game.allPlayers.firstIndex { $0 == game.me })
        var full = game
        full.allPlayers[index].items = [3031, 3072, 3046, 6673, 3094, 3006].enumerated().map { PlayerItem(itemID: $0.element, slot: $0.offset) }
        if !full.allPlayers[index].items.contains(where: { $0.itemID == pick.id }) {
            live.set(.snap(full))
            try #require(await eventually { c.snapshot == full })
            #expect(c.itemQueue == [pick])
            live.set(.snap(game))
            try #require(await eventually { c.snapshot == game })
        }
        var missingInventory = game
        missingInventory.allPlayers[index].hasInventory = false
        live.set(.snap(missingInventory))
        try #require(await eventually { c.snapshot == missingInventory })
        #expect(c.itemQueue.isEmpty && c.itemOptions.isEmpty && c.suggestion == nil)
        live.set(.snap(game))
        try #require(await eventually { c.snapshot == game })
        #expect(c.itemQueue == [pick] && c.suggestion?.next == pick)
        purchased.allPlayers[index].items.append(PlayerItem(itemID: pick.id))
        live.set(.snap(purchased))
        try #require(await eventually { c.snapshot == purchased })
        #expect(c.itemQueue.isEmpty)
        live.set(.snap(game))
        try #require(await eventually { c.snapshot == game })
        c.queueItem(pick.id)
        #expect(!c.itemQueue.isEmpty)
        var changed = game
        changed.allPlayers[index].riotId = "Other#EUW"
        changed.activePlayer = ActivePlayer(riotId: "Other#EUW")
        live.set(.snap(changed))
        try #require(await eventually { c.snapshot == changed })
        #expect(c.itemQueue.isEmpty)
        live.set(.snap(game))
        try #require(await eventually { c.snapshot == game })
        c.queueItem(pick.id)
        #expect(!c.itemQueue.isEmpty)
        live.set(.snap(try midgame(time: 450)))
        try #require(await eventually { c.snapshot?.gameData?.gameTime == 450 })
        #expect(c.itemQueue.isEmpty)
    }

    @Test func missingDeadlineScoreDoesNotOverwriteTheLastReadingOrLatchAFailure() async throws {
        let before = goalSnapshot(time: 599, cs: 69)
        var gap = goalSnapshot(time: 600)
        let partial = try decodeSnapshot(json: """
        {"allPlayers":[{"championName":"Jinx","team":"ORDER","summonerName":"poopdog#swag","scores":{"kills":1}}]}
        """)
        gap.allPlayers[0] = try #require(partial.allPlayers.first)
        let after = goalSnapshot(time: 601, cs: 71)
        let end = goalSnapshot(time: 620, cs: 76, events: [GameEvent(id: 1, name: "GameEnd", time: 620)])
        let c = makeCoordinator(live: ScriptedLive([.snap(before), .snap(gap), .snap(after), .snap(end)]))
        c.start()
        defer { c.stop() }
        await c.waitForSettings()
        c.setGoal(Goal(preset: .csAt10, target: 70))
        c.leagueProcessChanged(clientRunning: false, gameRunning: true)
        try #require(await eventually { c.records.count == 1 })
        let result = try #require(c.records.first?.goalResult)
        #expect(result.current == 70)
        #expect(result.state == .achieved)
    }

    @Test func crashAndReconnectKeepsOneGame() async throws {
        let live = ControlledLive()
        let client = FakeClient()
        client.set(.inProgress)
        let c = makeCoordinator(live: live, client: client)
        c.start()
        #expect(await eventually { c.itemCatalog != nil })
        live.set(.snap(try midgame(time: 900)))
        c.leagueProcessChanged(clientRunning: true, gameRunning: true)
        #expect(await eventually { c.snapshot != nil && c.suggestion != nil })
        let firstID = c.snapshot.map(Coordinator.rosterKey)

        // game process dies and the client offers a reconnect: overlay data hidden, game kept
        live.set(.notRunning)
        client.set(.reconnect)
        c.leagueProcessChanged(clientRunning: true, gameRunning: false)
        #expect(c.snapshot == nil)
        #expect(await eventually { c.phase == .client(.reconnect) })
        // the live loop keeps probing (client says reconnect) for longer than the 10-poll grace
        let before = live.calls
        #expect(await eventually { live.calls >= before + Coordinator.reconnectGracePolls + 2 })
        #expect(c.records.isEmpty)
        #expect(c.snapshot == nil)

        // reconnected with the same roster and events
        live.set(.snap(try midgame(time: 960)))
        client.set(.inProgress)
        c.leagueProcessChanged(clientRunning: true, gameRunning: true)
        #expect(await eventually { c.snapshot?.gameData?.gameTime == 960 && c.phase == .inGame })
        #expect(c.snapshot.map(Coordinator.rosterKey) == firstID)

        live.set(.snap(try midgame(time: 1000, ended: true)))
        #expect(await eventually { c.snapshot?.gameData?.gameTime == 1000 })
        live.set(.notRunning)
        #expect(await eventually { c.records.count == 1 })
        #expect(c.records[0].deaths.count == 2)
        c.leagueProcessChanged(clientRunning: true, gameRunning: false)
        client.set(.endOfGame)
        await realSleep(ms: 10)
        #expect(c.records.count == 1)
        #expect(c.phase == .postGame)
        client.set(.lobby)
        #expect(await eventually { c.phase == .client(.lobby) })
        c.stop()
    }

    @Test func graceEndsGameWithoutGameEnd() async throws {
        // no game process (only the client says the game is in progress): the grace period ends the game
        let live = ScriptedLive([.snap(try midgame(time: 900))], then: .notRunning)
        let client = FakeClient()
        client.set(.inProgress)
        let c = makeCoordinator(live: live, client: client)
        c.start()
        #expect(await eventually { c.itemCatalog != nil })
        c.leagueProcessChanged(clientRunning: true, gameRunning: false)
        #expect(await eventually { c.records.count == 1 })
        #expect(live.calls >= 1 + Coordinator.reconnectGracePolls)
        #expect(c.records[0].win == nil)
        #expect(c.records[0].deaths.count == 2)
        c.stop()
    }

    @Test func apiStallKeepsRunningGame() async throws {
        // the game process is alive but the api stops answering for far longer than the grace
        let live = ControlledLive()
        live.set(.snap(try midgame(time: 900)))
        let c = makeCoordinator(live: live)
        c.start()
        #expect(await eventually { c.itemCatalog != nil })
        c.leagueProcessChanged(clientRunning: false, gameRunning: true)
        #expect(await eventually { c.snapshot != nil })
        live.set(.notRunning)
        let before = live.calls
        #expect(await eventually { live.calls >= before + Coordinator.reconnectGracePolls * 3 })
        #expect(c.records.isEmpty)
        #expect(c.pendingReview == nil)
        #expect(c.phase == .inGame)
        // the api comes back and the same game continues
        live.set(.snap(try midgame(time: 960)))
        #expect(await eventually { c.snapshot?.gameData?.gameTime == 960 })
        #expect(c.records.isEmpty)
        c.stop()
    }

    @Test func ambiguousIdentityWaitsInsteadOfStartingOrRecordingAGame() async throws {
        var ambiguous = try midgame(time: 900)
        let duplicate = try #require(ambiguous.me)
        ambiguous.allPlayers.append(duplicate)
        #expect(ambiguous.isReady && ambiguous.me == nil)
        let live = ControlledLive()
        live.set(.snap(ambiguous))
        let c = makeCoordinator(live: live)
        defer { c.stop() }
        c.leagueProcessChanged(clientRunning: false, gameRunning: true)
        try #require(await eventually { c.waitingForPlayer })
        #expect(c.liveStatus == .waiting)
        #expect(c.buildStatus == "Waiting for player identity")
        #expect(c.phase == .inGame && c.snapshot == nil)
        c.leagueProcessChanged(clientRunning: false, gameRunning: false)
        #expect(!c.waitingForPlayer)
        #expect(c.records.isEmpty)
    }

    @Test func missingActivePlayerHidesAdviceAndResumesTheSameGame() async throws {
        let live = ControlledLive()
        let c = makeCoordinator(live: live)
        c.start()
        defer { c.stop() }
        await c.waitForSettings()
        c.setGoal(Goal(preset: .totalDeaths, target: 5))
        let known = try midgame(time: 900)
        live.set(.snap(known))
        c.leagueProcessChanged(clientRunning: false, gameRunning: true)
        try #require(await eventually { c.suggestion != nil && c.goalProgress != nil })
        let build = try #require(c.baseBuild)
        #expect(c.threat != nil)

        // The API is answering, but there is no reliable local identity in this poll.
        var missing = known
        missing.activePlayer = nil
        missing.gameData?.gameTime = 920
        missing.events.append(GameEvent(id: 88, name: "GameEnd", time: 920, result: "Lose"))
        let before = live.calls
        live.set(.snap(missing))
        try #require(await eventually { live.calls >= before + 3 })
        #expect(c.waitingForPlayer && c.snapshot == nil)
        #expect(c.suggestion == nil && c.threat == nil && c.baseBuild == nil)
        #expect(c.goalProgress == nil && c.goldLead == nil && c.jungler == nil)
        #expect(c.spikeAlerts.isEmpty && c.augments.isEmpty)
        #expect(c.phase == .inGame && c.gameClockRunning)
        #expect(c.records.isEmpty)
        c.setGoal(Goal(preset: .totalDeaths, target: 4))
        #expect(c.goalProgress == nil)

        // A partial replay lacks the first death. Keep it from the trusted snapshot.
        var end = try midgame(time: 960, ended: true)
        end.events.removeAll { $0.id == 3 }
        live.set(.snap(end))
        try #require(await eventually { c.snapshot == end && c.suggestion != nil })
        #expect(!c.waitingForPlayer && c.baseBuild == build)
        #expect(c.goalProgress != nil)
        live.set(.notRunning)
        try #require(await eventually { c.records.count == 1 })
        let record = try #require(c.records.first)
        #expect(record.deaths.map(\.id) == [3, 7])
        #expect(record.win == true && record.durationSec == 960)
    }

    @Test func lateBuildAndAugmentsStayHiddenUntilIdentityRecovers() async throws {
        @MainActor final class DelayedBuilds: BaseBuildSource {
            var requests = 0
            var released = false
            func waitForRelease() async {
                requests += 1
                while !released && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(1)) }
            }
            func baseBuild(championID: String, role: Role, aram: Bool) async -> BaseBuild? {
                await waitForRelease()
                return BaseBuild(champion: championID, role: role, starter: [], core: [3031], boots: nil,
                                 situational: [], source: .opgg, patch: "test")
            }
            func augments(championKey: Int) async -> [AramAugment] {
                await waitForRelease()
                return [AramAugment(id: 1, name: "Example", tier: 1, performance: 80)]
            }
        }

        let live = ControlledLive()
        let provider = DelayedBuilds()
        let c = Coordinator(store: makeTempStore(), dataDragon: nil, makeClient: { nil }, live: live,
                            buildSource: provider, clock: FastClock())
        c.start()
        defer { c.stop() }
        await c.waitForSettings()
        c.updateSettings(Settings(useOPGG: true))
        var aram = try midgame(time: 900)
        aram.gameData?.mapNumber = 12
        live.set(.snap(aram))
        c.leagueProcessChanged(clientRunning: false, gameRunning: true)
        try #require(await eventually { provider.requests == 2 })
        var unknown = aram
        unknown.activePlayer = nil
        live.set(.snap(unknown))
        try #require(await eventually { c.waitingForPlayer })
        let before = live.calls
        provider.released = true
        try #require(await eventually { live.calls >= before + 5 })
        #expect(c.baseBuild == nil && c.augments.isEmpty && c.snapshot == nil)
        live.set(.snap(aram))
        try #require(await eventually { c.baseBuild?.source == .opgg && c.augments.first?.id == 1 })
        #expect(!c.waitingForPlayer && provider.requests == 2)
    }

    @Test func arenaGetsNoSession() async throws {
        var arena = try midgame(time: 900)
        arena.gameData?.gameMode = "CHERRY"
        arena.gameData?.mapNumber = 30
        let live = ControlledLive()
        live.set(.snap(arena))
        let c = makeCoordinator(live: live)
        c.start()
        #expect(await eventually { c.itemCatalog != nil })
        c.leagueProcessChanged(clientRunning: false, gameRunning: true)
        #expect(await eventually { live.calls >= 5 })
        #expect(!c.waitingForPlayer)
        #expect(c.snapshot == nil && c.suggestion == nil)
        c.stop()
    }

    @Test func aramHasLiveAdviceButNoGoalJunglerOrRecord() async throws {
        var aram = try midgame(time: 900)
        // a variant may report another mode string: the map decides.
        aram.gameData?.gameMode = "KIWI"
        aram.gameData?.mapNumber = 12
        let live = ControlledLive()
        live.set(.snap(aram))
        let c = makeCoordinator(live: live)
        var reported: [String] = []
        c.onHowlingAbyssGame = { reported.append($0) }
        c.setGoal(Goal(preset: .totalDeaths, target: 3))
        c.start()
        #expect(await eventually { c.itemCatalog != nil })
        c.leagueProcessChanged(clientRunning: false, gameRunning: true)
        #expect(await eventually { c.snapshot != nil && c.suggestion != nil })
        #expect(c.goalProgress == nil && c.jungler == nil)
        #expect(reported == ["KIWI"])
        var ended = aram
        ended.events.append(GameEvent(id: 99, name: "GameEnd", time: 950, result: "Win"))
        live.set(.snap(ended))
        let before = live.calls
        #expect(await eventually { live.calls >= before + 5 })
        c.leagueProcessChanged(clientRunning: false, gameRunning: false)
        #expect(c.records.isEmpty)
        #expect(c.pendingReview == nil)
        #expect(c.goalProgress == nil)
        c.stop()
    }

    @Test func aRestartedClockWithTheSamePlayersIsANewGame() async throws {
        let live = ControlledLive()
        live.set(.snap(try midgame(time: 900)))
        let c = makeCoordinator(live: live)
        c.start()
        #expect(await eventually { c.itemCatalog != nil })
        c.leagueProcessChanged(clientRunning: false, gameRunning: true)
        #expect(await eventually { c.snapshot?.gameData?.gameTime == 900 })
        live.set(.snap(try midgame(time: 5)))
        #expect(await eventually { c.snapshot?.gameData?.gameTime == 5 })
        #expect(c.phase == .inGame)
        #expect(c.records.count == 1)
        c.stop()
    }

    @Test func gameExitWithoutClientFinalizes() async throws {
        let live = ControlledLive()
        live.set(.snap(try midgame(time: 900)))
        let c = makeCoordinator(live: live)
        c.start()
        #expect(await eventually { c.itemCatalog != nil })
        c.leagueProcessChanged(clientRunning: false, gameRunning: true)
        #expect(await eventually { c.snapshot != nil })
        c.leagueProcessChanged(clientRunning: false, gameRunning: false)
        #expect(c.records.count == 1)
        #expect(c.phase == .asleep)
        #expect(c.snapshot == nil)
        #expect(!c.hasActiveLoops)
        // league is gone: no review floats on screen, but the last game stays reviewable
        #expect(c.pendingReview == nil)
        #expect(c.latestReviewableRecord?.deaths.count == 2)
        c.stop()
    }

    @Test func storeRoundTripAndCorruptFile() async throws {
        let store = makeTempStore()
        #expect(await store.loadSettings() == Settings())
        #expect(await store.records().isEmpty)

        var s = Settings()
        s.goal = Goal(preset: .csAt10, target: 80)
        s.setTarget(60, for: .goldAt15)
        s.overlayCorner = .leftUpper
        s.showWhileHoldingTab = false
        s.tilt.lossStreak = 4
        await store.save(s)
        await store.append(sampleRecord())
        var updated = sampleRecord()
        updated.deaths[1].assisters = ["Soraka", "Leona"]
        await store.update(updated)
        #expect(await Store(directory: store.directory).records() == [updated])
        await store.append(sampleRecord()) // same id replaces, never duplicates

        let reopened = Store(directory: store.directory)
        #expect(await reopened.loadSettings() == s)
        #expect(await reopened.records() == [sampleRecord()])

        #expect(s.effectiveGoal()?.target == 80)
        #expect(s.target(for: .goldAt15) == 60)
        #expect(s.target(for: .csAt10) == 70)

        writeGarbage(store, file: "settings.json")
        writeGarbage(store, file: "records.json")
        let corrupt = Store(directory: store.directory)
        #expect(await corrupt.loadSettings() == Settings())
        #expect(await corrupt.records().isEmpty)
        #expect(backupCount(store) == 1)

        // one bad record does not take the rest of the history with it
        writeRecordsWithOneBad(store, good: sampleRecord())
        let mixed = Store(directory: store.directory)
        #expect(await mixed.records() == [sampleRecord()])
        #expect(backupCount(store) >= 1)

        // missing keys keep defaults, unknown keys are ignored
        let partial = decodeSettings(#"{"overlayScale": 1.2, "futureKey": true, "tilt": {"lossStreak": 2, "sessionHours": 3, "enabled": false}}"#)
        #expect(partial?.overlayScale == 1.2)
        #expect(partial?.overlayEnabled == true)
        #expect(partial?.tilt.enabled == false)
        #expect(partial?.showWhileHoldingTab == true)
    }
}

private final class FakeMatchmaking: ClientSource, MatchmakingSource, Sendable {
    private let state = Mutex<(response: String?, accepts: Int)>(("None", 0))
    var accepts: Int { state.withLock { $0.accepts } }
    func phase() async throws -> GameflowPhase { .readyCheck }
    func champSelect() async throws -> ChampSelectInfo? { nil }
    func recentMatches(count: Int) async throws -> [MatchSummary] { [] }
    func queueSearch() async -> QueueSearch? { state.withLock { QueueSearch(timeInQueue: 90, readyCheckResponse: $0.response) } }
    func acceptReadyCheck() async -> Bool { state.withLock { $0.accepts += 1; $0.response = "Accepted" }; return true }
}

@MainActor @Test func autoAcceptsOncePerReadyCheckOnlyWhenOn() async {
    let fake = FakeMatchmaking()
    let c = makeCoordinator(live: ScriptedLive([], then: .notRunning))
    var found: [Bool] = []
    c.onMatchFound = { found.append($0) }
    await c.handleMatchmaking(.readyCheck, client: fake)
    #expect(fake.accepts == 0 && found == [false])  // off by default
    await c.handleMatchmaking(.matchmaking, client: fake)
    var s = c.settings
    s.autoAccept = true
    c.updateSettings(s)
    await c.handleMatchmaking(.readyCheck, client: fake)
    await c.handleMatchmaking(.readyCheck, client: fake)
    #expect(fake.accepts == 1 && found == [false, true])
    #expect(c.queueStartedAt != nil)
    await c.handleMatchmaking(.champSelect, client: fake)
    #expect(c.queueStartedAt == nil)
}
