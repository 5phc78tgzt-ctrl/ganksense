import Foundation
import Testing
@testable import CompanionCore

private let laptop = GameDisplay.Screen(id: 1, bounds: CGRect(x: 0, y: 0, width: 1440, height: 900))
private let external = GameDisplay.Screen(id: 2, bounds: CGRect(x: -2560, y: -350, width: 2560, height: 1440))

@Test func gameFollowsProcessWhenFullScreenOwnerIsMissing() throws {
    let displays = [laptop, external]
    let windows: [GameDisplay.Window] = [
        .init(pid: 17, owner: "League of Legends", bounds: laptop.bounds),
        .init(pid: 41, owner: "LeagueofLegends", bounds: CGRect(x: 0, y: 0, width: 400, height: 330)),
        .init(pid: 41, owner: "", bounds: external.bounds)
    ]
    let window = try #require(GameDisplay.window(windows, processes: [41], screens: displays))
    #expect(window.bounds == external.bounds)
    #expect(GameDisplay.window(windows, processes: [71], screens: displays) == nil)
    var routing = GameDisplay()
    func destination(_ window: GameDisplay.Window?, _ pid: Int32 = 41, preferred: String = "") -> UInt32? {
        routing.target(screens: displays, window: window, processes: [pid],
                       preferred: preferred, companion: "auto", pointer: 1)
    }
    #expect(destination(window) == 2)
    #expect(destination(nil) == 2)
    #expect(destination(nil, preferred: "1") == 1)
    #expect(destination(nil, preferred: "999") == 2)
    #expect(destination(nil, 99) == 1)
    #expect(destination(window) == 2)
    #expect(destination(windows[1]) == 1)
}

@Test func displayFallbackAvoidsCompanionAndForgetsRemovedScreens() {
    var routing = GameDisplay()
    let screens = [laptop, external]
    let game = GameDisplay.Window(pid: 44, owner: "LeagueofLegends", bounds: external.bounds)
    #expect(routing.target(screens: screens, window: nil, processes: [44],
                           preferred: "", companion: "1", pointer: 1) == 2)
    #expect(routing.target(screens: screens, window: game, processes: [44],
                           preferred: "", companion: "2", pointer: 1) == 2)
    #expect(routing.target(screens: [laptop], window: nil, processes: [44],
                           preferred: "2", companion: "1", pointer: nil) == 1)
    #expect(routing.target(screens: screens, window: nil, processes: [44],
                           preferred: "", companion: "", pointer: nil) == nil)
}

@Test func shopUsesFreshPressAndIgnoresChatAndModifiers() {
    var filter = ShopShortcut()
    func sample(_ p: Bool = false, esc: Bool = false, enter: Bool = false,
                modified: Bool = false, now: Double = 1) -> Bool {
        filter.sample(p: p, escape: esc, enter: enter, modified: modified, now: now)
        return filter.open
    }
    #expect(!sample(true))
    #expect(!sample())
    #expect(!sample(true, modified: true))
    #expect(!sample(true))
    #expect(!sample(enter: true))
    #expect(!sample(true))
    #expect(!sample(enter: true))
    #expect(sample(true))
    #expect(sample(true))
    #expect(sample())
    #expect(!sample(true))
    #expect(!sample())
    #expect(sample(true))
    #expect(!sample(esc: true))
    #expect(sample(true))
    #expect(sample(now: 20.99))
    #expect(!sample(now: 21))
    #expect(!sample(enter: true))
    #expect(!sample(esc: true))
    #expect(sample(true))
}

@Test func shopCoexistsWithDeathAndTab() {
    func moment(tab: Bool = false, dead: Bool = false) -> OverlayMoment {
        .resolve(tab: tab, dead: dead, time: 23, starting: true, shop: true)
    }
    #expect(moment() == .shop)
    #expect(moment(dead: true) == .dead)
    #expect(moment(tab: true, dead: true) == .tab)
    for preset in OverlayPreset.allCases {
        #expect(moment().modules(preset).contains(.nextBuy))
        #expect(moment().modules(preset).contains(.shopping))
        #expect(moment(dead: true).modules(preset).contains(.shopping))
    }
}

@Test func overlaySettingsMigrateAndKeepDisplayAndShopChoice() throws {
    var s = try JSONDecoder().decode(Settings.self, from: Data("{}".utf8))
    #expect(s.gameDisplay.isEmpty && s.showShopOverlay)
    s.gameDisplay = "2"
    s.showShopOverlay = false
    let restored = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(s))
    #expect(restored.gameDisplay == "2" && !restored.showShopOverlay)
}

