import Testing
@testable import CompanionCore

@Suite struct TiltGuardTests {
    @Test func noGamesNoNudge() {
        #expect(tilt([]).reason == nil)
    }

    @Test func lossesFromEarlierDaysAreNoStreak() {
        let day = 24.0 * 60
        let status = tilt([(5 * day, false), (10 * day, false), (15 * day, false)])
        #expect(status.reason == nil)
        #expect(status.currentLossStreak == 0)
    }

    @Test func lossesInThisSessionAreAStreak() {
        #expect(tilt([(40, false), (80, false), (120, false)]).reason == .lossStreak(3))
        // the third loss is from this morning, before a long break.
        #expect(tilt([(40, false), (80, false), (400, false)]).reason == nil)
        #expect(tilt([(40, false), (80, true), (120, false)]).currentLossStreak == 1)
    }

    @Test func playTimeCountsFromTheFirstGameOfTheSession() {
        #expect(tilt([(40, true), (80, false), (120, true), (160, true)]).reason == .longSession(hours: 160.0 / 60))
        #expect(tilt([(40, true), (80, false)]).reason == nil)
        // the last game ended over 45 minutes ago: the break is already taken.
        #expect(tilt([(80, true), (120, true), (160, true), (200, true)]).reason == nil)
    }
}
