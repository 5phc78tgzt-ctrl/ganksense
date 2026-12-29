/// when the in-game overlay is visible. hidden by default; shown while any reason holds.
public enum OverlayVisibility {
    /// A stalled feed keeps session data for recovery. Never draw the last snapshot as live.
    package enum Feed: Equatable { case inactive, stalled, frozen, live }

    package static func feed(phase: AppPhase, status: ConnectionState, snapshot: LiveGameSnapshot?, gap: Double? = nil) -> Feed {
        guard phase == .inGame else { return .inactive }
        if status != .connected {
            if let gap, (0..<3).contains(gap), TabGate.isActiveSnapshot(snapshot) { return .frozen }
            return .stalled
        }
        return TabGate.isActiveSnapshot(snapshot) ? .live : .inactive
    }

    package static func canPreview(phase: AppPhase, tftActive: Bool) -> Bool {
        guard !tftActive else { return false }
        switch phase {
        case .client(.champSelect), .client(.gameStart), .client(.inProgress), .client(.reconnect), .inGame:
            return false
        default:
            return true
        }
    }

    /// Suspend drawing only. A live match continues to consume alert events while the player switches apps.
    package static func isBackgroundGame(gameFrontmost: Bool, preview: Bool, demo: Bool) -> Bool {
        !gameFrontmost && !preview && !demo
    }

    /// The HUD can stay active for the whole game. A mode change must also
    /// bring the panels forward when neither the frame nor the alpha changed.
    package static func raisePanels(active: Bool, from: OverlayMoment, to: OverlayMoment,
                                    shopChanged: Bool = false) -> Bool {
        // Death and the scoreboard take precedence over shopping. The game
        // still changes its front window when the shop opens or closes.
        !active || from != to || shopChanged
    }

    /// AppKit considers a window visible even when another window obscures it.
    package static func needsFront(transition: Bool, moved: Bool, ordered: Bool,
                                   activeSpace: Bool, opaque: Bool, exposed: Bool) -> Bool {
        transition || moved || !ordered || !activeSpace || !opaque || !exposed
    }

    public static func shouldShow(tabHeld: Bool, boostActive: Bool, deadWithGold: Bool) -> Bool {
        tabHeld || boostActive || deadWithGold
    }
}

/// turns raw ~20 hz samples of the tab key into a steady "held" signal.
/// - tab with command, option or control down (cmd-tab app switching and the like) never counts, and that press
///   stays ignored until tab is released, even if the modifier is let go first.
/// - a fresh filter ignores a tab that is already down (held through the loading screen, or into an app
///   switch): only a press that starts while sampling counts.
/// - shows on the first down sample (no added latency); hides only after `releasesamples` consecutive up
///   samples, so a missed sample or key bounce does not flicker the overlay.
public struct TabHoldFilter: Sendable, Equatable {
    public static let releaseSamples = 2

    public private(set) var held = false
    private var suppressed = true
    private var upCount = 0

    public init() {}

    @discardableResult
    public mutating func sample(tabDown: Bool, modifierDown: Bool) -> Bool {
        if !tabDown {
            suppressed = false
            upCount += 1
            if upCount >= Self.releaseSamples { held = false }
            return held
        }
        upCount = 0
        if modifierDown { suppressed = true }
        if suppressed {
            held = false
        } else {
            held = true
        }
        return held
    }

    public mutating func reset() { self = TabHoldFilter() }
}

public enum TabGate {
    /// all of: the app is in game (not client, lobby, champ select, post-game or asleep); the live client api has
    /// a running game (a snapshot with game time > 0, so not the loading screen); league's game window is the
    /// frontmost app; and the setting is on.
    public static func isActive(phase: AppPhase, hasActiveSnapshot: Bool, gameFrontmost: Bool, enabled: Bool) -> Bool {
        guard enabled, gameFrontmost, hasActiveSnapshot else { return false }
        return phase == .inGame
    }

    /// a snapshot counts once the game clock runs (the live client api can answer during the loading screen).
    public static func isActiveSnapshot(_ snapshot: LiveGameSnapshot?) -> Bool {
        guard let snapshot, snapshot.hasLiveFeatures else { return false }
        return (snapshot.gameData?.gameTime ?? 0) > 0
    }
}

/// Both process discovery and foreground checks must recognize the same game, including
/// the spaced executable name seen in the window list. The launcher is never a gameplay window.
package enum LeagueProcess: Equatable, Sendable {
    case client, game, tft

    package static func identify(bundleID: String?, executable: String?) -> Self? {
        let id = bundleID?.lowercased()
        if id == "com.riotgames.league.teamfighttactics" || executable?.lowercased() == "tftclient-mac-shipping" { return .tft }
        if id == "com.riotgames.leagueoflegends.gameclient" { return .game }
        if id?.hasPrefix("com.riotgames.leagueoflegends.leagueclient") == true { return .client }
        switch executable?.lowercased() {
        case "leagueoflegends", "league of legends": return .game
        case "leagueclient", "leagueclientux": return .client
        default: return nil
        }
    }
}
