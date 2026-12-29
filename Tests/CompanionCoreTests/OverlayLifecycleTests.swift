import Foundation
import Testing
@testable import CompanionCore

@Test func aStallHidesTheRetainedSnapshotUntilLiveRecovery() {
    let last = LiveGameSnapshot(gameData: GameData(gameMode: "CLASSIC", gameTime: 450, mapNumber: 11))
    let feed = [ConnectionState.connected, .unavailable, .waiting, .connected].map {
        OverlayVisibility.feed(phase: .inGame, status: $0, snapshot: last)
    }
    #expect(feed == [.live, .stalled, .stalled, .live])
    #expect(OverlayVisibility.feed(phase: .postGame, status: .unavailable, snapshot: last) == .inactive)
    #expect(OverlayVisibility.feed(phase: .inGame, status: .connected, snapshot: nil) == .inactive)
}

@Test func settingsPreviewsStopWhenEnteringADraftOrGame() {
    func allowed(_ phase: AppPhase) -> Bool {
        OverlayVisibility.canPreview(phase: phase, tftActive: false)
    }
    #expect(allowed(.asleep))
    #expect(allowed(.client(.lobby)))
    #expect(!allowed(.client(.champSelect)))
    #expect(!allowed(.client(.gameStart)))
    #expect(!allowed(.client(.inProgress)))
    #expect(!allowed(.client(.reconnect)))
    #expect(!allowed(.inGame))
    #expect(!OverlayVisibility.canPreview(phase: .client(.none), tftActive: true))
}

private struct EmptyOverlayAdvice: ChampSelectAdviceSource {
    func advice(championID: String, role: Role) async -> ChampionAdvice? { nil }
    func matchupTip(championID: String, championName: String, opponentID: String, opponentName: String,
                    role: Role) async -> MatchupTip? { nil }
}

@MainActor @Test func aRealSessionReplacesSampleAdviceBeforeTheBannerCloses() throws {
    let advisor = ChampSelectAdvisor()
    func sample() {
        advisor.showPreview(advice: ChampionAdvice(runes: nil), champion: "Ahri", role: .mid,
                            matchup: MatchupTip(verdict: .even, opponent: "Zed", tip: nil), championID: "Ahri")
    }
    sample()
    let snapshot = LiveGameSnapshot(gameData: GameData(gameMode: "CLASSIC", gameTime: 450, mapNumber: 11))
    advisor.inGame(snapshot, env: .init(source: nil, catalog: nil, enabled: false, sleep: { _ in }))
    #expect(advisor.myChampionID == nil && advisor.matchup == nil && advisor.advice == nil)

    sample()
    let (_, champions) = try #require(Coordinator.bundledCatalogs())
    advisor.champSelect(ChampSelectInfo(championKey: 222, role: .adc, isDraft: true),
                        env: .init(source: EmptyOverlayAdvice(), catalog: champions, enabled: true, sleep: { _ in }))
    advisor.endPreview()
    #expect(advisor.myChampionID == "Jinx")
    #expect(advisor.enemyName == nil && advisor.matchup == nil)
    advisor.reset()
}

@Test func enterInSearchDoesNotStealTheNextShopShortcut() {
    var shop = ShopShortcut()
    func key(_ time: Double, p: Bool = false, enter: Bool = false) {
        shop.sample(p:p,escape:false,enter:enter,modified:false,now:time)
    }
    key(0)
    key(1,p:true)
    key(2,enter:true)
    #expect(shop.open)
    key(3,p:true)
    #expect(!shop.open)
    key(4,enter:true)
    key(5)
    key(17,p:true)
    #expect(shop.open)
}

@Test func lossOfOnePollFreezesOnlyAnActivePlayerFrame() {
    let last = LiveGameSnapshot(gameData: GameData(gameMode:"CLASSIC",gameTime:450,mapNumber:11))
    for gap in [0.0,1.0,2.99] {
        #expect(OverlayVisibility.feed(phase:.inGame,status:.unavailable,snapshot:last,gap:gap) == .frozen)
    }
    #expect(OverlayVisibility.feed(phase:.inGame,status:.waiting,snapshot:last,gap:3) == .stalled)
    #expect(OverlayVisibility.feed(phase:.inGame,status:.waiting,snapshot:nil,gap:0) == .stalled)
    #expect(OverlayVisibility.feed(phase:.postGame,status:.waiting,snapshot:last,gap:1) == .inactive)
}

@Test func gameWindowConvertsCoreGraphicsBoundsOnSecondaryDisplays() {
    let frame = CGRect(x:-1920,y:0,width:1920,height:1080)
    let game = CGRect(x:-1800,y:80,width:1280,height:720)
    #expect(GameDisplay.playArea(window:game,screen:frame,primaryHeight:1080) == CGRect(x:-1800,y:280,width:1280,height:720))
    #expect(GameDisplay.playArea(window:game,screen:CGRect(x:0,y:0,width:1920,height:1080),primaryHeight:1080) == nil)
}

@Test func chatProtectionExpiresAndDoesNotCrossDeath() {
    var shop = ShopShortcut()
    func key(_ time: Double, p: Bool = false, enter: Bool = false) {
        shop.sample(p:p,escape:false,enter:enter,modified:false,now:time)
    }
    shop.updateDeath(false)
    key(0)
    key(1,enter:true)
    key(2,p:true)
    #expect(!shop.open)
    key(3)
    key(14,p:true)
    #expect(shop.open)
    shop.updateDeath(true)
    #expect(!shop.open)
    key(15,enter:true)
    shop.updateDeath(false)
    key(16,p:true)
    #expect(shop.open)
}
