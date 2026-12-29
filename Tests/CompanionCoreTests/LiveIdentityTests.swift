import Testing
@testable import CompanionCore

@Suite struct LiveIdentityTests {
    private func game() -> LiveGameSnapshot {
        LiveGameSnapshot(
            activePlayer: ActivePlayer(summonerName: "Echo", riotIdGameName: "Echo", riotIdTagLine: "EUW"),
            allPlayers: [
                Player(championName: "Zed", team: .chaos, summonerName: "Echo", riotId: "Echo#NA1",
                       position: "MIDDLE"),
                Player(championName: "Jinx", team: .order, summonerName: "Echo", riotId: "Echo#EUW",
                       position: "BOTTOM"),
                Player(championName: "Lee Sin", team: .chaos, summonerName: "Solo", riotIdGameName: "Solo",
                       riotIdTagLine: "ONE", position: "JUNGLE"),
                Player(championName: "Lux", team: .order, summonerName: "Solo", riotId: "Solo#TWO",
                       position: "TOP")
            ],
            gameData: GameData(gameMode: "CLASSIC", gameTime: 450, mapNumber: 11))
    }

    @Test func activeRiotIDWinsRegardlessOfRosterOrder() {
        var s = game()
        #expect(s.me?.championName == "Jinx")
        #expect(s.myTeam == .order)
        #expect(s.allies.map(\.championName) == ["Lux"])
        #expect(s.enemies.map(\.championName) == ["Zed", "Lee Sin"])
        s.allPlayers.reverse()
        s.activePlayer = ActivePlayer(summonerName: "Echo", riotId: "  echo#na1  ")
        #expect(s.me?.championName == "Zed")
        #expect(!s.allPlayers[0].isSameAs("Solo#ONE"))
    }

    @Test func ambiguousOrConflictingIdentityCannotStartAPlayersSession() {
        var s = game()
        s.activePlayer = ActivePlayer(summonerName: "Echo")
        #expect(s.me == nil)
        #expect(s.enemies.isEmpty)
        s.activePlayer = ActivePlayer(summonerName: "Echo", riotId: "Echo#OTHER")
        #expect(s.me == nil)
        s.allPlayers.removeFirst()
        #expect(s.me == nil)
        s.activePlayer = ActivePlayer(summonerName: "Echo")
        #expect(s.me?.championName == "Jinx")
    }

    @Test func duplicateIDsAndAmbiguousAliasesDoNotFallThroughToChampionNames() {
        var s = game()
        s.allPlayers[0].riotId = "Echo#EUW"
        #expect(s.me == nil)
        #expect(GameContext.resolve("Echo#EUW", players: s.allPlayers) == nil)
        s.allPlayers[2].championName = "Echo"
        #expect(GameContext.resolve("Echo", players: s.allPlayers) == nil)
        #expect(GameContext.resolve("Jinx", players: s.allPlayers) == "Jinx")
        #expect(GameContext.resolve("Turret_T2", players: s.allPlayers) == GameContext.turretMarker)
    }

    @Test func fullIDBeatsAnUntaggedRowButLegacyOnlyPayloadsStillWork() {
        var s = game()
        s.allPlayers[0].riotId = nil
        #expect(s.me?.championName == "Jinx")
        #expect(GameContext.resolve("Echo#EUW", players: s.allPlayers) == "Jinx")
        s.allPlayers.remove(at: 1)
        #expect(s.me?.championName == "Zed")
        #expect(GameContext.resolve("Echo#NA1", players: s.allPlayers) == "Zed")
    }

    @Test func deathsUseOnlyTheIdentifiedVictimAndResolveEventParticipants() throws {
        var s = game()
        s.events = [
            GameEvent(id: 1, name: "ChampionKill", time: 400, killer: "Solo#TWO", victim: "Echo#NA1"),
            GameEvent(id: 2, name: "ChampionKill", time: 410, killer: "Echo#NA1", victim: " Echo#euw ",
                      assisters: ["Solo#ONE", "Solo"]),
            GameEvent(id: 3, name: "ChampionKill", time: 420, killer: "Solo", victim: "Echo"),
        ]
        let deaths = DeathRecorder.deaths(in: s)
        #expect(deaths == [DeathEvent(id: 2, time: 410, killer: "Zed", assisters: ["Lee Sin"])])
        let context = try #require(GameContext(snapshot: s))
        #expect(context.participants.filter(\.isMe).map(\.champion) == ["Jinx"])
        #expect(context.events[0].killer == "Lux")
        #expect(context.events[1].victim == "Jinx")
        #expect(context.events[2].victim == nil && context.events[2].killer == nil)
        #expect(!jsonString(context).contains("Echo"))
    }

