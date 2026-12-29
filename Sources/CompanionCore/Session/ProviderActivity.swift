import Foundation
import Observation
import Synchronization

/// Keep only a short in-memory timeline. No player names, game IDs, request arguments,
/// URLs, error strings or response text pass into the diagnostic entries.
@MainActor @Observable
public final class ProviderActivity {
    public nonisolated static let shared = ProviderActivity()
    public nonisolated init() {}

    public struct Entry: Identifiable, Sendable {
        public let id: Int
        public let date: Date
        public fileprivate(set) var message: String
    }

    enum Resource: Sendable {
        case items(Role?), advice(Role?), matchup(Role), augments, scout, test, testAdvice, testMatchup

        var isProbe: Bool {
            switch self {
            case .test, .testAdvice, .testMatchup: true
            default: false
            }
        }

        var label: String {
            switch self {
            case let .items(role): "Items · " + (role?.rawValue.uppercased() ?? "ARAM")
            case let .advice(role): "Runes and counters · " + (role?.rawValue.uppercased() ?? "ARAM")
            case let .matchup(role): "Matchup · " + role.rawValue.uppercased()
            case .augments: "ARAM augments"
            case .scout: "Scout pool"
            case .test: "Test · Jinx ADC items"
            case .testAdvice: "Test · Jinx ADC runes and counters"
            case .testMatchup: "Test · Jinx vs Ashe ADC"
            }
        }
    }

    enum Result: Sendable {
        case usable, advice(runes: Bool, spells: Bool, skills: Bool, counters: Int)
        case matchup(runes: Bool, items: Bool)
        case cancelled, timeout, network, http, envelope, parse, empty

        var description: String {
            switch self {
            case .usable: "usable"
            case let .advice(runes, spells, skills, counters):
                "\(runes ? "runes" : "no runes") · \(spells ? "spells" : "no spells") · \(skills ? "skills" : "no skills") · \(counters) counters"
            case let .matchup(runes, items):
                "\(runes ? "matchup runes" : "no qualifying matchup runes") · \(items ? "core items" : "no core items")"
            case .cancelled: "cancelled"
            case .timeout: "timed out"
            case .network: "network failure"
            case .http: "request failed"
            case .envelope: "provider error or missing content"
            case .parse: "could not parse reply"
            case .empty: "no usable recommendations"
            }
        }
    }

    public static let limit = 48
    public private(set) var entries: [Entry] = []
    public private(set) var lastAnswer: Date?
    public private(set) var failed = false
    private var requests = 0
    private var hits = 0
    private var unusable = 0
    private var lastHTTP: Int?
    private var match: (requests: Int, hits: Int)?
    private enum Stage { case draft, live, ended }
    private var stage = Stage.ended
    private nonisolated let sequence = Mutex<Int>(0)

    // IDs are the only state shared with the networking actor. Submit all UI work
    // in FIFO order without making a network deadline depend on main-actor latency.
    nonisolated func nextID() -> Int {
        sequence.withLock { counter in counter += 1; return counter }
    }

    nonisolated func enqueue(_ event: @escaping @MainActor @Sendable (ProviderActivity) -> Void) {
        DispatchQueue.main.async { event(self) }
    }

    @ObservationIgnored private var lastContext: String?

    public var summary: String {
        var line = "\(requests) " + (requests == 1 ? "request" : "requests")
        line += " · \(hits) cache " + (hits == 1 ? "hit" : "hits")
        if unusable > 0 { line += " · \(unusable) unusable " + (unusable == 1 ? "reply" : "replies") }
        if failed, let lastHTTP { line += " · HTTP \(lastHTTP)" }
        return line
    }

    public var matchSummary: String? {
        guard let match else { return nil }
        let title = stage == .ended ? "Last draft or game" : "This draft or game"
        return title + " · \(match.requests) requests · \(match.hits) cache hits"
    }

    public var report: String {
        (["OP.GG since launch · " + summary, matchSummary].compactMap { $0 } + entries.map {
            $0.date.formatted(date: .omitted, time: .standard) + " · " + $0.message
        }).joined(separator: "\n")
    }

