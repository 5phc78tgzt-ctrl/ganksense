// foundation only, never testing: see coordinatortestsupport.swift.
import Foundation
@testable import CompanionCore

/// evaluates 30 minute games given by their start, in minutes before now.
func tilt(_ games: [(minutesAgo: Double, win: Bool)]) -> TiltStatus {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let matches = games.enumerated().map { i, g in
        MatchSummary(gameId: i, start: now.addingTimeInterval(-g.minutesAgo * 60), durationSec: 1800, queueId: 420,
                     win: g.win, championKey: 1, remake: false)
    }
    return TiltGuard.evaluate(matches: matches, now: now, settings: TiltSettings())
}
