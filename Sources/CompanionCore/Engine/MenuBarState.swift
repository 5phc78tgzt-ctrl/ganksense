/// The current League phase owns the glyph, independently of any badge still fading out.
package enum MenuBarState: CaseIterable, Hashable, Sendable {
    case asleep, client, queue, matchFound, inGame

    package init(_ phase: AppPhase) {
        switch phase {
        case .asleep: self = .asleep
        case .client(.matchmaking): self = .queue
        case .client(.readyCheck): self = .matchFound
        case .client, .postGame: self = .client
        case .inGame: self = .inGame
        }
    }

    package var accessibilityLabel: String {
        switch self {
        case .asleep: "\(AppInfo.name), League closed"
        case .client: "\(AppInfo.name), League open"
        case .queue: "\(AppInfo.name), searching for a match"
        case .matchFound: "\(AppInfo.name), match found"
        case .inGame: "\(AppInfo.name), in game"
        }
    }

    package enum Animation: Equatable, Sendable {
        case queueLook, gamePulse
    }

    package func animation(visible: Bool, screensAsleep: Bool, reduceMotion: Bool) -> Animation? {
        guard visible, !screensAsleep, !reduceMotion else { return nil }
        switch self {
        case .queue: return .queueLook
        case .inGame: return .gamePulse
        case .asleep, .client, .matchFound: return nil
        }
    }
}
