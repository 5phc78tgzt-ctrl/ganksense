import AppKit
import Carbon.HIToolbox
import CompanionCore

/// Register just the menu chord and poll the remaining enabled controls
/// during a foreground match. No event tap,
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
    var modifiers: [String:HUDModifier] = [:]
    var onUnavailable: (([String]) -> Void)?
    private let marks = MarkRegistration()
    private(set) var held = false
    private var watchShop = false
    private var watchShopClick = false
    private var watchPins = false
    private var shopMonitor: Any?
    private var shopEnabledAt: TimeInterval = 0
    private var shop = ShopShortcut()
    var onShopClick: ((CGPoint) -> Void)?
    var shopOpen: Bool { shop.open }
    enum ShopTrigger: String {
        case key = "Shop key"
        case button = "Gold counter"
        case menu = "Shop now"
    }
    var onShopChange: ((ShopTrigger) -> Void)?
    var onMarkLane: ((LaneMark) -> Void)?
    var onPointer: (() -> Void)?
    var onQuickCommand: ((QuickHUDShortcut.Command) -> Void)?
    var quickOpen: (() -> Bool)?
    var onShortcutRegistration: ((HUDMenuShortcut, Bool) -> Void)?
    private let menuKey = HUDMenuRegistration()
    private var shortcut = HUDMenuShortcut.commandOptionComma
    private var quickKeys = QuickHUDShortcut()
    private var watchQuick = false

    func showShop(from trigger: ShopTrigger) {
        shop.show(now: ProcessInfo.processInfo.systemUptime)
        onShopChange?(trigger)
    }
    private var watchLane = false
    private var pointerMonitor: Any?
    var paused = false
    var bindings: [String: Int] = [:]
    func updateDeath(_ dead: Bool) { shop.updateDeath(dead) }

    isolated deinit {
        if let pointerMonitor { NSEvent.removeMonitor(pointerMonitor) }
        if let shopMonitor { NSEvent.removeMonitor(shopMonitor) }
        if let activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(activationObserver) }
        timer?.invalidate()
    }

    /// A short press can fall between two samples. Only supplement polling
    /// when macOS already permits observation. Do not register League's key.
    private func monitorShopKeys(_ enable: Bool) {
        if let shopMonitor {
            NSEvent.removeMonitor(shopMonitor)
            self.shopMonitor = nil
        }
        guard enable, !simulate, CGPreflightListenEventAccess() else { return }
        shopEnabledAt = ProcessInfo.processInfo.systemUptime
        shopMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, self.watchShop, !self.paused, !event.isARepeat,
                      event.timestamp >= self.shopEnabledAt, self.quickOpen?() != true,
                      Self.isGame(NSWorkspace.shared.frontmostApplication) else { return }
                let key: ShopShortcut.Key
                switch Int(event.keyCode) {
                case kVK_Escape: key = .escape
                case kVK_Return, kVK_ANSI_KeypadEnter: key = .enter
                case self.bindings["Shop"] ?? kVK_ANSI_P: key = .shop
                default: return
                }
                let modified = !event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
                let before = self.shop.open
                self.shop.press(key, modified: modified, timestamp: event.timestamp)
                if self.shop.open != before { self.onShopChange?(.key) }
            }
        }
    }

    private func monitorPointer(_ enable: Bool) {
        if !enable, let pointerMonitor {
            NSEvent.removeMonitor(pointerMonitor)
            self.pointerMonitor = nil
        } else if enable && pointerMonitor == nil {
            pointerMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                MainActor.assumeIsolated {
                    guard let self, !self.paused, self.quickOpen?() != true,
                          event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
                          Self.isGame(NSWorkspace.shared.frontmostApplication) else { return }
                    let keys = self.sample()
                    guard !keys.modifier else { return }
                    if self.watchPins, self.held, keys.tab {
                        self.onPointer?()
                    } else if self.watchShopClick, !self.held, !keys.tab {
                        // Use the event point even if the pointer has already moved.
                        // Quartz measures y downwards from the primary display.
                        if let point = event.cgEvent?.location, let top = NSScreen.screens.first?.frame.maxY {
                            self.onShopClick?(CGPoint(x: point.x, y: top - point.y))
                        } else {
                            self.onShopClick?(NSEvent.mouseLocation)
                        }
                    }
                }
            }
        }
    }

    private var timer: Timer?
    private var filter = TabHoldFilter()
    private var activationObserver: NSObjectProtocol?
    private let simulate = CommandLine.arguments.contains("--simulate-tab")
    private let simulationStart = Date()

    static let interval: TimeInterval = 1.0 / 60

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
    func setActive(_ active: Bool, tab: Bool, buffs: Bool, shopEnabled: Bool, shopClick: Bool,
                   lane: Bool, pointer: Bool, quick: Bool,
                   shortcut: HUDMenuShortcut) {
        watchQuick = active && quick
        if !watchQuick || self.shortcut != shortcut { quickKeys = QuickHUDShortcut() }
        self.shortcut = shortcut
        let requested = watchQuick && !simulate ? shortcut : nil
        if menuKey.requested != requested {
            menuKey.configure(requested) { [weak self] in
                guard let self, self.watchQuick, Self.isGame(NSWorkspace.shared.frontmostApplication) else { return }
                self.onQuickCommand?(.menu)
            }
            if let requested { onShortcutRegistration?(requested, menuKey.registered) }
        }
        if watchTab != tab {
            watchTab = tab
            filter.reset()
            report(false)
        }
        watchBuffs = active && buffs
        watchLane = active && lane
        watchPins = active && tab && pointer
        watchShopClick = active && shopEnabled && shopClick
        monitorPointer((watchPins || watchShopClick) && !simulate)
        let enabled = (watchBuffs ? HUDKeys.buffs : []) + (watchLane ? HUDKeys.lane : [])
        let keys = simulate ? [] : enabled.map {
            MarkRegistration.Chord(name:$0.name,code:bindings[$0.name] ?? $0.code,
                                   modifier:modifiers[$0.name] ?? .controlOption)
        }
        if marks.needsUpdate(keys) {
            let failures = marks.install(keys) { [weak self] name in
                guard let self, !self.paused, self.quickOpen?() != true,
                      Self.isGame(NSWorkspace.shared.frontmostApplication) else { return }
                if self.watchLane, let index = HUDKeys.lane.firstIndex(where:{ $0.name == name }) {
                    let values: [LaneMark] = [.top,.mid,.bot,.missing,.ward,.clear]
                    self.onMarkLane?(values[index])
                } else if self.watchBuffs, let i = HUDKeys.buffs.firstIndex(where:{ $0.name == name }) {
                    self.onMark?(i % 2 == 0 ? .red : .blue, i < 2 ? .dropped : .collected)
                }
            }
            onUnavailable?(failures)
        }
        if watchShop != (active && shopEnabled) {
            watchShop = active && shopEnabled
            monitorShopKeys(watchShop)
            if !watchShop { shop = ShopShortcut() }
        }
        if active {
            guard timer == nil else { return }
            filter.reset()
            let t = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            t.tolerance = 0.002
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
        guard !paused else { return }
        if watchQuick && !simulate {
            let mods = CGEventSource.flagsState(.combinedSessionState)
                .intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift])
            let open = quickOpen?() == true
            // A registered key is delivered even for taps between timer ticks.
            // Never handle it through both paths or the panel toggles twice.
            let fallback = !menuKey.registered
            let keys = [shortcut.keyCode, kVK_ANSI_R, kVK_ANSI_U, kVK_ANSI_T, kVK_ANSI_P]
            let pressed = QuickHUDShortcut.Command.allCases.filter { command in
                (command == .menu ? fallback : open) &&
                    CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(keys[command.rawValue]))
            }
            let modifiers = pressed.first == .menu
                ? shortcut.matches(command: mods.contains(.maskCommand), option: mods.contains(.maskAlternate),
                                   control: mods.contains(.maskControl), shift: mods.contains(.maskShift))
                : mods == [.maskCommand, .maskAlternate]
            if let command = quickKeys.sample(pressed, modifiers: modifiers, open: open) {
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
        if watchShop && !simulate {
            func down(_ key: Int) -> Bool {
                Self.keyDown(key)
            }
            let flags = CGEventSource.flagsState(.combinedSessionState)
            let modified = !flags.intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift]).isEmpty
            let wasOpen = shop.open
            shop.sample(p: down(bindings["Shop"] ?? kVK_ANSI_P), escape: down(kVK_Escape),
                        enter: down(kVK_Return) || down(kVK_ANSI_KeypadEnter),
                        modified: modified, now: ProcessInfo.processInfo.systemUptime)
            if wasOpen != shop.open { onShopChange?(.key) }
        }
        guard watchTab else { return }
        let (tabDown, modifierDown) = simulate ? simulatedSample() : sample()
        report(filter.sample(tabDown: tabDown, modifierDown: modifierDown))
    }

    private func report(_ value: Bool) {
        guard value != held else { return }
        held = value
        onChange?(value)
    }

    /// reads only whether tab and the command/option/control modifiers are down right now.
    // No character collection. A fullscreen game can target the HID state directly.
    private static func keyDown(_ code:Int) -> Bool {
        CGEventSource.keyState(.combinedSessionState,key:CGKeyCode(code)) ||
        CGEventSource.keyState(.hidSystemState,key:CGKeyCode(code))
    }

    private func sample() -> (tab: Bool, modifier: Bool) {
        let tab = Self.keyDown(bindings["Scoreboard"] ?? kVK_Tab)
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

private extension HUDMenuShortcut {
    var keyCode: Int { self == .commandOptionComma ? kVK_ANSI_Comma : kVK_ANSI_G }

    var carbonModifiers: UInt32 {
        UInt32(optionKey | (self == .controlOptionG ? controlKey : cmdKey))
    }
}

/// One system shortcut while League is in front. Stop reserving it on
/// deactivation, loading, disconnect, disabling the feature or changing keys.
@MainActor
private final class HUDMenuRegistration {
    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var press = HUDMenuPress()
    private var action: (() -> Void)?
    private(set) var requested: HUDMenuShortcut?
    var registered: Bool { key != nil }

    isolated deinit {
        if let key { UnregisterEventHotKey(key) }
        if let handler { RemoveEventHandler(handler) }
    }

    func configure(_ binding: HUDMenuShortcut?, action: @escaping () -> Void) {
        if let key { UnregisterEventHotKey(key) }
        key = nil
        self.action = nil
        press.reset()
        requested = binding
        guard let binding else { return }

        if handler == nil {
            var events = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                          EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
            let result = InstallEventHandler(GetApplicationEventTarget(), hudMenuEvent, 2, &events,
                                             Unmanaged.passUnretained(self).toOpaque(), &handler)
            guard result == noErr else { return }
        }
        let id = EventHotKeyID(signature: 0x47534844, id: press.registration) // GSHD
        let result = RegisterEventHotKey(UInt32(binding.keyCode), binding.carbonModifiers, id,
                                         GetApplicationEventTarget(), 0, &key)
        if result == noErr { self.action = action } else { key = nil }
    }

    func receive(id: UInt32, down: Bool) {
        if press.receive(id: id, down: down, foreground: registered && TabWatcher.isGame(NSWorkspace.shared.frontmostApplication)) {
            action?()
        }
    }
}

/// Application-target Carbon callbacks run on the main event loop.
private func hudMenuEvent(_ next: EventHandlerCallRef?, _ event: EventRef?, _ context: UnsafeMutableRawPointer?) -> OSStatus {
    guard let event, let context else { return OSStatus(eventNotHandledErr) }
    var key = EventHotKeyID(signature: 0, id: 0)
    let result = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                   nil, numericCast(MemoryLayout<EventHotKeyID>.size), nil, &key)
    guard result == noErr, key.signature == 0x47534844 else { return OSStatus(eventNotHandledErr) }
    let receiver = Unmanaged<HUDMenuRegistration>.fromOpaque(context).takeUnretainedValue()
    let id = key.id
    let down = GetEventKind(event) == UInt32(kEventHotKeyPressed)
    MainActor.assumeIsolated { receiver.receive(id: id, down: down) }
    return OSStatus(noErr)
}

