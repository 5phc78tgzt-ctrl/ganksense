import Foundation
import Testing
@testable import CompanionCore

private func jinx(_ engine: CounterBuildEngine, slots: [Int: String]) throws -> LiveGameSnapshot {
    let items = try slots.map { slot, name in
        PlayerItem(itemID: try #require(engine.catalog.item(named: name)).id, slot: slot)
    }
    return LiveGameSnapshot(
        activePlayer: ActivePlayer(summonerName: "Me", currentGold: 3000),
        allPlayers: [
            Player(championName: "Jinx", team: .order, items: items, summonerName: "Me", position: "BOTTOM"),
            Player(championName: "Zed", team: .chaos, summonerName: "Enemy", position: "MIDDLE"),
        ],
        gameData: GameData(gameMode: "CLASSIC", gameTime: 2100, mapNumber: 11))
}

private let build = [0: "Infinity Edge", 1: "Phantom Dancer", 2: "Lord Dominik's Regards", 3: "Bloodthirster",
                     4: "Yun Tal Wildarrows"]

@Suite struct FullInventoryTests {
    @Test func exhaustedOnlineCoreFallsBackToAnUnownedPurchaseWhileDead() throws {
        let engine = try bundledEngine()
        var game = try jinx(engine, slots: [0: "Infinity Edge", 1: "Berserker's Greaves"])
        game.allPlayers[0].isDead = true
        game.allPlayers.removeLast()
        let core = game.allPlayers[0].items[0].itemID
        let short = BaseBuild(champion: "Jinx", role: .adc, starter: [], core: [core], boots: nil,
                              situational: [], source: .opgg, patch: "test")
        let buy = try #require(engine.suggest(snapshot: game, base: short, previous: nil))
        #expect(buy.next.id != core)
    }

    @Test func fiveItemsAndBootsFillTheInventory() throws {
        let engine = try bundledEngine()
        var slots = build
        slots[5] = "Berserker's Greaves"
        #expect(engine.suggest(snapshot: try jinx(engine, slots: slots), base: nil, previous: nil) == nil)
    }

    @Test func bootsOutsideTheItemSlotsLeaveRoomForASixthItem() throws {
        let engine = try bundledEngine()
        var slots = build
        slots[8] = "Berserker's Greaves"
        #expect(engine.suggest(snapshot: try jinx(engine, slots: slots), base: nil, previous: nil) != nil)
    }

    @Test func startersAndComponentsStillGetReplaced() throws {
        let engine = try bundledEngine()
        var slots = build
        slots[4] = "Doran's Blade"
        slots[5] = "Berserker's Greaves"
        #expect(engine.suggest(snapshot: try jinx(engine, slots: slots), base: nil, previous: nil) != nil)
    }
}

@Suite struct ReviewBuildTests {
    @Test func noFirstCoreHealCutAndNoEarlyComponentFromNamesAlone() throws {
        let engine = try bundledEngine()
        for champion in ["Jinx", "Ahri"] {
            var game = try jinx(engine, slots: [0:"Doran's Blade"])
            game.allPlayers[0].championName = champion
            game.gameData?.gameTime = 180
            game.allPlayers.removeLast()
            for name in champion == "Jinx" ? ["Samira","Nami"] : ["Aatrox","Samira","Soraka"] {
                game.allPlayers.append(Player(championName: name, team: .chaos, summonerName: name))
            }
            let ranked = engine.ranked(snapshot: game, base: nil)
            #expect(!ranked.isEmpty)
            #expect(!ranked.contains { engine.classifier.categories($0.item.id).contains(.antiHeal) })
        }
    }

    @Test func allyCoverageReducesNeedAndCarryKeepsItsBoots() throws {
        let e = try bundledEngine()
        var game = try jinx(e, slots: [0:"Infinity Edge"])
        for name in ["Samira","Draven","Aatrox","Jinx"] {
            game.allPlayers.append(Player(championName: name, team: .chaos, summonerName: name))
        }
        let first = try #require(e.context(snapshot: game, base: nil))
        #expect(e.ranked(first).first(where: \.isBoots)?.item.name == "Berserker's Greaves")
        game.allPlayers.append(Player(championName: "Lux", team: .order, items: [.init(itemID:3916)], summonerName: "ally"))
        let covered = try #require(e.context(snapshot: game, base: nil))
        #expect(covered.need[.antiHeal] == (first.need[.antiHeal] ?? 0) * 0.4)
    }

    @Test func flatPenetrationAndModeOnlyItemsAreExcluded() throws {
        let e = try bundledEngine()
        #expect(!e.classifier.categories(3142).contains(.armorPen))
        #expect(!e.classifier.categories(4645).contains(.magicPen))
        #expect(e.classifier.categories(3036).contains(.armorPen))
        #expect(e.classifier.categories(3135).contains(.magicPen))
        let extra = DDItem(id: 667101, name:"Other mode")
        #expect(ItemCatalog(version:"t",items:[extra.id:extra]).shopItems.isEmpty)
        var game = try jinx(e, slots:[0:"Trinity Force"])
        game.allPlayers[0].championName = "Darius"
        game.allPlayers[1].championName = "Sion"
        game.allPlayers[1].items = [.init(itemID:3075),.init(itemID:3742)]
        game.gameData?.gameTime = 900
        let base = BaseBuild(champion:"Darius",role:.top,starter:[],core:[3078,3053],boots:nil,situational:[],source:.opgg,patch:"t")
        let answers = e.ranked(snapshot: game, base: base).filter { $0.answered.contains { $0.category == .armorPen } }
        #expect(!answers.isEmpty)
        #expect(!answers.contains { $0.item.description.contains("Lethality") })
    }

    @Test func upgradedBootsCannotBeBoughtAgainAndConflictingItemsAreExclusive() throws {
        let e = try bundledEngine()
        let game = try jinx(e, slots:[0:"Gunmetal Greaves", 1:"Black Cleaver"])
        let ranked = e.ranked(snapshot: game, base:nil)
        #expect(!ranked.contains { $0.isBoots })
        #expect(!ranked.contains { $0.item.id == 3036 })
    }

    @Test @MainActor func questBootsKeepValueUntilASaleOrRoleChange() throws {
        let engine = try bundledEngine()
        var game = try jinx(engine, slots:[0:"Berserker's Greaves"])
        let session = GameSession(id:"test", startDate:.now, champion:"Jinx", role:.adc, rosterKey:"x",gameTime:900)
        session.ingest(game, gameTime:900, catalog:engine.catalog)
        let baseline = GoldLead.compute(snapshot:game, catalog:engine.catalog)
        let before = try #require(game.me)
        game.allPlayers[0].items = []
        session.ingest(game, gameTime:901, catalog:engine.catalog)
        let next = try #require(session.lastSnapshot)
        let me = try #require(next.me)
        #expect(GoldLead.compute(snapshot:next,catalog:engine.catalog) == baseline)
        #expect(PaceSample.reading(next,me:me,catalog:engine.catalog).gold == PaceSample.reading(game,me:before,catalog:engine.catalog).gold)
        #expect(GoalTracker.totalGold(next,me:me,catalog:engine.catalog) == GoalTracker.totalGold(game,me:before,catalog:engine.catalog))
        #expect(!engine.ranked(snapshot:next,base:nil).contains { $0.isBoots })
        game.allPlayers[0] = before
        session.ingest(game,gameTime:902,catalog:engine.catalog)
        game.allPlayers[0].items = []
        game.activePlayer?.currentGold = 3770
        session.ingest(game,gameTime:903,catalog:engine.catalog)
        #expect(session.lastSnapshot?.me?.items.isEmpty == true)
    }

    @Test func oneBudgetAndRecipeOrder() throws {
        let e = try bundledEngine()
        let parts = ShoppingPlan.components(target:3033, catalog:e.catalog, inventory:[])
        #expect(ShoppingPlan.affordable(parts, gold:2050).map(\.id) == [3035,1018])
        #expect(ShoppingPlan.affordable(parts, gold:800).map(\.id) == [3123])
        #expect(ShoppingPlan.affordable(parts, gold:0).isEmpty)
        let tied = [ItemRef(id:1,name:"a",cost:50),ItemRef(id:2,name:"b",cost:50),ItemRef(id:3,name:"c",cost:100)]
        #expect(ShoppingPlan.affordable(tied, gold:100).map(\.id) == [1,2])
    }

    @Test func curatedGroupsResolveAndComponentRequiresEvidence() throws {
        let engine = try bundledEngine()
        for ids in CounterBuildEngine.uniqueGroups.values {
            for id in ids { #expect(engine.catalog.item(id) != nil) }
        }
        var game = try jinx(engine,slots:[0:"Doran's Blade"])
        game.allPlayers[1].championName = "Samira"
        game.allPlayers.append(Player(championName:"Nami",team:.chaos,summonerName:"Healer"))
        #expect(engine.suggest(snapshot:game,base:nil,previous:nil)?.optionalComponent == nil)
        game.allPlayers[2].scores.kills = 1
        #expect(engine.suggest(snapshot:game,base:nil,previous:nil)?.optionalComponent?.id == 3123)
    }
}

@Test func importedBuildCannotForceDefensiveBootsOrFirstCoreHealCut() throws {
    let e = try bundledEngine()
    var game = try jinx(e, slots:[:])
    let base = BaseBuild(champion:"Jinx", role:.adc, starter:[1055], core:[3033,3031],
                         boots:3047, situational:[], source:.opgg, patch:"t")
    #expect(e.ranked(snapshot:game,base:base).first(where: \.isBoots)?.item.id == 3006)
    game.gameData?.gameTime = 45
    #expect(e.suggest(snapshot:game,base:base,previous:nil)?.then?.id == 3031)
    #expect(ItemClassifier.classify(DDItem(id:3033,name:"Sterbliche Mahnung")).contains(.antiHeal))
}
