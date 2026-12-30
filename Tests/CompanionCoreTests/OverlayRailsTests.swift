import Foundation
import Testing
@testable import CompanionCore

@Suite struct OverlayRailsTests {
    private func plan(_ cards: [OverlayModule], _ placements: [String: OverlayRail] = [:],
                      anchor: OverlayAnchor = .rightUpper, tab: Bool = true) -> OverlayRails {
        OverlayRails(cards: cards, placements: placements, anchor: anchor,
                     visible: .init(x: -1600, y: 120, width: 1600, height: 900),
                     requestedScale: 1, width: 260, padding: 14, scoreboard: tab, timer: false)
    }

    @Test func explicitPinsComeFirstAndEachStackKeepsItsOrder() {
        let p = plan([.shopping, .damage, .nextBuy, .goal], ["nextBuy": .main, "damage": .opposite])
        #expect(p.main.cards == [.nextBuy, .goal])
        #expect(p.opposite.cards == [.shopping, .damage])
        #expect(p.main.frame.minX > p.opposite.frame.maxX)
        #expect(p.main.frame.maxX <= 0)
        #expect(p.opposite.frame.minX >= -1600)
    }

    @Test func independentModesAndLegacyDefaults() throws {
        let s = try #require(decodeSettings(#"{"overlayScale":1.1,"aramRails":{"shopping":"opposite"}}"#))
        #expect(s.riftRails.isEmpty)
        #expect(!s.pinGoal)
        #expect(s.aramRails["shopping"] == .opposite)
        #expect(s.overlayPreset == .standard)
        #expect(decodeSettings(jsonString(s)) == s)
        #expect(OverlayModule.cards(forARAM: true, order: [.goal, .shopping]).first == .shopping)
        #expect(!OverlayModule.cards(forARAM: false, order: []).contains(.augments))
    }

    @Test func tabMovesCentralStackAndSingleAlertsUseOneEdge() {
        #expect(plan([.spike], anchor: .topCenter).main.anchor == .rightUpper)
        #expect(plan([.spike], anchor: .topCenter, tab: false).main.anchor == .topCenter)
        let p = plan([.spike], ["spike": .opposite], anchor: .leftUpper)
        #expect(p.main.frame.isEmpty)
        #expect(p.opposite.anchor == .rightUpper)
        #expect(p.opposite.cards == [.spike])
    }

    @Test func smallAndOffsetScreensKeepBothRailsVisible() {
        for anchor in OverlayAnchor.allCases {
            for (w, h) in [(640.0, 480.0), (1366.0, 768.0), (2560.0, 1440.0)] {
                let p = OverlayRails(cards: OverlayModule.allCases, placements: ["goal": .opposite],
                                     anchor: anchor, visible: .init(x: -w, y: -h, width: w, height: h),
                                     requestedScale: 1.3, width: 260, padding: 14, scoreboard: true, timer: true)
                #expect(p.main.scale == p.opposite.scale)
                #expect(!p.main.frame.intersects(p.opposite.frame))
                #expect(Set(p.main.cards + p.opposite.cards) == Set(OverlayModule.allCases))
                for stack in [p.main, p.opposite] {
                    #expect(stack.frame.minX >= -w && stack.frame.maxX <= 0.001)
                    #expect(stack.frame.minY >= -h && stack.frame.maxY <= 0.001)
                    #expect(stack.scale > 0)
                }
            }
        }
    }

    @Test func busySupportHudUsesOneScaleForBothSides() {
        let pins: [OverlayModule] = [.vision, .goal, .nextBuy, .pace, .jungler, .coaching]
        for tab in [true, false] {
            let normal = plan(pins, tab: tab)
            #expect(normal.main.scale == 1 && normal.opposite.scale == 1)
            let busy = OverlayRails(cards: OverlayModule.cards(forARAM: false, order: pins),
                                    placements: ["vision": .opposite, "jungler": .main], anchor: .rightUpper,
                                    visible: CGRect(x: 0, y: 0, width: 1600, height: 900),
                                    requestedScale: 1, width: 260, padding: 14, scoreboard: tab, timer: false, readable: true)
            #expect(busy.main.scale == busy.opposite.scale)
            #expect(busy.main.scale * 12 >= 11)
            #expect(busy.main.cards.contains(.jungler))
            #expect(busy.opposite.cards.contains(.vision))
            #expect(!busy.main.frame.intersects(busy.opposite.frame))
        }
    }