enum HUDKeys {
    typealias Binding = (name: String, code: Int)
    static let buffs: [Binding] = [("Red drop", kVK_ANSI_R), ("Blue drop", kVK_ANSI_B),
                                   ("Red collected", kVK_ANSI_V), ("Blue collected", kVK_ANSI_N)]
    static let lane: [Binding] = [("Top", kVK_ANSI_T), ("Mid", kVK_ANSI_M), ("Bot", kVK_ANSI_Y),
                                  ("Missing", kVK_ANSI_S), ("Ward", kVK_ANSI_H), ("Clear marks", kVK_ANSI_C)]
    static let all: [Binding] = [("Scoreboard", kVK_Tab), ("Shop", kVK_ANSI_P)] + buffs + lane + [("TFT page", kVK_ANSI_T)]
    // Physical macOS virtual key codes (HIToolbox/Events.h). No text or event stream recorded.
    static let keys: [Binding] = [("Tab", kVK_Tab), ("Space", kVK_Space)] +
        Array(zip("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789".map(String.init),
                  [0,11,8,2,14,3,5,4,34,38,40,37,46,45,31,35,12,15,1,17,32,9,13,7,16,6,29,18,19,20,21,23,22,26,28,25]))
        .map { (name: $0.0, code: $0.1) }
}

