import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct LCUCredentials: Sendable, Equatable {
    public var port: Int
    public var password: String
    public init(port: Int, password: String) {
        self.port = port
        self.password = password
    }

    /// looks for a line containing league client with `--app-port=` and `--remoting-auth-token=`.
    public static func parseProcessArgs(_ s: String) -> LCUCredentials? {
        parse(s, executable: "LeagueClient")
    }

    private static func parse(_ s: String, executable: String) -> LCUCredentials? {
        for line in s.split(whereSeparator: \.isNewline) where line.contains(executable) {
            var port: Int?
            var token: String?
            for arg in line.split(separator: " ") {
                if arg.hasPrefix("--app-port=") { port = Int(arg.dropFirst("--app-port=".count)) }
                if arg.hasPrefix("--remoting-auth-token=") { token = String(arg.dropFirst("--remoting-auth-token=".count)) }
            }
            if let port, let token, !token.isEmpty { return LCUCredentials(port: port, password: token) }
        }
        return nil
    }

    /// reads the client's port and token from its command line, so no file of the league app is touched.
    public static func discover() -> LCUCredentials? {
        discoverTFT(pid: nil)
    }

    private static func discoverTFT(pid: Int32?) -> LCUCredentials? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = pid.map { ["-ww", "-p", String($0), "-o", "args="] } ?? ["-axww", "-o", "args"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return parse(String(decoding: data, as: UTF8.self), executable: pid == nil ? "LeagueClient" : "TFTClient-Mac-Shipping")
    }

    /// Reuse the diagnostic's loopback-only process discovery. An unconfirmed
    /// process never becomes a source of phase, economy or opponent state.
    package static func standaloneState(pid:Int32,previous:TFTState) async -> TFTState? {
        guard pid > 0, let credentials = discoverTFT(pid:pid),
              (1...65535).contains(credentials.port), credentials.port != 2999 else { return nil }
        let source = LCUClient(credentials:credentials)
        defer { source.invalidate() }
        guard let session = await source.gameSession(), session.mode == "TFT",
              let phase = session.phase, phase != .unknown, phase != .none else { return nil }
        var state = previous
        state.update(session:session,phase:phase)
        if state.wantsResult, let result = await source.tftResult() { state.accept(result) }
        return state
    }

    /// Only probe the process selected by the user. Do not retain response bodies or credentials.
    package static func tftDiagnostic(pid: Int32) async -> String {
        guard pid > 0, let credentials = discoverTFT(pid: pid), (1...65535).contains(credentials.port),
              credentials.port != 2999 else { return "Running · no local API detected" }
        let client = LCUClient(credentials: credentials)
        defer { client.invalidate() }
        func status(_ path: String) async -> String {
            guard let code = try? await client.get(path).1 else { return "unreachable" }
            return String(code)
        }
        let flow = await status("/lol-gameflow/v1/session")
        let result = await status("/lol-end-of-game/v1/tft-eog-stats")
        return "Running · session " + flow + " · final stats " + result
    }
}

public protocol ClientSource: Sendable {
    func phase() async throws -> GameflowPhase
    func champSelect() async throws -> ChampSelectInfo?
    func recentMatches(count: Int) async throws -> [MatchSummary]
}

/// trusts the league client's self-signed certificate, only for host 127.0.0.1.
final class LCUTrustDelegate: NSObject, URLSessionDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        #if canImport(Security)
        let space = challenge.protectionSpace
        if space.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           space.host == "127.0.0.1", let trust = space.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
        #else
        completionHandler(.performDefaultHandling, nil)
        #endif
    }
}

public final class LCUClient: ClientSource, RunePageWriter, ScoutSource, MatchmakingSource {
    let credentials: LCUCredentials
    let session: URLSession

    public init(credentials: LCUCredentials) {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 5
        self.credentials = credentials
        self.session = URLSession(configuration: cfg, delegate: LCUTrustDelegate(), delegateQueue: nil)
    }

    public init(credentials: LCUCredentials, session: URLSession) {
        self.credentials = credentials
        self.session = session
    }

    package func invalidate() { session.invalidateAndCancel() }

