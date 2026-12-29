import Foundation

/// A read-only adapter for the session and the local player's final board.
/// Neither player identifiers nor the other players' data are decoded.
public protocol TFTSource: Sendable {
    func gameSession() async -> TFTSession?
    func tftResult() async -> TFTResult?
}

public struct TFTSession: Decodable, Equatable, Sendable {
    public let phase: GameflowPhase?
    public let mode: String?
    public let gameID: Int64?
    let queueID: Int?
    let custom: Bool

    /// A generic ready check can belong to TFT. Only act on a fresh League queue.
    var canAcceptLeagueMatch: Bool {
        guard phase == .readyCheck, let mode else { return false }
        return LeagueQueue.supported.contains(mode) && !custom
    }

    private struct Payload: Decodable {
        let phase: GameflowPhase?
        let gameData: Game?
        let map: Mode?
        struct Game: Decodable {
            let gameId: Int64?
            let queue: Mode?
            let isCustomGame: Bool?
        }
        struct Mode: Decodable {
            let gameMode: String?
            let id: Int?

            let isCustom: Bool?
            enum CodingKeys: String, CodingKey { case gameMode, id, isCustom }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                gameMode = try c.decodeIfPresent(String.self, forKey: .gameMode)
                // Never let an optional comparison field break queue or TFT detection.
                isCustom = try? c.decode(Bool.self, forKey: .isCustom)
                id = try? c.decode(Int.self, forKey: .id)
            }
        }
    }

    public init(from decoder: Decoder) throws {
        let payload = try Payload(from: decoder)
        phase = payload.phase
        custom = payload.gameData?.isCustomGame == true || payload.gameData?.queue?.isCustom == true
        queueID = payload.gameData?.queue?.id
        let queue = payload.gameData?.queue?.gameMode?.uppercased()
        mode = queue.flatMap { $0.isEmpty ? nil : $0 } ?? payload.map?.gameMode?.uppercased()
        gameID = payload.gameData?.gameId.flatMap { $0 > 0 ? $0 : nil }
    }
}

public struct TFTResult: Decodable, Equatable, Sendable {
    public let gameId: Int64
    public let localPlayer: Player

    public struct Player: Decodable, Equatable, Sendable {
        public let ffaStanding: Int?
        public let boardPieces: [Piece]?

        private enum CodingKeys: CodingKey { case ffaStanding, boardPieces, isLocalPlayer }
        public init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            let local = try fields.decodeIfPresent(Bool.self, forKey: .isLocalPlayer)
            guard local != false else {
                throw DecodingError.dataCorruptedError(forKey: .isLocalPlayer, in: fields,
                                                       debugDescription: "Expected the local TFT player")
            }
            ffaStanding = try fields.decodeIfPresent(Int.self, forKey: .ffaStanding)
            // Board data changes across patches. Its shape cannot invalidate a confirmed placement.
            boardPieces = try? fields.decode([Piece].self, forKey: .boardPieces)
        }
    }
    public struct Piece: Decodable, Equatable, Sendable {
        public let name: String?
        public let level: Int?
        public let items: [Item]?
        private enum CodingKeys: CodingKey { case name, level, items }
        public init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            name = try? fields.decode(String.self, forKey: .name)
            level = try? fields.decode(Int.self, forKey: .level)
            items = try? fields.decode([Item].self, forKey: .items)
        }
        public struct Item: Decodable, Equatable, Sendable {
            public let name: String?
        }
    }

    public var placement: Int? {
        guard let rank = localPlayer.ffaStanding, (1...8).contains(rank) else { return nil }
        return rank
    }
}

extension LCUClient: TFTSource {
    public func gameSession() async -> TFTSession? {
        guard let (data, status) = try? await get("/lol-gameflow/v1/session"), status == 200 else { return nil }
        return try? JSONDecoder().decode(TFTSession.self, from: data)
    }

    public func tftResult() async -> TFTResult? {
        guard let (data, status) = try? await get("/lol-end-of-game/v1/tft-eog-stats"), status == 200 else { return nil }
        return try? JSONDecoder().decode(TFTResult.self, from: data)
    }
}

/// Keep TFT data in memory and separate from League's history, goals and tilt calculations.
public struct TFTState: Equatable, Sendable {
    public private(set) var phase: GameflowPhase?
    public private(set) var gameID: Int64?
    public private(set) var lastResult: TFTResult?
    public var active: Bool { phase != nil }
    public var wantsResult: Bool {
        guard let gameID, lastResult?.gameId != gameID else { return false }
        return phase == .waitingForStats || phase == .preEndOfGame || phase == .endOfGame
    }

    public init() {}

    mutating func update(session: TFTSession?, phase next: GameflowPhase) {
        if next == .none || next == .unknown || (session?.mode != nil && session?.mode != "TFT")
            || (session?.mode == nil && (next == .lobby || next == .champSelect)) {
            phase = nil
            gameID = nil
            return
        }
        guard session?.mode == "TFT" || active else { return }
        // A missing session must never keep a live pin on the shared League game window.
        if next == .lobby || next == .matchmaking || next == .readyCheck {
            gameID = nil
        } else if let id = session?.gameID {
            // A delayed end screen cannot replace the identity of the game we just observed.
            if gameID == nil || next == .gameStart || next == .inProgress || next == .reconnect { gameID = id }
        }
        phase = next == .inProgress && session?.mode != "TFT" ? .reconnect : next
    }

    mutating func accept(_ result: TFTResult) {
        guard wantsResult, gameID == result.gameId, result.placement != nil else { return }
        lastResult = result
    }

    /// The dedicated game can also run without an accessible League client. Only the player's
    /// own pin may appear there. The shared League game requires an explicit active TFT session.
    public func showReference(frontmostID: String?, enabled: Bool, hasPin: Bool) -> Bool {
        guard enabled, hasPin else { return false }
        switch frontmostID?.lowercased() {
        case "com.riotgames.league.teamfighttactics": return !active || phase == .inProgress
        case "com.riotgames.leagueoflegends.gameclient": return phase == .inProgress
        default: return false
        }
    }
}
