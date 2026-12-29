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