    var authorization: String {
        "Basic " + Data("riot:\(credentials.password)".utf8).base64EncodedString()
    }

    public struct HTTPError: Error, Equatable { public let status: Int }

    func get(_ path: String) async throws -> (Data, Int) {
        try await send("GET", path, body: nil)
    }

    func send(_ method: String, _ path: String, body: Data?) async throws -> (Data, Int) {
        guard let url = URL(string: "https://127.0.0.1:\(credentials.port)\(path)") else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue(authorization, forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = body
        }
        let (data, resp) = try await session.data(for: req)
        return (data, (resp as? HTTPURLResponse)?.statusCode ?? 0)
    }

    public func phase() async throws -> GameflowPhase {
        let (data, status) = try await get("/lol-gameflow/v1/gameflow-phase")
        guard (200..<300).contains(status) else { throw HTTPError(status: status) }
        return Self.decodePhase(data)
    }

    public func champSelect() async throws -> ChampSelectInfo? {
        let (data, status) = try await get("/lol-champ-select/v1/session")
        if status == 404 { return nil }
        guard (200..<300).contains(status) else { throw HTTPError(status: status) }
        guard var info = Self.decodeChampSelect(data) else { throw URLError(.cannotParseResponse) }
        if info.isBlind {
            let (flow, code) = try await get("/lol-gameflow/v1/session")
            guard (200..<300).contains(code) else { throw HTTPError(status: code) }
            guard
                  let map = Self.selectionMap(flow), map == 11 || map == 12 else { throw URLError(.cannotParseResponse) }
            info.mapID = map
        }
        return info
    }

    /// writes the page into our own "ganksense" rune page and selects it. lists pages and slots fresh on every
    /// call; touches no other page and never deletes (see `RunePageApplier`).
    public func applyRunePage(_ page: RunePage) async -> RuneApplyOutcome {
        await saveRunePage(page, target: .standard)
    }

    public func prepareLobbyRunes(_ page: RunePage, for pick: LobbyPick) async -> RuneApplyOutcome {
        await saveRunePage(page, target: pick.id == 0 ? .first : .second) {
            await swiftplayPicks().contains(pick)
        }
    }

    func saveRunePage(_ page: RunePage, target: RunePageApplier.Page,
                      stillSelected: () async -> Bool = { true }) async -> RuneApplyOutcome {
        guard var payload = RunePageApplier.payload(for: page) else { return .invalidPage }
        payload.name = target.rawValue
        // Saving must not also select the page. Recheck the pick separately before activation.
        payload.current = false
        guard let body = try? JSONEncoder().encode(payload) else { return .invalidPage }
        do {
            let (pagesData, pagesStatus) = try await get("/lol-perks/v1/pages")
            guard (200..<300).contains(pagesStatus), let pages = RunePageApplier.decodePages(pagesData) else {
                return .failed
            }
            let (inventory, inventoryStatus) = try await get("/lol-perks/v1/inventory")
            let owned = (200..<300).contains(inventoryStatus) ? RunePageApplier.decodeOwnedCount(inventory) : nil

            guard await stillSelected(), !Task.isCancelled else { return .selectionChanged }
            let id: Int
            switch RunePageApplier.plan(pages: pages, ownedPageCount: owned, target: target) {
            case .noFreeSlot:
                return .noFreeSlot
            case .update(let existing):
                let (_, status) = try await send("PUT", "/lol-perks/v1/pages/\(existing)", body: body)
                guard (200..<300).contains(status) else { return .failed }
                id = existing
            case .create:
                let (data, status) = try await send("POST", "/lol-perks/v1/pages", body: body)
                guard (200..<300).contains(status), let created = RunePageApplier.decodeID(data) else { return .failed }
                id = created
            }
            guard await stillSelected(), !Task.isCancelled else { return .selectionChanged }
            let (_, status) = try await send("PUT", "/lol-perks/v1/currentpage", body: Data(String(id).utf8))
            guard (200..<300).contains(status) else { return .failed }
            guard let selected = await currentRunes(), selected.id == id, selected.matches(page) else { return .unverified }
            return .applied
        } catch {
            return .failed
        }
    }

