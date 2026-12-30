import Foundation
@testable import CompanionCore

func payload(_ string: String) -> Data { Data(string.utf8) }

actor DelayedReviewClient: PostGameSource {
    var calls = 0

    func result(for record: GameRecord, championKey: Int) async -> ClientResult? {
        .init(gameID: 1337, championKey: championKey, queue: 420, role: .adc, win: true,
              score: Scoreline(kills: 6, deaths: 2, assists: 3, cs: 182))
    }

    func timeline(for game: ClientResult) async -> TimelineResult? {
        calls += 1
        if calls < 2 { return nil }
        return TimelineResult(cs: [10: 69])
    }

    func rankedResult(for game: ClientResult) async -> RankedResult? {
        RankedResult(tier: "GOLD", division: "I", points: 51, change: 20)
    }
}
