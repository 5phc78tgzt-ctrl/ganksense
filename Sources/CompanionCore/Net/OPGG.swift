import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public protocol BaseBuildSource: Sendable {
    /// `aram` asks for howling abyss data instead of ranked (op.gg wants a position either way and ignores it there).
    func baseBuild(championID: String, role: Role, aram: Bool) async -> BaseBuild?
    /// the champion's best aram augments, best first; empty when unknown.
    func augments(championKey: Int) async -> [AramAugment]
}

public actor OPGGClient: BaseBuildSource {
    public static let endpoint = URL(string: "https://mcp-api.op.gg/mcp")!
    static let desiredFields = [
        "data.starter_items.{ids[]}",
        "data.core_items.{ids[]}",
        "data.boots.{ids[]}",
        "data.fourth_items[].{ids[]}",
        "data.fifth_items[].{ids[]}",
    ]
    /// numbers move a lot in the first days of a patch: an older copy is only used when op.gg doesn't answer.
    static let cacheMaxAge: TimeInterval = 24 * 3600
    static let maxSituational = 6
    static let maxAugments = 5
    static let augmentFields = ["data.augments[].{id,name,performance,tier}"]

    private let session: URLSession
    private let activity: ProviderActivity
    private let cacheDir: URL
    private let patch: String
    private let timeout: TimeInterval

    public init(session: URLSession = URLSession(configuration: .ephemeral), cacheDir: URL, patch: String,
                timeout: TimeInterval = 5, activity: ProviderActivity = .shared) {
        self.session = session
        self.activity = activity
        self.cacheDir = cacheDir
        self.patch = patch
        self.timeout = timeout
    }

    public func baseBuild(championID: String, role: Role, aram: Bool = false) async -> BaseBuild? {
        let file = cacheFile(championID: championID, name: aram ? "aram" : role.rawValue)
        return await load(.items(aram ? nil : role), file: file, tool: "lol_get_champion_analysis", arguments: [
            "champion": Self.opggName(championID),
            "position": aram ? Role.mid.rawValue : role.rawValue,
            "game_mode": aram ? "aram" : "ranked",
            "desired_output_fields": Self.desiredFields,
        ]) { text in
            let parsed = try OPGGParser.parse(text)
            guard let b = Self.build(from: parsed.root, headers: parsed.headers) else { return nil }
            return BaseBuild(champion: championID, role: role, starter: b.starter, core: b.core,
                             boots: b.boots, situational: b.situational, source: .opgg, patch: patch)
        }
    }

    public func augments(championKey: Int) async -> [AramAugment] {
        guard championKey > 0 else { return [] }
        let file = cacheFile(championID: "augments", name: String(championKey))
        return await load(.augments, file: file, tool: "lol_list_aram_augments", arguments: [
            "champion_id": championKey, "desired_output_fields": Self.augmentFields
        ]) { text in
            let parsed = try OPGGParser.parse(text)
            let list = Self.augments(from: parsed.root, headers: parsed.headers)
            return list.isEmpty ? nil : list
        } ?? []
    }

    /// A fixed champion query bypasses the file cache and checks that item IDs are usable.
    public func testConnection() async -> Bool {
        await request(.test, tool: "lol_get_champion_analysis", arguments: [
            "champion": Self.opggName("Jinx"), "position": "adc", "game_mode": "ranked", "desired_output_fields": Self.desiredFields
        ]) { text in
            let parsed = try OPGGParser.parse(text)
            return Self.build(from: parsed.root, headers: parsed.headers) != nil ? true : nil
        } ?? false
    }

    /// Keep a failed refresh visible even when the previous copy saves the recommendation.
    func load<T: Codable & Sendable>(_ resource: ProviderActivity.Resource, file: URL?, tool: String,
                                     arguments: [String: Any],
                                     details: (T) -> ProviderActivity.Result = { _ in .usable },
                                     decode: (String) throws -> T?) async -> T? {
        guard !Task.isCancelled else { return nil }
        if let value: T = Self.readCache(file, maxAge: Self.cacheMaxAge) {
            let result = details(value)
            activity.enqueue { $0.hit(resource, fallback: false, result: result) }
            return value
        }
        let generation = DownloadCache.shared.generation
        if let value = await request(resource, tool: tool, arguments: arguments, details: details, decode: decode) {
            Self.writeCache(value, to: file, generation: generation)
            return value
        }
        guard !Task.isCancelled, let value: T = Self.readCache(file) else { return nil }
        let result = details(value)
        activity.enqueue { $0.hit(resource, fallback: true, result: result) }
        return value
    }

    /// nil without a file, or when it was written longer than `maxAge` ago.
    static func readCache<T: Decodable>(_ file: URL?, maxAge: TimeInterval = .infinity) -> T? {
        guard let file, let data = try? Data(contentsOf: file) else { return nil }
        if maxAge < .infinity {
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: file.path),
                  let written = attributes[.modificationDate] as? Date,
                  Date().timeIntervalSince(written) < maxAge else { return nil }
        }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    static func writeCache(_ build: some Encodable, to file: URL?, generation: UInt64) {
        guard let file, let data = try? JSONEncoder().encode(build) else { return }
        DownloadCache.shared.write(data, to: file, generation: generation)
    }

    /// data dragon id to op.gg upper snake case: an underscore goes before an uppercase letter that
    /// follows a lowercase one (two-word names split, single-letter prefixes do not). monkey king maps to wukong.
    public static func opggName(_ ddragonID: String) -> String {
        if ddragonID == "MonkeyKing" { return "WUKONG" }
        var out = ""
        var prevLower = false
        for ch in ddragonID where ch.isLetter || ch.isNumber {
            if ch.isUppercase && prevLower { out.append("_") }
            out.append(ch)
            prevLower = ch.isLowercase
        }
        return out.uppercased()
    }

    /// maps the parsed tree by header field position (constructor names are unreliable).
    /// nil unless core items are present.
    static func build(from root: OPGGValue, headers: [String: [String]])
        -> (starter: [Int], core: [Int], boots: Int?, situational: [Int])? {
        guard case let .object(rootName, rootArgs) = root else { return nil }
        let dataIndex = headers[rootName]?.firstIndex(of: "data") ?? 0
        guard dataIndex < rootArgs.count,
              case let .object(dataName, dataArgs) = rootArgs[dataIndex],
              let fields = headers[dataName]
        else { return nil }

        func field(_ name: String) -> OPGGValue? {
            guard let i = fields.firstIndex(of: name), i < dataArgs.count else { return nil }
            return dataArgs[i]
        }

        let core = field("core_items").map { primaryIDs($0, headers: headers) } ?? []
        guard !core.isEmpty else { return nil }
        let starter = field("starter_items").map { primaryIDs($0, headers: headers) } ?? []
        let boots = field("boots").map { primaryIDs($0, headers: headers) }?.first

        var taken = Set(core).union(starter)
        if let boots { taken.insert(boots) }
        var situational: [Int] = []
        for name in ["fourth_items", "fifth_items"] {
            guard let value = field(name) else { continue }
            for id in options(value).flatMap({ ids(of: $0, headers: headers) }) where !taken.contains(id) {
                taken.insert(id)
                situational.append(id)
            }
        }
        return (starter, core, boots, Array(situational.prefix(maxSituational)))
    }

    /// the augment list of a `lol_list_aram_augments` tree: rows without a name are dropped, then best tier first
    /// (a lower tier number is better; op.gg lists them by pick rate, which tracks it), ties by win performance.
    static func augments(from root: OPGGValue, headers: [String: [String]]) -> [AramAugment] {
        guard case let .object(rootName, rootArgs) = root else { return [] }
        let dataIndex = headers[rootName]?.firstIndex(of: "data") ?? 0
        guard dataIndex < rootArgs.count,
              case let .object(dataName, dataArgs) = rootArgs[dataIndex],
              let listIndex = headers[dataName]?.firstIndex(of: "augments"), listIndex < dataArgs.count,
              case let .array(rows) = dataArgs[listIndex]
        else { return [] }

        var out: [AramAugment] = []
        for row in rows {
            guard case let .object(name, args) = row, let fields = headers[name] else { continue }
            func value(_ key: String) -> OPGGValue? {
                guard let i = fields.firstIndex(of: key), i < args.count else { return nil }
                return args[i]
            }
            guard case let .number(id)? = value("id"), id.isFinite, id > 0, id < 1e9,
                  case let .string(label)? = value("name"),
                  case let .number(tier)? = value("tier"), tier.isFinite, tier >= 0, tier < 100
            else { continue }
            let text = label.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            var performance = 0.0
            if case let .number(p)? = value("performance"), p.isFinite { performance = p }
            out.append(AramAugment(id: Int(id), name: text, tier: Int(tier), performance: performance))
        }
        // op.gg doesn't document what the tier number means, so rank by its performance score only.
        out.sort { (-$0.performance, $0.id) < (-$1.performance, $1.id) }
        return Array(out.prefix(maxAugments))
    }

    /// ids of a single-option field; if it arrives as a list of options, uses the first.
    private static func primaryIDs(_ value: OPGGValue, headers: [String: [String]]) -> [Int] {
        if case let .array(items) = value, let first = items.first, case .object = first {
            return ids(of: first, headers: headers)
        }
        return ids(of: value, headers: headers)
    }

    private static func options(_ value: OPGGValue) -> [OPGGValue] {
        switch value {
        case let .array(items): items
        case .object: [value]
        default: []
        }
    }

    /// the `ids` arg of an item-set object (by header position), else its first numeric array.
    private static func ids(of value: OPGGValue, headers: [String: [String]]) -> [Int] {
        switch value {
        case let .object(name, args):
            if let i = headers[name]?.firstIndex(of: "ids"), i < args.count, let list = intArray(args[i]) {
                return list
            }
            for arg in args { if let list = intArray(arg) { return list } }
            return []
        case .array:
            return intArray(value) ?? []
        default:
            return []
        }
    }

    private static func intArray(_ value: OPGGValue) -> [Int]? {
        guard case let .array(items) = value, !items.isEmpty else { return nil }
        var out: [Int] = []
        for item in items {
            guard case let .number(d) = item, d.isFinite, d == d.rounded(), d > 0, d < 1e9 else { return nil }
            out.append(Int(d))
        }
        return out
    }

    /// nil while the patch is unknown: such a file would never be replaced by the next patch.
    func cacheFile(championID: String, name: String) -> URL? {
        guard PatchCache.isPatch(patch) else { return nil }
        func safe(_ s: String) -> String {
            String(s.filter { $0.isLetter || $0.isNumber || $0 == "." || $0 == "_" || $0 == "-" })
        }
        return cacheDir
            .appendingPathComponent(patch, isDirectory: true)
            .appendingPathComponent("\(safe(championID))_\(safe(name)).json")
    }

    /// One diagnostic per request. A successful HTTP exchange alone doesn't prove the resource was usable.
    func request<T: Sendable>(_ resource: ProviderActivity.Resource, tool: String, arguments: [String: Any],
                              details: (T) -> ProviderActivity.Result = { _ in .usable },
                              decode: (String) throws -> T?) async -> T? {
        guard !Task.isCancelled, let request = makeRequest(tool: tool, arguments: arguments) else { return nil }
        let id = activity.nextID()
        activity.enqueue { $0.begin(resource, id: id) }
        func finish(_ result: ProviderActivity.Result, status: Int? = nil) {
            activity.enqueue { $0.finish(id, resource: resource, status: status, result: result) }
        }
        let session = self.session
        let timeout = self.timeout
        let response: (Data, URLResponse)
        do {
            response = try await withThrowingTaskGroup(of: (Data, URLResponse).self) { group in
                group.addTask {
                    try Task.checkCancellation()
                    return try await session.data(for: request)
                }
                group.addTask {
                    try await Task.sleep(for: .seconds(timeout))
                    throw URLError(.timedOut)
                }
                defer { group.cancelAll() }
                guard let first = try await group.next() else { throw CancellationError() }
                return first
            }
        } catch {
            let failure: ProviderActivity.Result = (error as? URLError)?.code == .timedOut ? .timeout : .network
            finish(Task.isCancelled ? .cancelled : failure)
            return nil
        }
        guard !Task.isCancelled else {
            finish(.cancelled)
            return nil
        }
        let status = (response.1 as? HTTPURLResponse)?.statusCode
        guard let status, (200..<300).contains(status) else {
            finish(.http, status: status)
            return nil
        }
        guard let text = Self.extractText(response.0) else {
            finish(.envelope, status: status)
            return nil
        }
        do {
            let value = try decode(text)
            finish(value.map(details) ?? .empty, status: status)
            return value
        } catch {
            finish(.parse, status: status)
            return nil
        }
    }

    private func makeRequest(tool: String, arguments: [String: Any]) -> URLRequest? {
        let body: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 1,
            "method": "tools/call",
            "params": [
                "name": tool,
                "arguments": arguments,
            ] as [String: Any],
        ]
        guard let httpBody = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        request.httpBody = httpBody
        return request
    }

    /// pulls `result.content[0].text` out of a json-rpc body (plain or sse-framed).
    static func extractText(_ data: Data) -> String? {
        var candidates: [Data] = [data]
        if let raw = String(data: data, encoding: .utf8), !raw.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{") {
            candidates = raw.split(whereSeparator: \.isNewline)
                .filter { $0.hasPrefix("data:") }
                .map { Data($0.dropFirst(5).utf8) }
        }
        for candidate in candidates {
            guard let obj = try? JSONSerialization.jsonObject(with: candidate) as? [String: Any] else { continue }
            if obj["error"] != nil { return nil }
            guard let result = obj["result"] as? [String: Any] else { continue }
            if result["isError"] as? Bool == true { return nil }
            if let body = result["structuredContent"],
               (body as? [String:Any])?["data"] != nil || body is [Any],
               let json = try? JSONSerialization.data(withJSONObject: body) {
                return String(data: json, encoding: .utf8)
            }
            guard let content = result["content"] as? [[String: Any]] else { return nil }
            return content.lazy.compactMap { $0["text"] as? String }.first
        }
        return nil
    }
}