    public func recentMatches(count: Int) async throws -> [MatchSummary] {
        let end = max(count, 1) - 1
        let (data, status) = try await get("/lol-match-history/v1/products/lol/current-summoner/matches?begIndex=0&endIndex=\(end)")
        guard (200..<300).contains(status) else { throw HTTPError(status: status) }
        return Self.decodeMatches(data)
    }


    public func queueSearch() async -> QueueSearch? {
        guard let (data, status) = try? await get("/lol-matchmaking/v1/search"), (200..<300).contains(status) else {
            return nil
        }
        return Self.decodeQueueSearch(data)
    }

    public func acceptReadyCheck() async -> Bool {
        guard let (_, status) = try? await send("POST", "/lol-matchmaking/v1/ready-check/accept", body: nil) else {
            return false
        }
        return (200..<300).contains(status)
    }

    private struct Search: Decodable {
        var timeInQueue: Double?
        var estimatedQueueTime: Double?
        var readyCheck: ReadyCheck?
        struct ReadyCheck: Decodable {
            var state: String?
            var playerResponse: String?
        }
    }

    static func decodeQueueSearch(_ data: Data) -> QueueSearch? {
        guard let s = try? JSONDecoder().decode(Search.self, from: data), let time = s.timeInQueue else { return nil }
        let open = s.readyCheck?.state == "InProgress"
        return QueueSearch(timeInQueue: max(time, 0), estimate: s.estimatedQueueTime.flatMap { $0 > 0 ? $0 : nil },
                           readyCheckResponse: open ? s.readyCheck?.playerResponse : nil)
    }

    static func decodePhase(_ data: Data) -> GameflowPhase {
        (try? JSONDecoder().decode(GameflowPhase.self, from: data)) ?? .unknown
    }

    private struct CSSession: Decodable {
        var gameId: Int?
        struct Timer: Decodable { let phase: String? }
        var timer: Timer?
        var actions: [[DraftStep.Action]]?
        var localPlayerCellId: Int?
        var myTeam: [Member]?
        var theirTeam: [Member]?
        var benchEnabled: Bool?
        struct Bench: Decodable { let championId: Int? }
        var benchChampions: [Bench]?
        var benchChampionIds: [Int]?
        var bans: Bans?
        struct Member: Decodable {
            var cellId: Int?
            var championId: Int?
            var championPickIntent: Int?
            var spell1Id: Int?
            var spell2Id: Int?
            var assignedPosition: String?
        }
        struct Bans: Decodable {
            var myTeamBans: [Int]?
            var theirTeamBans: [Int]?
        }
    }

