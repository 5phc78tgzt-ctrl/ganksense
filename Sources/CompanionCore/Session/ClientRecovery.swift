import Foundation

package enum ClientRecovery {
    package static func discard(_ error: Error) -> Bool {
        if let status = (error as? LCUClient.HTTPError)?.status { return status == 401 || status == 403 }
        return (error as? URLError)?.code == .cannotConnectToHost
    }

    static func historyDelay(_ index: Int) -> Int { [5, 15, 60][min(2, max(0, index))] }
    static func buildDelay(_ index: Int) -> Int { [2, 5, 15, 60][min(3, max(0, index))] }

    static func retryBuild(_ operation: @Sendable () async -> BaseBuild?) async -> BaseBuild? {
        var index = 0
        while !Task.isCancelled {
            if let build = await operation() { return build }
            do { try await Task.sleep(for: .seconds(buildDelay(index))) } catch { break }
            index = min(3, index + 1)
        }
        return nil
    }
}

// Riot static queues.json and gameflow modes, 16.24, League matchmaking.
// Keep unrecognized queues out of longitudinal stats and automatic ready checks.
enum LeagueQueue {
    static let rift: Set<Int> = [400, 420, 430, 440, 480, 490, 700]
    static let ranked: Set<Int> = [420, 440]
    static let names = [400:"Draft", 420:"Ranked Solo/Duo", 430:"Blind", 440:"Ranked Flex",
                        450:"ARAM", 480:"Swiftplay", 490:"Quickplay", 700:"Clash", 2400:"ARAM Mayhem"]
    static let supported: Set<String> = ["CLASSIC", "SWIFTPLAY", "ARAM", "ARAM_MAYHEM", "KIWI",
                                         "ARAM_URF", "URF", "ONEFORALL"]
}
