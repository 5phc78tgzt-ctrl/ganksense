import Foundation
import Testing
@testable import CompanionCore

@Suite struct ReviewClientTests {
    @Test func localizedSpellsAndRole() throws {
        for language in ["de_DE","ko_KR"] {
            let url = URL(fileURLWithPath:#filePath).deletingLastPathComponent()
                .appendingPathComponent("Fixtures/live-" + language + ".json")
            let game = try JSONDecoder().decode(LiveGameSnapshot.self,from:Data(contentsOf:url))
            let me = try #require(game.me)
            #expect(DefensiveTools.equipment(me) == me.summonerSpellNames.first)
            #expect(JunglerTracker.enemyJungler(in:game)?.championID == "Vi")
            let ctx = try #require(GameContext(snapshot:game))
            #expect(ctx.participants.last?.looksLikeJungler == true)
            #expect(ctx.participants.last?.matches("Vi") == true)
        }
        #expect(GameContext.Participant(champion:"Vi",position:"JUNGLE").looksLikeJungler)
        #expect(!GameContext.Participant(champion:"Vi",spells:["Smite"],position:"TOP").looksLikeJungler)
    }

    @Test func jungleDuelAndCampAreNotLaneGanksOrEpicFights() {
        let ctx = GameContext(participants:[.init(champion:"Yi",isMe:true,isAlly:true,position:"JUNGLE"),
                                            .init(champion:"Vi",spells:["Smite"],position:"JUNGLE")])
        for killer in ["Vi","SRU_Krug","SRU_Gromp"] {
            let name = killer == "Vi" ? killer : GameContext.resolve(killer,players:[])
            let result = DeathAnalyzer.analyze(deaths:[DeathEvent(id:1,time:700,killer:name,assisters:[])],context:ctx)[0]
            #expect(result.primary != .junglerGank && result.primary != .objectiveFight)
        }
    }

    @Test func nonCompetitiveGames() throws {
        for field in [#""gameMode":"CLASSIC","isCustomGame":true"#,#""gameMode":"CLASSIC","queueId":830"#] {
            let raw = """
            {"activePlayer":{"summonerName":"a"},"allPlayers":[{"summonerName":"a","team":"ORDER"}],
             "gameData":{"mapNumber":11,"gameTime":900,\(field)}}
            """
            #expect(try !decodeSnapshot(json:raw).isRecordable)
        }
        let game = try decodeSnapshot(json:#"{"gameData":{"gameMode":"CLASSIC","gameTime":410,"mapNumber":11},"allPlayers":[{"isBot":true}]}"#)
        #expect(!game.isRecordable)
    }

    @Test func modernClientFields() throws {
        let draft = Data(#"{"localPlayerCellId":3,"myTeam":[{"cellId":3,"championId":222}],"benchEnabled":true,"benchChampions":[{"championId":32}],"benchChampionIds":[22]}"#.utf8)
        #expect(LCUClient.decodeChampSelect(draft)?.bench == [32])
        for member in [#""localPlayer":{"championId":222},"teams":[{"isPlayerTeam":true}]"#,
                       #""teams":[{"isPlayerTeam":true,"players":[{"championId":222,"isLocalPlayer":true}]}]"#] {
            let data = Data(("{\"gameId\":77,\"gameLength\":1500,"+member+"}").utf8)
            #expect(LCUClient.decodeEnd(data,gameID:77,championKey:222,duration:1500,queue:420) != nil)
        }
        let mode = try JSONDecoder().decode(TFTSession.self,from:Data(#"{"phase":"ReadyCheck","gameData":{"queue":{"gameMode":"KIWI"}}}"#.utf8))
        #expect(mode.canAcceptLeagueMatch)
    }

    @Test func damagedMonthRepairedOnceAndUnknownCardsAreSkipped() async throws {
        let store = makeTempStore()
        writeFile(store,file:"records-2026-07.json","[false]")
        writeGarbage(store,file:"settings.json")
        _ = await store.loadSettings()
        _ = await store.records()
        _ = await reopenStore(store).records()
        #expect(backupCount(store) == 1)
        #expect(fileNames(store).contains { $0.hasPrefix("settings.corrupt-") })
        let json = #"{"riftOrder":["goal","future","vision"],"pinnedCards":["nextBuy","future"]}"#
        let settings = try JSONDecoder().decode(Settings.self,from:Data(json.utf8))
        #expect(settings.riftOrder == [.goal,.vision])
        #expect(settings.persistentCards == [.nextBuy])
        #expect(String(decoding:try JSONEncoder().encode(settings),as:UTF8.self).contains("schemaVersion"))
    }
}

@Test func transportRecoveryAndRetryBudgets() {
    #expect(!ClientRecovery.discard(LCUClient.HTTPError(status:503)))
    #expect(!ClientRecovery.discard(LCUClient.HTTPError(status:404)))
    #expect(!ClientRecovery.discard(CancellationError()))
    #expect(!ClientRecovery.discard(URLError(.timedOut)))
    #expect(ClientRecovery.discard(LCUClient.HTTPError(status:401)))
    #expect(ClientRecovery.discard(LCUClient.HTTPError(status:403)))
    #expect(ClientRecovery.discard(URLError(.cannotConnectToHost)))
    #expect((0...4).map(ClientRecovery.historyDelay) == [5,15,60,60,60])
    #expect((0...4).map(ClientRecovery.buildDelay) == [2,5,15,60,60])
}

@Test func gameIdentityIsScopedAndMergePreservesNotes() {
    var a = sampleRecord()
    a.note = "recall"
    a.clientGameID = 90
    var b = sampleRecord(id:"other")
    b.clientGameID = 90
    b.win = true
    let merged = b.mergingGame(in:[a])
    #expect(merged.id == a.id && merged.note == a.note && merged.win == true)
    b.clientGameID = 91
    #expect(b.mergingGame(in:[a]).id == b.id)
    a.clientGameID = nil
    b.clientGameID = nil
    a.context = GameContext(participants:[.init(champion:"Vi")])
    b.context = a.context
    #expect(b.mergingGame(in:[a]).id == a.id)
    b.context = GameContext(participants:[.init(champion:"Lux")])
    #expect(b.mergingGame(in:[a]).id == b.id)
}

@Test func rejectLateRecordForAnotherGame() {
    var record = sampleRecord()
    record.clientGameID = 100
    let game = """
        {"games":{"games":[{"gameId":101,"gameCreation":\(record.date.timeIntervalSince1970 * 1000),
         "gameDuration":\(record.durationSec),"participants":[{"championId":222,"stats":{"win":true}}]}]}}
        """
    #expect(LCUClient.decodeRecentResult(Data(game.utf8),record:record,championKey:222,puuid:nil,summonerID:nil) == nil)
}

@Test func failedBuildRecoversWithTheSameKey() async {
    actor Source {
        var calls = 0
        func fetch() -> BaseBuild? {
            calls += 1
            if calls == 1 { return nil }
            return BaseBuild(champion:"Jinx",role:.adc,starter:[],core:[3031],boots:nil,
                             situational:[],source:.opgg,patch:"t")
        }
    }
    let source = Source()
    let build = await ClientRecovery.retryBuild { await source.fetch() }
    #expect(build?.champion == "Jinx")
    #expect(await source.calls == 2)
}

@Test func reconnectKeepsASingleRecordOnDisk() async {
    let store = makeTempStore()
    var a = sampleRecord()
    a.clientGameID = 123
    a.note = "recall"
    var b = sampleRecord(id:"rejoined")
    b.clientGameID = 123
    b.win = true
    await store.append(a)
    await store.append(b)
    let rows = await reopenStore(store).records()
    #expect(rows.count == 1 && rows.first?.note == "recall" && rows.first?.win == true)
}