    @Test func shortDeathCardsReleaseSpaceForBothSides() {
        let cards = OverlayModule.cards(forARAM: false, order: [])
        func layout(_ sizes: [OverlayModule: Double]) -> OverlayRails {
            OverlayRails(cards: cards, placements: [:], anchor: .rightUpper,
                         visible: .init(x: 0, y: 0, width: 1920, height: 1080), requestedScale: 1.2,
                         width: 260, padding: 14, scoreboard: false, timer: false,
                         heights: sizes.mapValues { CGFloat($0) })
        }
        let full = layout([:])
        let trim = layout([.vision: 96, .defense: 78, .jungler: 44, .gold: 76])
        #expect(trim.main.scale > full.main.scale)
        #expect(trim.main.scale == trim.opposite.scale)
        #expect(trim.main.cards.contains(.jungler))
        #expect(Set(trim.main.cards + trim.opposite.cards) == Set(cards))
        #expect(layout([.vision: .nan, .gold: -1]) == full)
    }

    @Test func previewCountdownDoesNotMoveCardsAcrossTheScreen() {
        let cards = OverlayModule.cards(forARAM: false, order: [])
        let live = plan(cards)
        let preview = OverlayRails(cards: cards, placements: [:], anchor: .rightUpper,
                                   visible: .init(x: -1600, y: 120, width: 1600, height: 900),
                                   requestedScale: 1, width: 260, padding: 14, scoreboard: true, timer: true)
        #expect(live.main.cards == preview.main.cards)
        #expect(live.opposite.cards == preview.opposite.cards)
    }
}

@Test func companionDisplayNeverFallsBackOntoLeague() throws {
    let screens = ["laptop", "desktop", "other"]
    #expect(CompanionDisplay.target("", screens: screens, league: "desktop") == nil)
    #expect(CompanionDisplay.target("auto", screens: screens, league: "desktop") == "laptop")
    #expect(CompanionDisplay.target("other", screens: screens, league: "desktop") == "other")
    #expect(CompanionDisplay.target("desktop", screens: screens, league: "desktop") == nil)
    #expect(CompanionDisplay.target("auto", screens: ["laptop"], league: "laptop") == nil)
    #expect(CompanionDisplay.target("auto", screens: screens, league: nil) == nil)
    #expect(CompanionDisplay.target("disconnected", screens: screens, league: "laptop") == nil)
    let legacy = try #require(decodeSettings("{}"))
    #expect(legacy.companionDisplay.isEmpty && !legacy.buffShortcuts)
    var enabled = legacy
    enabled.companionDisplay = "auto"
    enabled.buffShortcuts = true
    enabled.heldSeconds = 135
    #expect(decodeSettings(jsonString(enabled)) == enabled)
}

@Test func autoJungleStaysOnTheRightAcrossTransitionsUnlessExplicitlyMoved() {
    for anchor in OverlayAnchor.allCases {
        for moment in [OverlayMoment.alive, .shop, .dead, .tab] {
            let cards = OverlayModule.ordered([]).filter { moment.modules(.everything).union([.vision, .jungler, .nextBuy]).contains($0) }
            let plan = OverlayRails(cards: cards, placements: [:], anchor: anchor,
                                    visible: .init(x: 0, y: 0, width: 1920, height: 1080),
                                    requestedScale: 1.2, width: 260, padding: 14, scoreboard: moment == .tab || moment == .shop, timer: false)
            let jungle = plan.main.cards.contains(.jungler) ? plan.main : plan.opposite
            #expect(jungle.cards.contains(.jungler))
            #expect(jungle.frame.minX >= 960)
            #expect(plan.main.scale == plan.opposite.scale)
        }
    }
    let custom = OverlayRails(cards: [.jungler], placements: ["jungler": .opposite], anchor: .rightUpper,
                              visible: .init(x: 0, y: 0, width: 1920, height: 1080), requestedScale: 1,
                              width: 260, padding: 14, scoreboard: false, timer: false)
    #expect(custom.opposite.cards == [.jungler] && custom.opposite.frame.maxX < 960)
}

