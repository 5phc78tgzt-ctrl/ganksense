import Testing
@testable import CompanionCore

@MainActor
@Suite struct ReadyCheckTests {
    /// runs a ready check for some polls and returns what the app was told.
    private func run(_ client: ReadyCheckClient, autoAccept: Bool = true) async -> [Bool] {
        let c = Coordinator(store: makeTempStore(), dataDragon: nil, makeClient: { client }, live: ScriptedLive([]),
                            buildSource: nil, clock: FastClock())
        var told: [Bool] = []
        c.onMatchFound = { told.append($0) }
        c.start()
        await c.waitForSettings()
        var settings = c.settings
        settings.autoAccept = autoAccept
        c.updateSettings(settings)
        c.leagueProcessChanged(clientRunning: true, gameRunning: false)
        for _ in 0..<3000 where client.polls < 8 { try? await Task.sleep(for: .milliseconds(1)) }
        c.stop()
        return told
    }

    @Test func aFailedAcceptIsRepeated() async {
        let client = ReadyCheckClient(accepts: [false, true])
        #expect(await run(client) == [true])
        #expect(client.attempts == 2)
    }

    @Test func thePlayerIsToldWhenAcceptingKeepsFailing() async {
        let client = ReadyCheckClient()
        #expect(await run(client) == [false])
        #expect(client.attempts == Coordinator.maxAcceptAttempts)
    }

    @Test(arguments: ["Accepted", "Declined"]) func anAnswerInTheClientNeedsNoNotice(response: String) async {
        let client = ReadyCheckClient(response: response)
        #expect(await run(client) == [])
        #expect(client.attempts == 0)
        #expect(await run(ReadyCheckClient(response: response), autoAccept: false) == [])
    }

    @Test func withoutAutoAcceptAnOpenCheckIsReportedOnce() async {
        let client = ReadyCheckClient()
        #expect(await run(client, autoAccept: false) == [false])
        #expect(client.attempts == 0)
    }
}