@Test func deathSignalsIgnoreMissingHealthAndOtherPlayers() throws {
    func game(_ signal: String) throws -> LiveGameSnapshot {
        try decodeSnapshot(json: """
        {"gameData":{"mapNumber":11,"gameMode":"CLASSIC","gameTime":216},
         "activePlayer":{"riotId":"local#1"},
         "allPlayers":[{"riotId":"local#1","team":"ORDER",\(signal)},
                       {"riotId":"enemy#2","team":"CHAOS","isDead":true,"respawnTimer":20}]}
        """)
    }
    for signal in [#""isDead":false,"respawnTimer":4.1"#, #""respawnTimer":"4.1""#,
                   #""isDead":"true""#, #""isDead":1"#] {
        let s = try game(signal)
        #expect(s.localPlayerDead)
    }
    var s = try game(#""isDead":false,"respawnTimer":"inf","scores":{"deaths":1}"#)
    #expect(!s.localPlayerDead)
    s.activePlayer?.championStats = ChampionStats(maxHealth: 0, currentHealth: 0)
    #expect(!s.localPlayerDead)
    s.activePlayer?.championStats = ChampionStats(maxHealth: 900, currentHealth: 0)
    #expect(s.localPlayerDead)
    s.activePlayer?.championStats?.currentHealth = 400
    #expect(!s.localPlayerDead)
    s.activePlayer = nil
    #expect(!s.localPlayerDead)
}

@Test func deathCardMatchesConflictingRosterFlagsAndDisappearsOnRespawn() throws {
    var game = try decodeSnapshot(json: """
    {"gameData":{"mapNumber":11,"gameMode":"CLASSIC","gameTime":216},
     "activePlayer":{"riotId":"local#1","currentGold":2020.5},
     "allPlayers":[{"riotId":"local#1","team":"ORDER","isDead":false,"respawnTimer":4.1},
                   {"riotId":"enemy#2","team":"CHAOS"}]}
    """)
    let info = try #require(MatchInsights(game))
    #expect(info.dead && info.respawnSeconds == 5 && info.gold == 2020)
    #expect(info.alive == "Alive   Us 0  ·  Them 1")
    for preset in OverlayPreset.allCases {
        #expect(OverlayMoment.shop.modules(preset).contains(.insights))
    }
    game.allPlayers[0].isDead = false
    game.allPlayers[0].respawnTimer = 0
    #expect(MatchInsights(game)?.dead == false)
}

@Test func companionFollowsOneForegroundTabHoldWithoutChangingManualSelection() {
    var keys = TabHoldFilter()
    func page(_ phase: AppPhase = .inGame, automatic: Bool = true, connected: Bool = true) -> CompanionDisplay.Page {
        CompanionDisplay.page(phase: phase, connected: connected, automatic: automatic,
                              details: true, tabHeld: keys.held)
    }
    keys.sample(tabDown: false, modifierDown: false)
    #expect(page() == .overview)
    #expect(page(automatic: false) == .details)
    keys.sample(tabDown: true, modifierDown: true)
    #expect(page() == .overview)
    keys.sample(tabDown: false, modifierDown: false)
    keys.sample(tabDown: true, modifierDown: false)
    #expect(page() == .scoreboard)
    #expect(page(automatic: false) == .scoreboard)
    #expect(page(.client(.champSelect)) == .overview)
    #expect(page(connected: false) == .overview)
    for _ in 0..<TabHoldFilter.releaseSamples { keys.sample(tabDown: false, modifierDown: false) }
    #expect(page() == .overview)
    #expect(page(automatic: false) == .details)
}

@Test func persistentCardsReassertOrderOnBothEdgesOfTheTabHold() {
    for resting in [OverlayMoment.alive, .shop, .dead, .start] {
        #expect(OverlayVisibility.raisePanels(active: true, from: resting, to: .tab))
        #expect(OverlayVisibility.raisePanels(active: true, from: .tab, to: resting))
        #expect(OverlayVisibility.raisePanels(active: false, from: resting, to: resting))
        #expect(!OverlayVisibility.raisePanels(active: true, from: resting, to: resting))
    }
    #expect(OverlayVisibility.raisePanels(active: true, from: .alive, to: .dead))
    #expect(OverlayVisibility.raisePanels(active: true, from: .alive, to: .shop))
    for moment in [OverlayMoment.dead, .tab] {
        #expect(OverlayVisibility.raisePanels(active: true, from: moment, to: moment, shopChanged: true))
        #expect(!OverlayVisibility.raisePanels(active: true, from: moment, to: moment, shopChanged: false))
    }
}

@Test func coveredAndTransparentHUDWindowsRecoverWithoutAVisibilityToggle() {
    func needsFront(transition: Bool = false, moved: Bool = false, ordered: Bool = true,
                    space: Bool = true, opaque: Bool = true, exposed: Bool = true) -> Bool {
        OverlayVisibility.needsFront(transition: transition, moved: moved, ordered: ordered,
                                     activeSpace: space, opaque: opaque, exposed: exposed)
    }
    #expect(!needsFront())
    #expect(needsFront(exposed: false))
    #expect(needsFront(ordered: false))
    #expect(needsFront(transition: true))
    #expect(needsFront(moved: true))
    #expect(needsFront(space: false))
    #expect(needsFront(opaque: false))
}

@Test func restoreHUDPreservesMonitorsLayoutAndExtraPins() throws {
    var settings = Settings(overlayEnabled: false, overlayCorner: .leftUpper,
                            showJunglerLine: false, showWhileHoldingTab: false)
    settings.companionDisplay = "1"
    settings.gameDisplay = "2"
    settings.persistentCards = [.goal, .pace, .damage]
    settings.riftRails = ["damage": .opposite]
    let saved = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(settings))
    #expect(!saved.overlayEnabled && !saved.showWhileHoldingTab)
    settings.restoreGameHUD()
    #expect(settings.overlayEnabled && settings.showWhileHoldingTab && settings.showJunglerLine)
    #expect(settings.persistentCards == [.vision, .jungler, .nextBuy, .goal, .pace, .damage])
    #expect(settings.companionDisplay == "1" && settings.gameDisplay == "2")
    #expect(settings.overlayCorner == .leftUpper && settings.riftRails == saved.riftRails)
    let restored = settings
    settings.restoreGameHUD()
    #expect(settings == restored)
}