@Test func switchingMomentsPreservesSidesScaleAndOrigins() throws {
    let displays = [CGRect(x: -2560, y: -350, width: 2560, height: 1440),
                    CGRect(x: 0, y: 120, width: 1366, height: 768)]
    for screen in displays {
        for preset in OverlayPreset.allCases {
            for aram in [false, true] {
                let all = OverlayModule.cards(forARAM: aram, order: [])
                let pins = OverlayModule.recommended.intersection(all)
                let reference = OverlayModule.layoutReference(preset: preset, pinned: pins, available: Set(all))
                #expect(reference.isSubset(of: Set(all)))
                for anchor in OverlayAnchor.allCases {
                    var prior: OverlayRails?
                    for moment in [OverlayMoment.alive, .tab, .shop, .dead, .shop, .alive] {
                        let needed = moment.modules(preset).union(pins)
                        let cards = all.filter { needed.contains($0) }
                        let rails = OverlayRails(cards: cards, placements: [:], anchor: anchor, visible: screen,
                                                 requestedScale: 1.4, width: 260, padding: 14,
                                                 scoreboard: moment == .tab || moment == .shop, timer: false,
                                                 reference: reference)
                        #expect(rails.main.scale == rails.opposite.scale)
                        #expect(Set(rails.main.cards + rails.opposite.cards) == Set(cards))
                        #expect(!rails.main.frame.intersects(rails.opposite.frame))
                        let right = anchor == .leftUpper ? rails.opposite : rails.main
                        #expect(right.cards.contains(.nextBuy) && right.frame.minX >= screen.midX)
                        if !aram { #expect(right.cards.contains(.jungler)) }
                        if let prior {
                            #expect(prior.main.scale == rails.main.scale)
                            for (old, new) in [(prior.main, rails.main), (prior.opposite, rails.opposite)] {
                                #expect(old.anchor == new.anchor)
                                #expect(Set(old.cards).intersection(cards).isSubset(of: new.cards))
                                if !old.cards.isEmpty && !new.cards.isEmpty {
                                    #expect(abs(old.frame.maxY - new.frame.maxY) < 0.001)
                                    #expect(old.frame.minX == new.frame.minX)
                                }
                            }
                        }
                        for stack in [rails.main, rails.opposite] {
                            #expect(stack.frame.isEmpty == stack.cards.isEmpty)
                            if !stack.frame.isEmpty { #expect(screen.insetBy(dx: -0.001, dy: -0.001).contains(stack.frame)) }
                        }
                        prior = rails
                    }
                }
            }
        }
    }
}

@Test func referenceRespectsOverridesWithoutCreatingEmptyWindows() {
    let ref: Set<OverlayModule> = [.nextBuy, .shopping, .jungler, .goal]
    let rails = OverlayRails(cards: [.nextBuy], placements: ["nextBuy": .opposite], anchor: .rightUpper,
                             visible: .init(x: 0, y: 0, width: 1600, height: 900), requestedScale: 1,
                             width: 260, padding: 14, scoreboard: true, timer: false, reference: ref)
    #expect(rails.main.frame.isEmpty)
    #expect(rails.opposite.cards == [.nextBuy])
    #expect(rails.opposite.frame.maxX < 800)
    #expect(rails.opposite.frame.height == 238 * rails.opposite.scale)
}
