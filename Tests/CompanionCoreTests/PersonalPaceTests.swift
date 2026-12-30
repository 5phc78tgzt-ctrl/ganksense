import Testing
@testable import CompanionCore

@Suite struct PersonalPaceTests {
    private func game(_ id: Int, champion: String = "Jinx", cs: Int = 61) -> GameRecord {
        var record = sampleRecord(id: "\(id)")
        record.date = record.date.addingTimeInterval(-Double(abs(id - 3)))
        record.champion = champion
        record.checkpoints = [5: .init(cs: 21, gold: 2000), 10: .init(cs: cs, gold: 4000)]
        return record
    }

    private func live(dead: Bool = true, time: Double = 570) -> LiveGameSnapshot {
        LiveGameSnapshot(activePlayer: ActivePlayer(summonerName: "self", currentGold: 210),
                         allPlayers: [Player(championName: "Jinx", items: [PlayerItem(itemID: 1)],
                                             scores: Scores(creepScore: 62), summonerName: "self", isDead: dead)],
                         gameData: GameData(gameMode: "CLASSIC", gameTime: time, mapNumber: 11))
    }

    @MainActor @Test func storesOnlyObservedMinutesOnce() async {
        let session = GameSession(id: "test", startDate: sampleRecord().date, champion: "Jinx",
                                  role: .adc, rosterKey: "test", gameTime: 0)
        session.ingest(live(), gameTime: 310)
        session.ingest(live(), gameTime: 600.7, catalog: goldCatalog())
        var replay = live()
        replay.allPlayers[0].scores.creepScore = 80
        session.ingest(replay, gameTime: 603)
        replay.allPlayers[0].hasCreepScore = false
        session.ingest(replay, gameTime: 900)
        session.ingest(live(), gameTime: 1200)
        let record = session.makeRecord(finalSnapshot: live(time: 1500), goal: nil, catalog: nil)
        #expect(record.checkpoints == [10: .init(cs: 62, gold: 3210), 20: .init(cs: 62, gold: nil)])
        let store = makeTempStore()
        await store.append(record)
        #expect(await Store(directory: store.directory).records().first == record)
        #expect(!jsonString(record).contains("self"))
    }

    @Test func deadOnlyAndNeverFillsGaps() {
        var records = (0..<5).map { game($0) }
        func line(_ snapshot: LiveGameSnapshot, gold: Bool = false) -> String? {
            PersonalPace.line(snapshot: snapshot, champion: "Jinx", role: .adc, records: records,
                              catalog: goldCatalog(), gold: gold)
        }
        #expect(line(live(dead: false)) == nil)
        #expect(line(live(time: 299)) == nil)
        #expect(line(live(time: 601)) == nil)
        #expect(line(live()) == "CS 62 at 9:30, usually ~57")
        #expect(line(live(), gold: true) == "Gold ≈3210 at 9:30, usually ~3800")
        records[0].checkpoints?[5] = nil
        #expect(line(live()) == nil)
        #expect(line(live(time: 600)) != nil)
    }

    @Test func championFirstThenRoleWithFiveReadings() {
        var records = (0..<5).map { game($0) }
        let goal = Goal(preset: .csAt10, target: 70)
        records.append(game(5, champion: "Ashe", cs: 111))
        let exact = PersonalPace.target(goal: goal, records: records)
        #expect(exact?.games == 5)
        #expect(exact?.average == 61)
        #expect(exact?.target == 65)
        records[0].role = .support
        #expect(PersonalPace.target(goal: goal, records: records)?.average == 71)
        records[1].isVoid = true
        records.append(sampleRecord())
        #expect(PersonalPace.target(goal: goal, records: records) == nil)
    }
}
