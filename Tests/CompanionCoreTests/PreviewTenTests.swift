import Foundation
import Testing
@testable import CompanionCore

@Test func previewNineKeysCannotBindItemSlots() throws {
    let old = Data(#"{"shortcutKeys":{"Top":23,"Shop":35},"laneShortcuts":true}"#.utf8)
    let migrated = try JSONDecoder().decode(Settings.self,from:old)
    #expect(migrated.shortcutKeys["Top"] == nil)
    #expect(migrated.shortcutKeys["Shop"] == 35)
}

@Test func customGeometrySurvivesOnlyUntilReset() throws {
    var s = Settings()
    let h = HUDPlacement(x:0.9,y:0.1,scale:1.6)
    let room = CGRect(x:-1920,y:30,width:1920,height:1080)
    let key = s.layoutKey(display:2, area:room, mode:"SR", moment:.tab)
    s.hudLayouts[key] = ["nextBuy":h]
    #expect(key == s.layoutKey(display:2, area:room, mode:"SR", moment:.dead))
    s.splitMoments = true
    #expect(key != s.layoutKey(display:2, area:room, mode:"SR", moment:.dead))
    let point = h.origin(in:room, size:CGSize(width:400,height:125))
    #expect(room.contains(CGRect(origin:point,size:CGSize(width:400,height:125))))
    let loaded = try JSONDecoder().decode(Settings.self,from:JSONEncoder().encode(s))
    #expect(loaded.hudLayouts == s.hudLayouts)
    s.resetOverlay()
    #expect(s.hudLayouts.isEmpty && s.showGear)
}

@Test func gameLanguageNeverFollowsOperatingSystem() {
    #expect(UILanguage.game.resolve("de_DE") == "de")
    #expect(UILanguage.game.resolve("de-DE") == "de")
    #expect(UILanguage.game.resolve("ko_KR") == "en")
    #expect(UILanguage.game.resolve(nil) == "en")
    #expect(UILanguage.english.resolve("de_DE") == "en")
    #expect(UILanguage.german.resolve("en_US") == "de")
}

@Test func sharedMissingAndWardMarkersAreReversible() throws {
    var notes = LaneNotebook()
    var game = try loadSnapshot("allgamedata_midgame")
    notes.mark(.missingBot, now:10)
    notes.mark(.ward, now:10)
    game.gameData?.gameTime = 12
    func markers(_ value: inout LaneNotebook) -> [String] {
        value.guide(game,lead:nil,jungler:nil,objective:nil,support:false)?.notes ?? []
    }
    #expect(markers(&notes).contains { $0.contains("Bot") })
    notes.mark(.back, now:12)
    notes.mark(.wardGone, now:12)
    #expect(!markers(&notes).contains { $0.contains("Bot") || $0.contains("Ward marked") })
}

@Test func roleAdviceUsesVisibleOpponentAndNeverAssumesMissingRoles() throws {
    var game = try loadSnapshot("allgamedata_midgame")
    var delta = GoldLead(team:0,lane:-600,roles:[])
    let german = try #require(RoleAnalysis(game,lead:delta,language:"de"))
    #expect(german.matchup.contains("Draven"))
    #expect(german.summary.contains("Abstand"))
    #expect(german.matchup.contains("−600"))
    delta.lane = 600
    #expect(RoleAnalysis(game,lead:delta,language:"de")?.summary != german.summary)
    game.allPlayers[8].position = nil
    #expect(RoleAnalysis(game,lead:delta,language:"de")?.matchup.contains("Draven") == false)
    game.allPlayers[0].position = nil
    #expect(RoleAnalysis(game,lead:delta,language:"de") == nil)
}

@Test func spellsHaveLocaleIndependentArt() throws {
    let icons = try IconCatalog.decode(runes:Data("[]".utf8),
        spells:Data(#"{"data":{"SummonerHeal":{"name":"Heal","image":{"full":"SummonerHeal.png"}}}}"#.utf8),version:"16.24.1")
    #expect(icons.spellURL(name:"SummonerHeal")?.lastPathComponent == "SummonerHeal.png")
}

@Test func positionsUseTheGameWindowOnAnExternalMonitor() {
    let area = CGRect(x:-1600,y:120,width:1440,height:900)
    #expect(HUDPlacement.localMouse(CGPoint(x:-1540,y:980),in:area) == CGPoint(x:60,y:40))
    #expect(HUDPlacement.localMouse(CGPoint(x:240,y:980),in:area) == nil)
}

@Test func resettingHUDHonorsDownloadOptOut() {
    var s = Settings()
    s.artEnabled = false
    s.autoTFT = false
    s.useOPGG = false
    s.resetOverlay()
    #expect(!s.artEnabled && !s.autoTFT && !s.useOPGG)
}
