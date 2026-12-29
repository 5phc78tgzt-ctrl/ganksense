import AppKit
import Carbon.HIToolbox
import CompanionCore

/// Poll only enabled shortcuts during a foreground match. No event tap,
/// synthesized input or key history. Stop when another app takes focus.
///
/// "league's game window is frontmost" comes from `nsworkspace.frontmostapplication` (bundle id
/// `com.riotgames.leagueoflegends.gameclient`, or the `leagueoflegends` executable), kept current by the
/// workspace's app-activation notification, so polling stops the moment another app (or the client) comes forward.
///
/// hidden debug flag `--simulate-tab`: treats the game as frontmost and replaces the key state with a fixed
/// pattern (tab held 1.5 s of every 5 s, and a cmd-tab between), for checking the overlay without league.
@MainActor
final class TabWatcher {
    var onChange: ((Bool) -> Void)?
    var onMark: ((Crest, BuffMark) -> Void)?
    private var watchTab = false
    private var watchBuffs = false
    private var previousMark: Int?
    private(set) var held = false
    private var watchShop = false
    private var shop = ShopShortcut()
    var shopOpen: Bool { shop.open }
    var onShopChange: (() -> Void)?
    var onMarkLane: ((LaneMark) -> Void)?
    var onPointer: (() -> Void)?
    var onQuickCommand: ((QuickHUDShortcut.Command) -> Void)?
    var quickOpen: (() -> Bool)?
    private var quickKeys = QuickHUDShortcut()
    private var watchQuick = false

    func showShop() {
        shop.show(now: ProcessInfo.processInfo.systemUptime)
        onShopChange?()
    }
    private var lastLaneKey: Int?
    private var watchLane = false
    private var watchPointer = false

    private var timer: Timer?
    private var filter = TabHoldFilter()
    private var activationObserver: NSObjectProtocol?
    private let simulate = CommandLine.arguments.contains("--simulate-tab")
    private let simulationStart = Date()

    static let interval: TimeInterval = 0.05

    private(set) var gameFrontmost = false
    /// called when `gamefrontmost` changes, so the owner can re-evaluate the gate.
    var onFrontmostChange: (() -> Void)?