    @MainActor @Test func sessionWaitsForIdentificationAndSavesTheRightChampion() async throws {
        var loading = game()
        loading.activePlayer = ActivePlayer(summonerName: "Echo")
        var identified = game()
        identified.events = [
            GameEvent(id: 1, name: "ChampionKill", time: 410, killer: "Solo#TWO", victim: "Echo#NA1"),
            GameEvent(id: 2, name: "ChampionKill", time: 430, killer: "Solo#ONE", victim: "Echo#EUW"),
        ]
        var end = identified
        end.allPlayers.reverse()
        end.gameData?.gameTime = 500
        end.events.append(GameEvent(id: 3, name: "GameEnd", time: 500, result: "Win"))

        let live = ScriptedLive([.snap(loading), .snap(identified), .snap(end)])
        let coordinator = makeCoordinator(live: live)
        defer { coordinator.stop() }
        coordinator.leagueProcessChanged(clientRunning: false, gameRunning: true)
        for _ in 0..<1500 {
            if !coordinator.records.isEmpty { break }
            try await Task.sleep(for: .milliseconds(2))
        }
        await coordinator.flushPersistence()
        #expect(coordinator.records.count == 1)
        let record = try #require(coordinator.records.first)
        #expect(record.champion == "Jinx")
        #expect(record.role == .adc)
        #expect(record.deaths == [DeathEvent(id: 2, time: 430, killer: "Lee Sin")])
        #expect(record.context?.participants.first(where: \.isMe)?.champion == "Jinx")
    }

    @MainActor @Test func replayFillsMissingDeathDetailsWithoutLosingEarlierAttribution() {
        var complete = game()
        complete.events = [
            GameEvent(id: 1, name: "ChampionKill", time: 440, killer: "Solo#ONE", victim: "Echo#EUW",
                      assisters: ["Echo#NA1"]),
        ]
        var partial = complete
        partial.allPlayers[2].riotIdGameName = nil
        partial.allPlayers[2].summonerName = nil
        partial.allPlayers[0].riotId = nil
        partial.allPlayers[0].summonerName = nil
        let session = GameSession(id: "test", startDate: .now, champion: "Jinx", role: .adc,
                                  rosterKey: Coordinator.rosterKey(complete), gameTime: 450)
        session.ingest(partial, gameTime: 450)
        #expect(session.deaths[1] == DeathEvent(id: 1, time: 440))
        session.ingest(complete, gameTime: 451)
        session.ingest(partial, gameTime: 452)
        #expect(session.deaths.count == 1)
        #expect(session.deaths[1] == DeathEvent(id: 1, time: 440, killer: "Lee Sin", assisters: ["Zed"]))
    }

    @Test func junglerSightingsNeedAnUnambiguousParticipant() {
        var s = game()
        s.allPlayers.swapAt(0, 1)
        var tracker = JunglerTracker()
        s.events = [GameEvent(id: 1, name: "ChampionKill", time: 445, killer: "Solo#TWO", victim: "Echo#NA1")]
        let other = tracker.update(s)
        #expect(other == nil)
        s.events = [GameEvent(id: 2, name: "ChampionKill", time: 446, killer: "Echo#NA1", victim: "Echo#EUW",
                              assisters: ["Solo"])]
        let ambiguous = tracker.update(s)
        #expect(ambiguous == nil)
        s.events = [GameEvent(id: 3, name: "ChampionKill", time: 447, killer: "Solo#ONE", victim: "Echo")]
        let unknownLane = tracker.update(s)
        #expect(unknownLane?.state == .seen(.fighting, .justNow))
        s.events = [GameEvent(id: 4, name: "ChampionKill", time: 448, killer: "Solo#ONE", victim: "Echo#EUW")]
        let confirmed = tracker.update(s)
        #expect(confirmed?.state == .seen(.bot, .justNow))
    }
}
