import Testing
@testable import CompanionCore

@Suite struct LiveGapTests {
    @Test func explicitZeroIsReadyButMalformedTimeIsNot() throws {
        let zero = try decodeSnapshot(json: #"{"gameData":{"gameTime":0},"allPlayers":[{}]}"#)
        let malformed = try decodeSnapshot(json: #"{"gameData":{"gameTime":"?"},"allPlayers":[{}]}"#)
        #expect(zero.isReady && !malformed.isReady)
    }

    @Test func goldNeedsAWalletAndCompletePricedInventory() throws {
        let goal = Goal(preset: .goldAt15, target: 3300)
        let catalog = goldCatalog()
        func reading(_ inventory: String) throws -> LiveGameSnapshot {
            try decodeSnapshot(json: """
            {"gameData":{"gameTime":900},"activePlayer":{"riotId":"local#1","currentGold":300},
             "allPlayers":[{"riotId":"local#1","items":\(inventory)}]}
            """)
        }
        var missingWallet = goalSnapshot(time: 900, items: [PlayerItem(itemID: 1)])
        missingWallet.activePlayer?.currentGold = nil
        let absent = try reading("null")
        let malformed = try reading(#"[{"itemID":1},null]"#)
        let unknown = try reading(#"[{"itemID":999}]"#)
        for snapshot in [missingWallet, absent, malformed, unknown] {
            #expect(GoalTracker.pacedValue(goal, snapshot: snapshot, catalog: catalog) == nil)
            #expect(GoalTracker.evaluate(goal, snapshot: snapshot, catalog: catalog, final: false).state == .pending)
        }
        let empty = try reading("[]")
        #expect(GoalTracker.pacedValue(goal, snapshot: empty, catalog: catalog) == 300)
        let complete = try reading(#"[{"itemID":1}]"#)
        #expect(GoalTracker.evaluate(goal, snapshot: complete, catalog: catalog, final: false).state == .achieved)
    }

    @MainActor @Test func missingFinalMetricsLeaveNoResultForTheStreak() throws {
        let snapshot = try decodeSnapshot(json: """
        {"gameData":{"gameTime":1200},"activePlayer":{"riotId":"local#1"},
         "allPlayers":[{"riotId":"local#1","team":"ORDER","scores":{"kills":0}}]}
        """)
        let session = GameSession(id: "test", startDate: sampleRecord().date, champion: "Jinx",
                                  role: .adc, rosterKey: "test", gameTime: 1200)
        for preset in GoalPreset.allCases {
            let goal = Goal(preset: preset, target: preset.defaultTarget)
            #expect(session.makeRecord(finalSnapshot: snapshot, goal: goal, catalog: nil).goalResult == nil)
        }
        let zero = goalSnapshot(time: 1200)
        let cs = Goal(preset: .csAt10, target: 70)
        #expect(session.makeRecord(finalSnapshot: zero, goal: cs, catalog: nil).goalResult?.state == .failed)
    }
}
