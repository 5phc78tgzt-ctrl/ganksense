// foundation only, never testing: see coordinatortestsupport.swift.
import Foundation
@testable import CompanionCore

/// the bundled catalogs behind a real engine.
func bundledEngine() throws -> CounterBuildEngine {
    try CounterBuildEngine(catalog: ItemCatalog.decode(loadFixtureData("item_sr"), version: "t"),
                           champions: ChampionCatalog.decode(loadFixtureData("champion_all"), version: "t"))
}