@Test func windowOrderDistinguishesCoveredPanelsFromMissingData() {
    var order = GameDisplay.Order()
    order.own = [9: 2, 14: 6]
    #expect(order.position(of: 9) == .unknown)
    order.game = 5
    #expect(order.position(of: 9) == .above)
    #expect(order.position(of: 14) == .behind)
    #expect(order.position(of: 16) == .missing)
    order.game = 0
    #expect(order.position(of: 9) == .behind)
    order.game = 7
    #expect(order.position(of: 14) == .above)
}

@Test func quickSettingsWaitForAFreshChordAndGateCommandsOnThePanel() {
    var keys = QuickHUDShortcut()
    func sample(_ pressed: [QuickHUDShortcut.Command], mods: Bool = true, open: Bool = false) -> QuickHUDShortcut.Command? {
        keys.sample(pressed, modifiers: mods, open: open)
    }
    #expect(sample([.menu]) == nil)
    #expect(sample([]) == nil)
    #expect(sample([.menu], mods: false) == nil)
    #expect(sample([.menu]) == nil)
    #expect(sample([]) == nil)
    #expect(sample([.restore]) == nil)
    #expect(sample([]) == nil)
    #expect(sample([.menu]) == .menu)
    #expect(sample([.menu], open: true) == nil)
    #expect(sample([]) == nil)
    #expect(sample([.restore, .overlay], open: true) == nil)
    for command in QuickHUDShortcut.Command.allCases {
        #expect(sample([]) == nil)
        #expect(sample([command], open: true) == command)
        #expect(sample([command], open: true) == nil)
    }
    keys = QuickHUDShortcut()
    #expect(sample([.menu]) == nil)
}

@Test func quickSettingRoundTripAndPinDependencies() throws {
    var settings = try JSONDecoder().decode(Settings.self, from: Data("{}".utf8))
    #expect(settings.quickHUD)
    settings.quickHUD = false
    settings.persistentCards = []
    settings.showJunglerLine = false
    settings.showGoldLead = false
    settings.togglePin(.jungler)
    settings.togglePin(.gold)
    settings.togglePin(.pace)
    #expect(settings.showJunglerLine && settings.showGoldLead && settings.pinPace)
    settings.togglePin(.pace)
    #expect(!settings.pinPace)
    let loaded = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(settings))
    #expect(!loaded.quickHUD && loaded.persistentCards == [.jungler, .gold])
}

@Test func quickShopIsBoundedAndEscapableEvenWhenChatDetectionLostSync() {
    var shop = ShopShortcut()
    func key(_ enter: Bool = false, escape: Bool = false, at time: Double) {
        shop.sample(p: false, escape: escape, enter: enter, modified: false, now: time)
    }
    key(at: 0)
    key(true, at: 1)
    key(at: 1.1)
    shop.show(now: 2)
    key(at: 21.9)
    #expect(shop.open)
    key(at: 22)
    #expect(!shop.open)
    shop.show(now: 23)
    key(escape: true, at: 24)
    #expect(!shop.open)
}