    static func decodeChampSelect(_ data: Data) -> ChampSelectInfo? {
        guard let s = try? JSONDecoder().decode(CSSession.self, from: data),
              let cell = s.localPlayerCellId,
              let me = s.myTeam?.first(where: { $0.cellId == cell }) else { return nil }
        // Some clients use -1 for no pick or put a hover only on the active pick action.
        let pendingPicks = (s.actions ?? []).joined().filter {
            $0.type?.lowercased() == "pick" && $0.completed != true
        }
        let activePicks = pendingPicks.filter { $0.isInProgress == true }
        let bans = Set((s.bans?.myTeamBans ?? []) + (s.bans?.theirTeamBans ?? [])).filter { $0 > 0 }
        // A ban can arrive one poll before the client clears the champion field.
        func validPick(_ member: CSSession.Member) -> Int? {
            guard let id = member.championId, id > 0, !bans.contains(id) else { return nil }
            return id
        }
        let picked = validPick(me) ?? 0
        func championOrHover(_ member: CSSession.Member) -> Int? {
            let action = member.cellId.flatMap { id in activePicks.first { $0.actorCellId == id }?.championId }
            if let id = validPick(member) { return id }
            return [action, member.championPickIntent].compactMap { $0 }.first { $0 > 0 && !bans.contains($0) }
        }
        let key = championOrHover(me)
        let role = me.assignedPosition.flatMap { Role(lcuPosition: $0) }
        // A temporary duplicate assignment during a swap does not confirm an opponent.
        let laner = role.flatMap { role -> Int? in
            let assigned = (s.theirTeam ?? []).filter {
                $0.assignedPosition.flatMap(Role.init(lcuPosition:)) == role
            }
            return assigned.count == 1 ? validPick(assigned[0]) : nil
        }
        // normal draft reports no enemy positions: hand over the locked picks so the lane can be inferred.
        let enemyLocked = (s.theirTeam ?? []).compactMap(validPick)
        let hasEnemyPositions = (s.theirTeam ?? []).contains { $0.assignedPosition.flatMap { Role(lcuPosition: $0) } != nil }
        // bans and locked picks: champions nobody can pick any more.
        var gone = bans
        for member in (s.myTeam ?? []) + (s.theirTeam ?? []) {
            if let id = member.championId, id > 0 { gone.insert(id) }
        }
        let allies = (s.myTeam ?? []).filter { $0.cellId != cell }.compactMap(championOrHover)
        var info = ChampSelectInfo(championKey: key, role: role, enemyLaner: laner,
                               enemyPicks: hasEnemyPositions ? [] : enemyLocked, unavailable: gone, allies: allies,
                               isDraft: role != nil && s.benchEnabled != true)
        if role == .adc || role == .support {
            let other: Role = role == .adc ? .support : .adc
            let partners = (s.myTeam ?? []).filter {
                $0.cellId != cell && $0.assignedPosition.flatMap(Role.init(lcuPosition:)) == other
            }
            if partners.count == 1 { info.lanePartner = championOrHover(partners[0]) }
        }
        info.revealedEnemies = enemyLocked
        info.bench = (s.benchChampions?.compactMap(\.championId) ?? s.benchChampionIds ?? []).filter { $0 > 0 }
        // A missing lane assignment does not imply a lock. Honor draft turns even before roles arrive.
        if s.benchEnabled != true {
            info.step = .resolve(phase: s.timer?.phase, actions: s.actions ?? [], cell: cell, picked: picked > 0)
        }
        // Finalization can arrive before the chosen champion or before our pick action completes.
        let unfinished = pendingPicks.contains {
            $0.actorCellId == cell && ($0.completed == false || $0.isInProgress == true)
        }
        if info.step == .finish, picked <= 0 || unfinished {
            info.step = .pick
        }
        info.gameID = s.gameId
        info.mapID = s.benchEnabled == true ? 12 : 11
        info.spells = SpellPair(me.spell1Id, me.spell2Id)
        return info
    }

    private struct History: Decodable {
        var games: Games?
        struct Games: Decodable { var games: [Game]? }
        struct Game: Decodable {
            var gameId: Int?
            var gameCreation: Double?
            var gameDuration: Int?
            var queueId: Int?
            var participants: [Participant]?
            var participantIdentities: [Identity]?
        }
        struct Participant: Decodable {
            var participantId: Int?
            var championId: Int?
            var stats: Stats?
        }
        struct Identity: Decodable {
            var participantId: Int?
            var player: Player?
            struct Player: Decodable { var puuid: String? }
        }
        struct Stats: Decodable { var win: Bool? }
    }

    /// the games of a match history payload, as seen by `puuid` (the payload's only participant when nil or not
    /// listed).
    static func decodeMatches(_ data: Data, puuid: String? = nil) -> [MatchSummary] {
        guard let h = try? JSONDecoder().decode(History.self, from: data) else { return [] }
        let out: [MatchSummary] = (h.games?.games ?? []).compactMap { g in
            guard let id = g.gameId, let created = g.gameCreation, let dur = g.gameDuration else { return nil }
            let pid = puuid.flatMap { puuid in g.participantIdentities?.first { $0.player?.puuid == puuid }?.participantId }
            let p = pid.flatMap { pid in g.participants?.first { $0.participantId == pid } } ?? g.participants?.first
            return MatchSummary(
                gameId: id,
                start: Date(timeIntervalSince1970: created / 1000),
                durationSec: dur,
                queueId: g.queueId ?? 0,
                win: p?.stats?.win ?? false,
                championKey: p?.championId ?? 0,
                remake: dur < 300
            )
        }
        return out.sorted { $0.start > $1.start }
    }
}
