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

extension OPGGClientTests {
    @Test func probeIgnoresCacheAndRejectsAnUnusableResponse() async throws {
        OPGGStubProtocol.reset(.respond(status: 200, body: OPGGFixtures.jinxResponse))
        let client = OPGGClient(session: OPGGTestSupport.makeSession(), cacheDir: cacheDir, patch: "16.23.1")
        _ = try #require(await client.baseBuild(championID: "Jinx", role: .adc))
        #expect(await client.testConnection())
        #expect(OPGGStubProtocol.requestCount() == 2)
        OPGGStubProtocol.reset(.respond(status: 200, body: #"{"result":{"content":[{"text":"no data"}]}}"#))
        #expect(await !client.testConnection())
        #expect(OPGGStubProtocol.requestCount() == 1)
    }
}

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

extension OPGGClientTests {
    @MainActor @Test func activityDistinguishesRepliesHitsAndStaleFallbacks() async {
        let activity = ProviderActivity()
        let client = OPGGClient(session: OPGGTestSupport.makeSession(), cacheDir: cacheDir,
                                patch: "16.23.1", activity: activity)
        OPGGStubProtocol.reset(.respond(status: 200, body: OPGGFixtures.jinxResponse))
        _ = await client.baseBuild(championID: "Jinx", role: .adc)
        _ = await client.baseBuild(championID: "Jinx", role: .adc)
        OPGGTestSupport.age(cacheDir, hours: 30)
        OPGGStubProtocol.reset(.respond(status: 429, body: "Sensitive"))
        #expect(await client.baseBuild(championID: "Jinx", role: .adc) != nil)
        await activity.flushEvents()
        #expect(activity.entries.map(\.message) == [
            "Items · ADC · HTTP 200 · usable",
            "Items · ADC · cache hit · usable",
            "Items · ADC · HTTP 429 · request failed",
            "Items · ADC · cache fallback · usable"
        ])
        #expect(activity.summary == "2 requests · 2 cache hits · HTTP 429")
        #expect(activity.failed)
        #expect(!activity.report.contains("Sensitive"))
    }

    @MainActor @Test func activityExplainsMissingAdviceAndRedactsPrivateData() async {
        let activity = ProviderActivity()
        let client = OPGGClient(session: OPGGTestSupport.makeSession(), cacheDir: cacheDir,
                                patch: "16.23.1", activity: activity)
        OPGGStubProtocol.reset(.respond(status: 200, body:
            #"{"result":{"structuredContent":{"data":{"summoner_spells":{"ids":[4,14]}}}}}"#))
        _ = await client.advice(championID: "PrivateChampion", role: .mid)
        await activity.flushEvents()
        #expect(activity.entries.last?.message.contains("no runes · spells · no skills · 0 counters") == true)
        OPGGStubProtocol.reset(.respond(status: 200, body: #"{"result":{"content":[{"text":"Private malformed content"}]}}"#))
        _ = await client.championPool(gameName: "PrivateName", tagLine: "PrivateTag", region: "PrivateRegion")
        await activity.flushEvents()
        #expect(activity.entries.last?.message == "Scout pool · HTTP 200 · could not parse reply")
        #expect(activity.failed)
        OPGGStubProtocol.reset(.respond(status: 200, body: #"{"result":{"structuredContent":{"data":{}}}}"#))
        _ = await client.matchupTip(championID: "PrivateChampion", championName: "PrivateName",
                                    opponentID: "PrivateOther", opponentName: "PrivateOther", role: .mid)
        await activity.flushEvents()
        #expect(activity.entries.last?.message == "Matchup · MID · HTTP 200 · no usable recommendations")
        OPGGStubProtocol.reset(.respond(status: 200, body: #"{"error":{"message":"Private"}} "#))
        _ = await client.augments(championKey: 123456)
        await activity.flushEvents()
        #expect(activity.entries.last?.message == "ARAM augments · HTTP 200 · provider error or missing content")
        #expect(activity.summary.contains("3 unusable replies"))
        OPGGStubProtocol.reset(.respond(status: 200, body: OPGGFixtures.jinxResponse))
        #expect(await client.testConnection())
        await activity.flushEvents()
        #expect(!activity.failed)
        await activity.flushEvents()
        #expect(activity.entries.last?.message == "Test · Jinx ADC items · HTTP 200 · usable")
        #expect(!activity.report.contains("Private"))
        #expect(!activity.report.contains("123456"))
    }
}

extension OPGGClientTests {
    @MainActor @Test func fullProbeLabelsThreeQueriesAndNeverWritesToCache() async {
        let activity = ProviderActivity()
        let client = OPGGClient(session: OPGGTestSupport.makeSession(), cacheDir: cacheDir,
                                patch: "16.23.1", activity: activity)
        OPGGStubProtocol.reset(.respond(status: 200, body: #"""
        {"result":{"structuredContent":{"data":{"lane_advantage_champion":"EVEN",
          "core_items":[{"ids":[2523,3085,3031]}],"summoner_spells":{"ids":[4,14]}}}}}
        """#))
        let report = await client.testRecommendations()
        #expect(report == "Items available · no runes · 0 counters · matchup available")
        #expect(OPGGStubProtocol.requestCount() == 3)
        await activity.flushEvents()
        #expect(activity.entries.count == 3)
        #expect(activity.entries.allSatisfy { $0.message.hasPrefix("Test · ") })
        #expect(OPGGTestSupport.contents(cacheDir).isEmpty)
    }
}


private extension ProviderActivity {
    func flushEvents() async {
        await withCheckedContinuation { continuation in
            enqueue { _ in continuation.resume() }
        }
    }
}
