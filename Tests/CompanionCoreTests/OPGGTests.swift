import Testing
@testable import CompanionCore

@Test func parsesLiveJinxResponse() throws {
    let text = try #require(OPGGTestSupport.extractText(OPGGFixtures.jinxResponse))
    let (headers, root) = try OPGGParser.parse(text)
    let b = try #require(OPGGClient.build(from: root, headers: headers))
    #expect(b.core == [2523, 3085, 3031])
    #expect(b.boots == 3006)
    #expect(b.starter == [1086, 2003, 2003])
    // fourth then fifth options in order, deduped, without 3031 (already core).
    #expect(b.situational == [3036, 3033, 3026, 3072, 3139])
}

@Test func ranksAramAugmentsAndSkipsUnnamed() throws {
    let text = try #require(OPGGTestSupport.extractText(OPGGFixtures.augmentsResponse))
    let (headers, root) = try OPGGParser.parse(text)
    let list = OPGGClient.augments(from: root, headers: headers)
    // best performance first; the unnamed row is dropped; capped at five.
    #expect(list.map(\.id) == [1389, 1335, 1315, 1322, 1080])
    #expect(list.first?.name == "Hand of Baron")
}

@Suite(.serialized)
struct OPGGClientTests {
    let cacheDir = OPGGTestSupport.freshCacheDir()

    @Test func clientReturnsNilOnTimeout() async {
        OPGGStubProtocol.reset(.hang)
        let client = OPGGClient(session: OPGGTestSupport.makeSession(), cacheDir: cacheDir, patch: "16.23.1", timeout: 0.3)
        let start = ContinuousClock.now
        #expect(await client.baseBuild(championID: "Jinx", role: .adc) == nil)
        #expect(ContinuousClock.now - start < .seconds(3))
    }

    @Test func clientDoesNotCacheFailures() async {
        OPGGStubProtocol.reset(.respond(status: 500, body: ""))
        let client = OPGGClient(session: OPGGTestSupport.makeSession(), cacheDir: cacheDir, patch: "16.23.1")
        _ = await client.baseBuild(championID: "Jinx", role: .adc)
        _ = await client.baseBuild(championID: "Jinx", role: .adc)
        #expect(OPGGStubProtocol.requestCount() == 2)
    }

    @Test func aCachedBuildIsRefreshedAfterADayAndKeptWhenThatFails() async throws {
        OPGGStubProtocol.reset(.respond(status: 200, body: OPGGFixtures.jinxResponse))
        let client = OPGGClient(session: OPGGTestSupport.makeSession(), cacheDir: cacheDir, patch: "16.23.1")
        let build = try #require(await client.baseBuild(championID: "Jinx", role: .adc))
        #expect(await client.baseBuild(championID: "Jinx", role: .adc) == build)
        #expect(OPGGStubProtocol.requestCount() == 1)

        OPGGTestSupport.age(cacheDir, hours: 25)
        #expect(await client.baseBuild(championID: "Jinx", role: .adc) == build)
        #expect(OPGGStubProtocol.requestCount() == 2)

        OPGGTestSupport.age(cacheDir, hours: 25)
        OPGGStubProtocol.reset(.respond(status: 500, body: ""))
        #expect(await client.baseBuild(championID: "Jinx", role: .adc) == build)
        #expect(OPGGStubProtocol.requestCount() == 1)
    }

    @Test func nothingIsCachedWhileThePatchIsUnknown() async {
        OPGGStubProtocol.reset(.respond(status: 200, body: OPGGFixtures.jinxResponse))
        let client = OPGGClient(session: OPGGTestSupport.makeSession(), cacheDir: cacheDir, patch: "unknown")
        #expect(await client.baseBuild(championID: "Jinx", role: .adc) != nil)
        #expect(await client.baseBuild(championID: "Jinx", role: .adc) != nil)
        #expect(OPGGStubProtocol.requestCount() == 2)
        #expect(OPGGTestSupport.contents(cacheDir).isEmpty)
    }

    @Test func pruningKeepsTheNewestTwoPatches() {
        OPGGTestSupport.makeFolders(cacheDir, ["16.9.1", "16.10.1", "16.24.1", "notes"])
        PatchCache.prune(cacheDir)
        #expect(OPGGTestSupport.contents(cacheDir) == ["16.10.1", "16.24.1", "notes"])
    }
}