    func started() { requests += 1 }
    func cached() { hits += 1 }
    func invalid() { unusable += 1 }

    func record(success: Bool, status: Int? = nil) {
        lastHTTP = status
        failed = !success
        if success { lastAnswer = Date() }
    }

    @discardableResult private func append(_ message: String, id: Int? = nil) -> Int {
        let sequence = id ?? nextID()
        if entries.count == Self.limit { entries.removeFirst() }
        entries.append(Entry(id: sequence, date: Date(), message: message))
        return sequence
    }

    @discardableResult func begin(_ resource: Resource, id: Int? = nil) -> Int {
        started()
        if stage != .ended, !resource.isProbe { match?.requests += 1 }
        return append(resource.label + " · requesting", id: id)
    }

    /// Update the original request in place, even when parallel requests finish out of order.
    func finish(_ id: Int, resource: Resource, status: Int? = nil, result: Result) {
        switch result {
        case .cancelled: break
        case .usable, .advice, .matchup: record(success: true)
        case .envelope, .parse, .empty:
            invalid()
            record(success: false, status: status)
        default: record(success: false, status: status)
        }
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        let code = status.map { " · HTTP \($0)" } ?? ""
        entries[index].message = resource.label + code + " · " + result.description
    }

    func hit(_ resource: Resource, fallback: Bool, result: Result) {
        cached()
        if stage != .ended, !resource.isProbe { match?.hits += 1 }
        append(resource.label + (fallback ? " · cache fallback · " : " · cache hit · ") + result.description)
    }

    func observe(_ coordinator: Coordinator) {
        guard coordinator.settings.useOPGG else {
            if lastContext != nil { append("OP.GG disabled") }
            lastContext = nil
            if stage != .ended { stage = .ended }
            return
        }
        switch coordinator.phase {
        case .client(.champSelect) where stage != .draft:
            match = (0, 0)
            stage = .draft
        case .inGame where stage != .live:
            if stage != .draft { match = (0, 0) }
            stage = .live
        case .postGame, .asleep, .client(.lobby), .client(.readyCheck), .client(.matchmaking):
            if stage != .ended { stage = .ended }
        default: break
        }
        let context = coordinator.providerStatus
        guard context != lastContext else { return }
        lastContext = context
        append(context)
    }
}

extension Coordinator {
    /// Keep diagnostic strings restricted to fixed labels, roles and local state.
    public var providerStatus: String {
        guard settings.useOPGG else { return "OP.GG off · built-in builds" }
        switch phase {
        case .asleep: return "Waiting for League"
        case .postGame: return "Game ended"
        case .client(.champSelect):
            guard let info = champSelectInfo else { return "Draft · waiting for selection data" }
            guard let key = info.championKey else { return "Draft · waiting for a hover or pick" }
            guard let championCatalog else { return "Draft · waiting for champion catalog" }
            guard let champion = championCatalog.champion(key: key) else { return "Draft · champion missing from catalog" }
            let role = info.role ?? Self.defaultRole(for: ChampionArchetype(champion: champion))
            let lane = role.rawValue.uppercased()
            guard info.isDraft, info.role != nil else {
                return "Draft · \(lane) item lookup · rune advice needs a draft role"
            }
            let matchup = advisor.enemyID == nil ? " · waiting for lane opponent" : ""
            return "Draft · hover or pick · " + lane + matchup
        case .client(let phase):
            if clientStatus == .unavailable { return "League client unavailable" }
            return "Client · " + phase.rawValue
        case .inGame:
            if liveStatus != .connected { return "Live · waiting for game data" }
            guard let snapshot else { return "Live · waiting for player data or unsupported mode" }
            guard let baseBuild else { return "Live · waiting for item catalog" }
            let lane = snapshot.isHowlingAbyss ? "ARAM" : baseBuild.role.rawValue.uppercased()
            return "Live · " + lane + (baseBuild.source == .opgg ? " · OP.GG items" : " · built-in items")
        }
    }
}
