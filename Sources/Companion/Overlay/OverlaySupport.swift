import AppKit
import CompanionCore

/// Only window ownership, visibility and geometry are read. No window titles or pixels.
@MainActor
enum GameScreen {
    private static var tracker = GameDisplay()
    static var companionScreen: (() -> String?)?

    struct Area {
        let frame: NSRect
        let visible: NSRect
        var display: CGDirectDisplayID?
        var order = GameDisplay.Order()
    }

    static func displayID(_ screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    private static var screens: [GameDisplay.Screen] {
        NSScreen.screens.compactMap { screen in
            guard let id = displayID(screen) else { return nil }
            return GameDisplay.Screen(id: id, bounds: CGDisplayBounds(id))
        }
    }

    private static func processes(_ pid: pid_t?) -> Set<Int32> {
        if let pid { return [pid] }
        let workspace = NSWorkspace.shared
        if let front = workspace.frontmostApplication, TabWatcher.isGame(front) { return [front.processIdentifier] }
        return Set(workspace.runningApplications.compactMap { app -> Int32? in
            guard !app.isTerminated, TabWatcher.isGame(app) else { return nil }
            return app.processIdentifier
        })
    }

    private static func window(processes: Set<Int32>, screens: [GameDisplay.Screen],
                               order: inout GameDisplay.Order) -> GameDisplay.Window? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return nil }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let candidates = list.enumerated().compactMap { index, info -> GameDisplay.Window? in
            guard let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value else { return nil }
            if pid == ownPID, let number = (info[kCGWindowNumber as String] as? NSNumber)?.intValue {
                order.own[number] = index
                return nil
            }
            guard processes.isEmpty || processes.contains(pid),
                  (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue != 0,
                  let dict = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: dict as CFDictionary) else { return nil }
            return GameDisplay.Window(pid: pid, owner: info[kCGWindowOwnerName as String] as? String ?? "", bounds: frame, index: index)
        }
        let game = GameDisplay.window(candidates, processes: processes, screens: screens)
        order.bounds = game?.bounds
        order.game = game?.index
        return game
    }

    static func gameWindowBounds() -> CGRect? {
        var order = GameDisplay.Order()
        return window(processes: processes(nil), screens: screens, order: &order)?.bounds
    }

    static func gameDisplay(preferred: String, companion: String, processID: pid_t? = nil,
                            requireWindow: Bool = false) -> CGDirectDisplayID? {
        var order = GameDisplay.Order()
        return resolve(preferred: preferred, companion: companion, processID: processID,
                       requireWindow: requireWindow, order: &order)
    }

    private static func resolve(preferred: String, companion: String, processID: pid_t?,
                                requireWindow: Bool, order: inout GameDisplay.Order) -> CGDirectDisplayID? {
        let displays = screens
        let pids = processes(processID)
        let game = window(processes: pids, screens: displays, order: &order)
        if requireWindow && game == nil { return nil }
        var pointer: CGDirectDisplayID?
        if game == nil, let front = NSWorkspace.shared.frontmostApplication, pids.contains(front.processIdentifier) {
            let location = NSEvent.mouseLocation
            pointer = NSScreen.screens.first { $0.frame.contains(location) }.flatMap { displayID($0) }
        }
        let separate = UInt32(companion) == nil ? (companionScreen?() ?? companion) : companion
        return tracker.target(screens: displays, window: game, processes: pids,
                              preferred: preferred, companion: separate, pointer: pointer)
    }

    static func current(preferred: String = "", companion: String = "") -> Area {
        let primary = CGMainDisplayID()
        var order = GameDisplay.Order()
        let display = resolve(preferred: preferred, companion: companion, processID: nil,
                              requireWindow: false, order: &order)
            ?? screens.first(where: { $0.id != UInt32(companion) && $0.id == primary })?.id
            ?? screens.first(where: { $0.id != UInt32(companion) })?.id
            ?? primary
        var result = area(of: display)
        if let bounds = order.bounds,
           let window = GameDisplay.playArea(window: bounds, screen: result.frame,
                   primaryHeight: NSScreen.screens.first?.frame.height ?? CGDisplayBounds(CGMainDisplayID()).height),
           window != result.frame {
            let clipped = window.intersection(result.visible)
            if !clipped.isEmpty { result = Area(frame: window, visible: clipped, display: display) }
        }
        result.order = order
        return result
    }

    static func area(of screen: NSScreen) -> Area {
        guard let id = displayID(screen) else { return Area(frame: screen.frame, visible: screen.visibleFrame) }
        return area(of: id)
    }

    static func area(of display: CGDirectDisplayID) -> Area {
        // AppKit still uses its cached primary height while a full-screen mode change settles.
        let primaryHeight = NSScreen.screens.first?.frame.height ?? CGDisplayBounds(CGMainDisplayID()).height
        let b = CGDisplayBounds(display)
        let frame = NSRect(x: b.minX, y: primaryHeight - b.maxY, width: b.width, height: b.height)
        let screen = NSScreen.screens.first { displayID($0) == display && $0.frame == frame }
        // The visible frame can be empty for the first few ticks after a Space change.
        let visible = screen?.visibleFrame.intersection(frame) ?? frame
        return Area(frame: frame, visible: visible.isEmpty ? frame : visible, display: display)
    }
}

