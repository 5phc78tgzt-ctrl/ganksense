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
