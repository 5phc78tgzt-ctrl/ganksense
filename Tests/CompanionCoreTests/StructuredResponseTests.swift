import Testing
@testable import CompanionCore

@Test func structuredProviderResponseIsKeptWhenThereIsNoCompactClassPayload() throws {
    let body = #"""
    {"result":{"structuredContent":{"data":{"core_items":[{"ids":[2523,3085,3031]}],
      "summoner_spells":{"ids":[4,14]},"weak_counters":[{"champion_id":1,"champion_name":"Annie","win_rate":0.54,"play":354}]}}}}
    """#
    let text = try #require(OPGGTestSupport.extractText(body))
    let parsed = try OPGGParser.parse(text)
    #expect(OPGGClient.build(from: parsed.root, headers: parsed.headers)?.core == [2523, 3085, 3031])
    let advice = try #require(OPGGClient.advice(from: parsed.root, headers: parsed.headers))
    #expect(advice.counters.first?.name == "Annie" && advice.spellNames == ["Flash", "Ignite"])
}