/// static preview data (`coordinator.overlaypreview()`), computed once off the main actor.
@MainActor
enum PreviewData {
    private static var cached: OverlayPreview?
    private static var loading: Task<OverlayPreview?, Never>?

    static func overlay() async -> OverlayPreview? {
        if let cached { return cached }
        let task = loading ?? Task.detached(priority: .userInitiated) { Coordinator.overlayPreview() }
        loading = task
        let value = await task.value
        cached = value
        loading = nil
        return value
    }

    /// a finished demo game for the death review preview: the preview moment's deaths and goal, with `win` as
    /// the result (nil: no result, shown as "game over").
    static func reviewRecord(win: Bool? = true) async -> GameRecord? {
        guard let p = await overlay() else { return nil }
        let champion = p.snapshot.me?.championID ?? "Jinx"
        // synthetic kill feed with a mix of causes: a gank by a smite jungler, a teamfight, a solo kill and a
        // death with no clear signal. champion names only, like real stored records.
        let me = champion
        var roster = [GameContext.Participant(champion: me, isMe: true, isAlly: true, spells: ["Heal", "Flash"], position: "BOTTOM")]
        roster += [("Lux", "UTILITY"), ("Ahri", "MIDDLE"), ("Ornn", "TOP"), ("Sejuani", "JUNGLE")].map {
            GameContext.Participant(champion: $0.0, isAlly: true, spells: $0.0 == "Sejuani" ? ["Smite", "Flash"] : ["Flash", "Ignite"], position: $0.1)
        }
        roster += [("Draven", "BOTTOM", false), ("Leona", "UTILITY", false), ("Zed", "MIDDLE", false),
                   ("Camille", "TOP", false), ("Lee Sin", "JUNGLE", true)].map {
            GameContext.Participant(champion: $0.0, isAlly: false, spells: $0.2 ? ["Smite", "Flash"] : ["Flash", "Heal"], position: $0.1)
        }
        let events: [GameContext.LoggedEvent] = [
            .init(id: 1, name: "ChampionKill", time: 252, killer: "Lee Sin", victim: me, assisters: ["Draven"]),
            .init(id: 2, name: "ChampionKill", time: 612, killer: "Draven", victim: "Lux", assisters: []),
            .init(id: 3, name: "ChampionKill", time: 618, killer: "Leona", victim: me, assisters: ["Draven", "Zed"]),
            .init(id: 4, name: "ChampionKill", time: 623, killer: "Zed", victim: "Ahri", assisters: []),
            .init(id: 5, name: "ChampionKill", time: 1_104, killer: "Zed", victim: me, assisters: []),
            .init(id: 6, name: "ChampionKill", time: 1_490, killer: "Minions", victim: me, assisters: []),
        ]
        let deaths = events.filter { $0.victim == me }.map {
            DeathEvent(id: $0.id, time: $0.time, killer: $0.killer, assisters: $0.assisters)
        }
        let context = GameContext(participants: roster, events: events,
                                  spikes: [.init(time: 1_020, champion: "Zed", detail: "2nd item: Serylda's Grudge")])
        return GameRecord(id: "preview-\(champion)", date: Date(), champion: champion, role: .adc, win: win,
                          goalResult: p.goalProgress, deaths: deaths,
                          durationSec: max(p.snapshot.gameData?.gameTime ?? 0, 1_712), isVoid: false, context: context)
    }
}

/// Shared Space and ordering policy for all nonactivating in-game windows.
@MainActor
class GamePanel: NSPanel {
    static var foregroundLevel: NSWindow.Level {
        .init(rawValue: min(Int(CGShieldingWindowLevel()) + 1, Int(CGWindowLevelForKey(.maximumWindow))))
    }

    func configureGamePanel(interactive: Bool = false) {
        level = GamePanel.foregroundLevel
        collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        ignoresMouseEvents = !interactive
        hasShadow = false
        isOpaque = false
        backgroundColor = .clear
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        animationBehavior = .none
        becomesKeyOnlyIfNeeded = true
    }
}
