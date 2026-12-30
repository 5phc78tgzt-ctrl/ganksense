import Testing
@testable import CompanionCore

struct MenuBarStateTests {
    @Test func queueAndReadyCheckHaveIndependentGlyphsAndLabels() {
        // The badge can still be fading out when a new icon needs to appear.
        let phases: [AppPhase] = [.inGame, .postGame, .client(.matchmaking), .client(.readyCheck),
                                  .client(.matchmaking), .client(.champSelect), .asleep]
        let icons = phases.map(MenuBarState.init)
        #expect(icons == [.inGame, .client, .queue, .matchFound, .queue, .client, .asleep])
        #expect(icons[2].accessibilityLabel.contains("searching for a match"))
        #expect(icons[3].accessibilityLabel.contains("match found"))
    }

    @Test func motionFollowsPhaseAndDisplayConditions() {
        for state in MenuBarState.allCases {
            let expected: MenuBarState.Animation? = switch state {
            case .queue: .queueLook
            case .inGame: .gamePulse
            default: nil
            }
            #expect(state.animation(visible: true, screensAsleep: false, reduceMotion: false) == expected)
            #expect(state.animation(visible: false, screensAsleep: false, reduceMotion: false) == nil)
            #expect(state.animation(visible: true, screensAsleep: true, reduceMotion: false) == nil)
            #expect(state.animation(visible: true, screensAsleep: false, reduceMotion: true) == nil)
        }
    }
}
