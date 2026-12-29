import Testing
@testable import CompanionCore

@Test func notesStayWithConfirmedMatchups() async {
    let store = makeTempStore()
    var game = patternGame(1)
    game.context = GameContext(participants: [.init(champion: "Ashe", position: "BOTTOM")])
    game.setNote("  Watch the wave  ")
    await store.append(game)
    let history = await Store(directory: store.directory).records()
    #expect(GameRecord.reminder(in: history, champion: "Jinx", role: .adc, opponent: "Ashe") == "Watch the wave")
    #expect(GameRecord.reminder(in: history, champion: "Jinx", role: .adc, opponent: nil) == nil)
    #expect(GameRecord.reminder(in: history, champion: "Jinx", role: .mid, opponent: "Ashe") == nil)
    #expect(GameRecord.reminder(in: history, champion: "Jinx", role: .adc, opponent: "Lucian") == nil)
    game.setNote(String(repeating: "A", count: 250))
    #expect(game.note?.count == 200)
    game.setNote("")
    await store.update(game)
    let fresh = await Store(directory: store.directory).records()
    #expect(fresh.first?.note == nil)
    #expect(fresh.count == 1)
    await store.purgeHistory()
}

@Test func draftNotesRequireOneConfirmedLaneOpponent() throws {
    func lane(_ opponents: String) throws -> Int? {
        let session = """
        {"localPlayerCellId":1,"myTeam":[{"cellId":1,"championId":222,"assignedPosition":"bottom"}],
         "theirTeam":[\(opponents)]}
        """
        return try #require(LCUClient.decodeChampSelect(.init(session.utf8))).enemyLaner
    }
    let ashe = #"{"assignedPosition":"bottom","championId":22}"#
    #expect(try lane(ashe) == 22)
    #expect(try lane(ashe + "," + #"{"assignedPosition":"bottom","championId":236}"#) == nil)
    #expect(try lane(ashe + "," + #"{"assignedPosition":"bottom","championId":0}"#) == nil)
    #expect(try lane(#"{"championId":22}"#) == nil)
}

@Test func changingAndPurgingNotesDoesNotChangeOtherGames() async {
    let store = makeTempStore()
    let old = sampleRecord(id: "old")
    var current = sampleRecord(id: "new")
    current.setNote("first")
    await store.append(old)
    await store.append(current)
    current.setNote("second")
    await store.update(current)
    let history = await Store(directory: store.directory).records()
    #expect(history.first(where: { $0.id == "old" }) == old)
    #expect(history.first(where: { $0.id == "new" })?.note == "second")
    await store.purgeHistory()
    #expect(await Store(directory: store.directory).records().isEmpty)
}
