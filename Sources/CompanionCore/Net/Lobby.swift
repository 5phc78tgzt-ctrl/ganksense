import Foundation

public struct LobbyPick: Sendable, Equatable, Identifiable {
    public let id: Int
    public let championKey: Int
    public let role: Role
}

public protocol LobbySource: Sendable {
    func swiftplayPicks() async -> [LobbyPick]
    func prepareLobbyRunes(_ page: RunePage, for pick: LobbyPick) async -> RuneApplyOutcome
}

extension LCUClient: LobbySource {
    public func swiftplayPicks() async -> [LobbyPick] {
        guard let (body, status) = try? await get("/lol-lobby/v2/lobby"), (200..<300).contains(status) else { return [] }
        return Self.decodeLobby(body)
    }

    static func decodeLobby(_ body: Data) -> [LobbyPick] {
        struct Lobby: Decodable {
            struct Config: Decodable {
                let queueId: Int
                let mapId: Int?
                let showQuickPlaySlotSelection: Bool?
            }
            struct Member: Decodable {
                let firstPositionPreference: String?
                let secondPositionPreference: String?
                let playerSlots: [Slot]
            }
            struct Slot: Decodable {
                let championId: Int?
                let positionPreference: String?
                let position: String?
            }
            let gameConfig: Config
            let localMember: Member
        }
        guard let lobby = try? JSONDecoder().decode(Lobby.self, from: body),
              lobby.gameConfig.queueId == 490 || (lobby.gameConfig.mapId == 11 && lobby.gameConfig.showQuickPlaySlotSelection == true)
        else { return [] }
        let me = lobby.localMember
        let preferences = [me.firstPositionPreference, me.secondPositionPreference]
        return me.playerSlots.prefix(2).enumerated().compactMap { i, slot in
            guard let key = slot.championId, key > 0 else { return nil }
            let positions = [slot.positionPreference, slot.position, preferences[i]]
            guard let role = positions.compactMap({ $0.flatMap(Role.init(lcuPosition:)) }).first else { return nil }
            return LobbyPick(id: i, championKey: key, role: role)
        }
    }

    /// The champ select session alone doesn't distinguish blind Rift from unsupported roleless modes.
    static func selectionMap(_ data: Data) -> Int? {
        struct Session: Decodable {
            struct Map: Decodable { let id: Int? }
            struct Game: Decodable {
                struct Queue: Decodable { let mapId: Int? }
                let queue: Queue?
            }
            let map: Map?
            let gameData: Game?
        }
        guard let flow = try? JSONDecoder().decode(Session.self, from: data) else { return nil }
        return flow.gameData?.queue?.mapId ?? flow.map?.id
    }
}

public struct BenchRecord: Sendable, Equatable, Identifiable {
    public let id: Int
    public let name: String
    public let wins: Int
    public let games: Int

    static func records(keys: [Int], recent: [MatchSummary], catalog: ChampionCatalog) -> [BenchRecord] {
        var seen = Set<Int>()
        return keys.compactMap { key in
            guard seen.insert(key).inserted, let champion = catalog.champion(key: key) else { return nil }
            let games = recent.filter { !$0.remake && $0.queueId == 450 && $0.championKey == key }
            return BenchRecord(id: key, name: champion.name, wins: games.filter(\.win).count, games: games.count)
        }
    }
}
