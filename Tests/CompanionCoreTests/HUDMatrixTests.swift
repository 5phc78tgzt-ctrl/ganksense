import Foundation
import Testing
@testable import CompanionCore

@Test func quietLaneSmallShopAndBoundedDeathAreDifferentFromEverything() {
    #expect(OverlayMoment.tab.modules(.standard).count <= 6)
    #expect(OverlayMoment.tab.modules(.everything) == Set(OverlayModule.allCases))
    #expect(OverlayMoment.dead.modules(.everything).count <= 4)
    #expect(OverlayMoment.shop.modules(.standard) == [.shopping,.nextBuy])
    #expect(OverlayModule.recommended == [.nextBuy,.jungler])
    #expect(OverlayModule.timers.automaticRail(anchor:.rightUpper) == .main)
}

@Test func firstSpawnsAndDeadlinesAreModeSpecific() throws {
    var game = try loadSnapshot("allgamedata_midgame")
    var timer = BuffTimers()
    game.events = []
    func read(_ mode: String,_ t: Double) -> [String:String] {
        game.gameData?.gameMode = mode
        game.gameData?.gameTime = t
        return Dictionary(uniqueKeysWithValues:timer.readings(game,settings:Settings()).map { ($0.label,$0.clock) })
    }
    #expect(read("CLASSIC",275)["Dragon"] == "0:25")
    #expect(read("CLASSIC",300)["Dragon"] == "up")
    #expect(read("CLASSIC",1190)["Baron"] == "0:10")
    #expect(read("SWIFTPLAY",720)["Baron"] == "up")
    #expect(read("SWIFTPLAY",900)["Elder"] == "up")
    #expect(read("SWIFTPLAY",900)["Dragon"] == nil)
    game.events = [.init(id:1,name:"DragonKill",time:365),.init(id:2,name:"DragonKill",time:688)]
    #expect(read("SWIFTPLAY",890)["Elder"] == "0:10")
    #expect(read("SWIFTPLAY",890)["Dragon"] == nil)
    timer.mark(.red,.camp,at:400)
    #expect(read("SWIFTPLAY",402)["Red camp"] == "4:28")
    #expect(read("CLASSIC",402)["Red camp"] == "4:58")
    #expect(read("KIWI",410).isEmpty)
}

@Test func readableRailKeepsSafeAreaAcrossDisplays() {
    for (width,height) in [(1440.0,900.0),(1512,982),(1920,1080),(2560,1440),(3440,1440)] {
        let area = CGRect(x:0,y:0,width:width,height:height)
        let rails = OverlayRails(cards:[.damage,.gold,.nextBuy,.jungler,.timers],placements:[:],anchor:.rightUpper,
                                 visible:area,requestedScale:0.65,width:260,padding:12,scoreboard:true,timer:false,
                                 readable:true)
        #expect(rails.main.scale * 12 >= 11 && rails.opposite.scale * 11 >= 10)
        #expect(rails.opposite.frame.maxY <= height * 0.86 + 16)
        #expect(rails.opposite.frame.minY >= height * 0.42 - 16)
    }
}

@Test func alertSlotHonorsCooldownExpiryAndPollingGap() throws {
    var game = try loadSnapshot("allgamedata_midgame")
    var alerts = HUDAlerts()
    func sample(_ time: Double, _ clock: Int) -> String? {
        game.gameData?.gameTime = time
        return alerts.update(game,timers:[.init(label:"Dragon",seconds:clock,pickup:false)],
                             parts:[],spikes:[],jungle:nil,skills:[])?.text
    }
    #expect(sample(239,61) == nil)
    #expect(sample(240,60)?.hasPrefix("Dragon in 60s") == true)
    #expect(sample(247,53) == nil)
    #expect(sample(250,25) == nil)
    #expect(sample(280,0) == nil)
}

@Test func explicitPinsTakePriorityAndCountAgainstTheLimit() {
    let list = OverlayMoment.shop.cards(preset:.standard,ordered:[.shopping,.nextBuy],pins:[.goal],
                                        available:Set(OverlayModule.allCases),custom:[:],alert:false)
    #expect(list == [.goal,.shopping])
}