@Test func delayedDeathFlagClearsHeldBuffAndUsesRecapWithoutLosingPickup() throws {
    var game = try decodeSnapshot(json: """
    {"gameData":{"mapNumber":11,"gameMode":"CLASSIC","gameTime":606},
     "activePlayer":{"riotId":"local#1","championStats":{"maxHealth":1400,"currentHealth":0}},
     "allPlayers":[{"riotId":"local#1","team":"ORDER","isDead":false,"scores":{"deaths":1}},
                   {"riotId":"enemy#2","championName":"Vi","team":"CHAOS"}]}
    """)
    game.events = [.init(id: 1, name: "ChampionKill", time: 605, killer: "enemy#2", victim: "local#1")]
    #expect(game.localPlayerDead && game.me?.isDead == false)
    var timers = BuffTimers()
    timers.mark(.red, .collected, at: 555)
    timers.mark(.blue, .dropped, at: 603)
    let readings = timers.readings(game, settings: Settings())
    #expect(!readings.contains(where: { $0.label == "Red held" }))
    #expect(readings.first?.clock == "3:57")
    let tip = CoachingTip.select(game, lead: nil, pace: nil, threat: nil, matchup: nil, spike: nil, suggestion: nil)
    #expect(tip?.title.contains("Vi") == true)
    game.activePlayer?.championStats?.currentHealth = 1400
    #expect(!game.localPlayerDead)
    #expect(!timers.readings(game, settings: Settings()).contains(where: { $0.label == "Red held" }))
}

@Test func shortcutChoicesPersistAndRejectExtraModifiers() throws {
    #expect(decodeSettings("{}")?.hudMenuShortcut == .commandOptionComma)
    #expect(decodeSettings(#"{"hudMenuShortcut":"unknown"}"#)?.hudMenuShortcut == .commandOptionComma)
    #expect(Set(HUDMenuShortcut.allCases.map(\.label)).count == HUDMenuShortcut.allCases.count)
    for shortcut in HUDMenuShortcut.allCases {
        var settings = Settings()
        settings.hudMenuShortcut = shortcut
        #expect(decodeSettings(jsonString(settings))?.hudMenuShortcut == shortcut)
        let control = shortcut == .controlOptionG
        #expect(shortcut.matches(command: !control, option: true, control: control, shift: false))
        #expect(!shortcut.matches(command: !control, option: false, control: control, shift: false))
        #expect(!shortcut.matches(command: !control, option: true, control: control, shift: true))
        #expect(!shortcut.matches(command: true, option: true, control: true, shift: false))
    }
}

@Test func systemShortcutFiresOnceAndIgnoresOldEventsOnRefocus() {
    var key = HUDMenuPress()
    func receive(id: UInt32, down: Bool, foreground: Bool) -> Bool {
        key.receive(id: id, down: down, foreground: foreground)
    }
    key.reset()
    let old = key.registration
    #expect(receive(id: old, down: true, foreground: true))
    #expect(!receive(id: old, down: true, foreground: true))
    #expect(!receive(id: old, down: false, foreground: true))
    #expect(receive(id: old, down: true, foreground: true))
    key.reset()
    let new = key.registration
    #expect(!receive(id: old, down: true, foreground: true))
    #expect(!receive(id: new, down: true, foreground: false))
    #expect(!receive(id: new, down: false, foreground: false))
    #expect(receive(id: new, down: true, foreground: true))
    #expect(!receive(id: old, down: false, foreground: true))
    #expect(!receive(id: new, down: true, foreground: true))
}

@Test func resetOverlayRestoresAllOverlayFieldsOnly() {
    var expected = Settings(goalTargets: ["csat10": 86], useOPGG: false, launchAtLogin: true, fullscreenTipShown: true)
    expected.checkForUpdates = false
    expected.notifyMatchFound = false
    expected.autoAccept = true
    var edited = expected
    edited.gameDisplay = "external"
    edited.companionDisplay = "auto"
    edited.persistentCards = [.goal, .pace, .coaching, .shopping]
    edited.riftOrder = [.goal]
    edited.aramOrder = [.damage]
    edited.riftRails = ["goal": .opposite]
    edited.aramRails = ["damage": .main]
    edited.overlayScale = 1.5
    edited.overlayCorner = .leftUpper
    edited.overlayPreset = .everything
    edited.overlayEnabled = false
    edited.quickHUD = false
    edited.hudMenuShortcut = .controlOptionG
    edited.laneShortcuts = true
    edited.showWhileHoldingTab = false
    edited.showJunglerLine = false
    edited.showShopOverlay = false
    edited.wardAllRoles = true
    edited.clickToPin = false
    edited.highlightLaneEvents = false
    edited.showGoldLead = false
    edited.showObjectiveTimers = false
    edited.buffShortcuts = true
    edited.pickupSeconds = 120
    edited.heldSeconds = 150
    edited.campSeconds = 240
    edited.bannerStyle = .slim
    edited.resetOverlay()
    #expect(edited == expected)
    #expect(decodeSettings(jsonString(edited)) == expected)
}
