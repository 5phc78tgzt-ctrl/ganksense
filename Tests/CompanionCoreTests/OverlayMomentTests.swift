import Testing
@testable import CompanionCore

@Test func overlayMomentPriority() {
    #expect(OverlayMoment.resolve(tab: true, dead: true, time: 12, starting: true) == .tab)
    #expect(OverlayMoment.resolve(tab: false, dead: true, time: 12, starting: true) == .dead)
    #expect(OverlayMoment.resolve(tab: false, dead: false, time: 89, starting: true) == .start)
    #expect(OverlayMoment.resolve(tab: false, dead: false, time: 90, starting: true) == .alive)
    #expect(OverlayMoment.alive.modules(.everything).isEmpty)
    #expect(!OverlayMoment.dead.modules(.standard).contains(.gold))
    #expect(OverlayMoment.tab.modules(.standard).contains(.gold))
    let order = OverlayModule.ordered([.gold, .gold])
    #expect(order.first == .gold)
    #expect(order.count == OverlayModule.allCases.count)
}

@Test func missingPartsConsumeEachOwnedCopyOnlyOnce() {
    let catalog = ItemCatalog(version: "test", items: [
        1: DDItem(id: 1, name: "Part", goldTotal: 100),
        2: DDItem(id: 2, name: "Upgrade", from: [1], goldTotal: 250),
        3: DDItem(id: 3, name: "Final", from: [2, 2], goldTotal: 600)
    ])
    #expect(ShoppingPlan.components(target: 3, catalog: catalog, inventory: [1]).map(\.cost) == [150, 250])
    #expect(ShoppingPlan.components(target: 3, catalog: catalog, inventory: [2, 1]).map(\.cost) == [150])
    #expect(ShoppingPlan.components(target: 3, catalog: catalog, inventory: [2, 2]).isEmpty)
}