    init() {
        gameFrontmost = simulate || Self.isGame(NSWorkspace.shared.frontmostApplication)
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let isGame = Self.isGame(app)
            MainActor.assumeIsolated {
                guard let self, !self.simulate, isGame != self.gameFrontmost else { return }
                self.gameFrontmost = isGame
                self.onFrontmostChange?()
            }
        }
    }

    /// The overlay calls this on its regular live update, never on a background polling timer.
    func syncFrontmost() {
        gameFrontmost = simulate || Self.isGame(NSWorkspace.shared.frontmostApplication)
    }

    nonisolated static func isGame(_ app: NSRunningApplication?) -> Bool {
        guard let app else { return false }
        return LeagueProcessWatcher.kind(bundleID: app.bundleIdentifier,
                                         executable: app.executableURL?.lastPathComponent) == .game
    }

    /// starts or stops sampling. stopping drops the held state at once (reported through `onchange`).
    func setActive(_ active: Bool, tab: Bool, buffs: Bool, shopEnabled: Bool, lane: Bool, pointer: Bool, quick: Bool) {
        watchQuick = active && quick
        if !watchQuick { quickKeys = QuickHUDShortcut() }
        if watchTab != tab {
            watchTab = tab
            filter.reset()
            report(false)
        }
        watchBuffs = buffs
        if !active || !buffs { previousMark = nil }
        watchLane = active && lane
        watchPointer = active && pointer
        if !watchLane { lastLaneKey = nil }
        watchShop = active && shopEnabled
        if !watchShop { shop = ShopShortcut() }
        if active {
            guard timer == nil else { return }
            filter.reset()
            let t = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            t.tolerance = 0.01
            RunLoop.main.add(t, forMode: .common)
            timer = t
            AppLog.app.notice("Tab watch on")
        } else {
            guard let timer else { return }
            timer.invalidate()
            self.timer = nil
            filter.reset()
            AppLog.app.notice("Tab watch off")
            report(false)
        }
    }

    private func tick() {
        guard simulate || Self.isGame(NSWorkspace.shared.frontmostApplication) else {
            gameFrontmost = false
            onFrontmostChange?()
            return
        }
        if watchQuick && !simulate {
            let mods = CGEventSource.flagsState(.combinedSessionState)
                .intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift])
            let open = quickOpen?() == true
            let keys = [kVK_ANSI_Comma, kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4]
            let pressed = QuickHUDShortcut.Command.allCases.filter { command in
                (command == .menu || open) &&
                    CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(keys[command.rawValue]))
            }
            if let command = quickKeys.sample(pressed, modifiers: mods == [.maskCommand, .maskAlternate], open: open) {
                onQuickCommand?(command)
            }
        }
        // Typing in the settings window must not open shopping cards, toggle
        // the scoreboard or record a game mark. Resume on a fresh press.
        if quickOpen?() == true {
            filter.reset()
            report(false)
            return
        }
        if watchPointer && !simulate { onPointer?() }
        if watchLane && !simulate {
            let flags = CGEventSource.flagsState(.combinedSessionState)
            var key: Int?
            if flags.intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift]) == .maskAlternate {
                key = [kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_S, kVK_ANSI_H, kVK_ANSI_0].firstIndex {
                    CGEventSource.keyState(.combinedSessionState, key: CGKeyCode($0))
                }
            }
            if let key, lastLaneKey != key {
                let marks: [LaneMark] = [.top, .mid, .bot, .missing, .ward, .clear]
                onMarkLane?(marks[key])
            }
            lastLaneKey = key
        }
        if watchShop && !simulate {
            func down(_ key: Int) -> Bool {
                CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(key))
            }
            let flags = CGEventSource.flagsState(.combinedSessionState)
            let modified = !flags.intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift]).isEmpty
            let wasOpen = shop.open
            shop.sample(p: down(kVK_ANSI_P), escape: down(kVK_Escape),
                        enter: down(kVK_Return) || down(kVK_ANSI_KeypadEnter),
                        modified: modified, now: ProcessInfo.processInfo.systemUptime)
            if wasOpen != shop.open { onShopChange?() }
        }
        if watchBuffs && !simulate {
            let flags = CGEventSource.flagsState(.combinedSessionState)
            var key: Int?
            if flags.intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift]) == .maskAlternate {
                key = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4].firstIndex {
                    CGEventSource.keyState(.combinedSessionState, key: CGKeyCode($0))
                }
            }
            if let key, previousMark != key { onMark?(key % 2 == 0 ? .red : .blue, key < 2 ? .dropped : .collected) }
            previousMark = key
        }
        guard watchTab else { return }
        let (tabDown, modifierDown) = simulate ? simulatedSample() : Self.sample()
        report(filter.sample(tabDown: tabDown, modifierDown: modifierDown))
    }

    private func report(_ value: Bool) {
        guard value != held else { return }
        held = value
        onChange?(value)
    }

    /// reads only whether tab and the command/option/control modifiers are down right now.
    private static func sample() -> (tab: Bool, modifier: Bool) {
        let tab = CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(kVK_Tab))
        let flags = CGEventSource.flagsState(.combinedSessionState)
        let modifier = !flags.intersection([.maskCommand, .maskAlternate, .maskControl]).isEmpty
        return (tab, modifier)
    }

    /// 5 s cycle: tab held 1.0–2.5 s; cmd-tab (ignored) 3.5–4.0 s.
    private func simulatedSample() -> (tab: Bool, modifier: Bool) {
        let t = Date().timeIntervalSince(simulationStart).truncatingRemainder(dividingBy: 5)
        if t >= 1.0 && t < 2.5 { return (true, false) }
        if t >= 3.5 && t < 4.0 { return (true, true) }
        return (false, false)
    }
}