extension HUDModifier {
    var carbon: UInt32 {
        switch self {
        case .controlOption: UInt32(controlKey | optionKey)
        case .commandShift: UInt32(cmdKey | shiftKey)
        case .commandOption: UInt32(cmdKey | optionKey)
        case .controlShift: UInt32(controlKey | shiftKey)
        case .option: UInt32(optionKey)
        }
    }
    var flags: CGEventFlags {
        switch self {
        case .controlOption: [.maskControl,.maskAlternate]
        case .commandShift: [.maskCommand,.maskShift]
        case .commandOption: [.maskCommand,.maskAlternate]
        case .controlShift: [.maskControl,.maskShift]
        case .option: .maskAlternate
        }
    }
}

extension HUDKeys {
    static func label(_ key:Binding, _ settings:AppSettings) -> String {
        let code = settings.shortcutKeys[key.name] ?? key.code
        let prefix = ["Shop","Scoreboard"].contains(key.name) ? "" : settings.modifier(for:key.name).rawValue
        return prefix + (keys.first { $0.code == code }?.name ?? "?")
    }
}

/// A single application handler receives only the explicitly registered chords.
/// Rebuild on settings/focus changes. Do not silently fall back to a game key.
@MainActor private final class MarkRegistration {
    struct Chord: Equatable { let name:String; let code:Int; let modifier:HUDModifier }
    private var current = [Chord]()
    private var targets = [UInt32:String]()
    private var refs = [EventHotKeyRef]()
    private var serial: UInt32 = 0
    private var held = Set<UInt32>()
    private var handler:EventHandlerRef?
    private var callback:((String) -> Void)?
    isolated deinit {
        for ref in refs { UnregisterEventHotKey(ref) }
        if let handler { RemoveEventHandler(handler) }
    }
    func needsUpdate(_ chords:[Chord]) -> Bool { current != chords }
    func install(_ chords:[Chord], action:@escaping (String)->Void) -> [String] {
        for ref in refs { UnregisterEventHotKey(ref) }
        targets.removeAll()
        held.removeAll()
        refs.removeAll()
        current = chords
        callback = action
        guard !chords.isEmpty else { return [] }
        if handler == nil {
            var types = [EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed)),
                         EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyReleased))]
            let rc = InstallEventHandler(GetApplicationEventTarget(), markEvent, 2, &types,
                                         Unmanaged.passUnretained(self).toOpaque(),&handler)
            guard rc == noErr else { return chords.map(\.name) }
        }
        var failed = [String]()
        for chord in chords {
            guard !AppSettings.numbers.contains(chord.code),
                  chords.filter({ $0.code == chord.code && $0.modifier == chord.modifier }).count == 1
            else { failed.append(chord.name); continue }
            serial &+= 1
            var ref:EventHotKeyRef?
            let id = EventHotKeyID(signature:0x47534D4B,id:serial)
            guard RegisterEventHotKey(UInt32(chord.code),chord.modifier.carbon,id,GetApplicationEventTarget(),0,&ref) == noErr,
                  let ref else { failed.append(chord.name); continue }
            refs.append(ref)
            targets[serial] = chord.name
        }
        return failed
    }
    func receive(_ id:UInt32, down:Bool) {
        guard down else { held.remove(id); return }
        guard let name = targets[id], held.insert(id).inserted else { return }
        callback?(name)
    }
}

private func markEvent(_ next:EventHandlerCallRef?,_ event:EventRef?,_ context:UnsafeMutableRawPointer?) -> OSStatus {
    guard let event, let context else { return OSStatus(eventNotHandledErr) }
    var key = EventHotKeyID(signature:0,id:0)
    guard GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),
                            nil,numericCast(MemoryLayout<EventHotKeyID>.size),nil,&key) == noErr,
          key.signature == 0x47534D4B else { return OSStatus(eventNotHandledErr) }
    let id = key.id
    let receiver = Unmanaged<MarkRegistration>.fromOpaque(context).takeUnretainedValue()
    let down = GetEventKind(event) == UInt32(kEventHotKeyPressed)
    MainActor.assumeIsolated { receiver.receive(id, down:down) }
    return noErr
}
