import Testing
@testable import CompanionCore

@Suite struct HistoryTests {
    @Test func monthlyFilesOverrideOnlyMatchingLegacyRecordsAndArePurged() async {
        let store = makeTempStore()
        let old = sampleRecord()
        writeFile(store, file: "records.json", jsonString([old]))
        #expect(await store.records() == [old])
        var first = old
        first.score = .init(kills: 2, deaths: 2, assists: 2, cs: 72)
        var second = sampleRecord(id: "next")
        second.date = first.date.addingTimeInterval(32 * 86400)
        let others = (0..<249).map { sampleRecord(id: "old-\($0)") }
        await store.append(contentsOf: [first, second] + others)
        let files = fileNames(store)
        #expect(files.contains("records-2023-11.json"))
        #expect(files.contains("records-2023-12.json"))
        #expect(files.contains("records.json"))
        let reloaded = await Store(directory: store.directory).records()
        #expect(reloaded.count == 251)
        #expect(reloaded.first(where: { $0.id == old.id }) == first)
        #expect(reloaded.last == second)
        await store.purgeHistory()
        #expect(await Store(directory: store.directory).records().isEmpty)
    }

    @Test func importsOwnSummonerOnceIgnoresOtherModesAndDoesNotInventEarlyDeaths() throws {
        let data = payload(#"""
        {"games":{"games":[
         {"queueId":420,"gameCreation":1700000000000,"gameDuration":1820,
          "participantIdentities":[{"participantId":2,"player":{"summonerId":14,"summonerName":"private"}}],
          "participants":[{"participantId":1,"championId":50},{"participantId":2,"championId":222,
            "timeline":{"lane":"BOTTOM","role":"DUO_CARRY"},
            "stats":{"win":true,"kills":1,"deaths":4,"assists":5,"totalMinionsKilled":211}}]},
         {"queueId":450,"gameCreation":1700000400000,"gameDuration":1200,
          "participants":[{"championId":222,"stats":{"win":true,"kills":1,"deaths":0,"assists":1,"totalMinionsKilled":80}}]}
        ]}}
        """#)
        let catalog = try #require(Coordinator.bundledCatalogs()?.1)
        let page = try #require(LCUClient.decodeHistoryPage(data, catalog: catalog, puuid: nil, summonerID: 14))
        #expect(page.count == 2)
        #expect(page.records.count == 1)
        let record = try #require(page.records.first)
        #expect(record.champion == "Jinx")
        #expect(record.role == .adc)
        #expect(record.queueName == "Ranked Solo/Duo")
        #expect(record.score?.kda == "1/4/5")
        #expect(record.earlyDeaths == nil)
        #expect(!jsonString(record).contains("private"))
        #expect(page.additions(to: [sampleRecord(id: "local")]).isEmpty)
        #expect(page.additions(to: []).count == 1)
        #expect(LCUClient.decodeHistoryPage(data, catalog: catalog, puuid: nil, summonerID: 15)?.records.isEmpty == true)
    }

    @Test func filtersAndSampleSizesExcludeVoidsAndUnknownOutcomes() {
        var games = (0..<11).map { i in
            var g = sampleRecord(id: "\(i)")
            g.win = i < 4
            g.queueID = 440
            return g
        }
        games[0].isVoid = true
        games[1].score = .init(kills: 2, deaths: 2, assists: 1, cs: 182)
        let all = ChampionHistory.summarize(games)
        #expect(all.first?.results == "30%")
        #expect(all.first?.csGames == 1)
        #expect(all.first?.csPerMinute == 6)
        games[10].win = nil
        games[10].role = .support
        #expect(ChampionHistory.wins(in: games) == "3 of 9")
        #expect(HistoryFilter(queue: 440, champion: "Jinx", role: .adc).apply(to: games).count == 10)
        #expect(HistoryFilter(queue: 420).apply(to: games).isEmpty)
    }
}
