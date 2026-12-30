import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Synchronization
@testable import CompanionCore

enum DraftFixtures {
    static func data(_ text: String) -> Data { Data(text.utf8) }
    static let draft = """
    {"gameId":7,"localPlayerCellId":2,"myTeam":[{"cellId":2,"championId":103,
     "assignedPosition":"middle","spell1Id":4,"spell2Id":12}]}
    """
    static let sets = """
    {"timestamp":1,"accountId":55,"future":true,"itemSets":[{"title":"mine","uid":"custom","unknown":[3,7]}]}
    """
    static var loadout: Loadout {
        let selection = LCUClient.decodeChampSelect(data(draft))!
        let page = RunePage(primaryStyleID: 8100, subStyleID: 8200, primaryIDs: [8112, 8139, 8140, 8106],
                            secondaryIDs: [8210, 8226], shardIDs: [5005, 5008, 5001])
        let build = BaseBuild(champion: "Ahri", role: .mid, starter: [1], core: [2], boots: 3, situational: [3071, 3165],
                              source: .opgg, patch: "16.21")
        let catalog = ItemCatalog(version: "16.21", items: [
            1: DDItem(id: 1, name: "Start"), 2: DDItem(id: 2, name: "Core", from: [6]),
            3: DDItem(id: 3, name: "Boots"), 3071: DDItem(id: 3071, name: "Black Cleaver"),
            3165: DDItem(id: 3165, name: "Morellonomicon"), 6: DDItem(id: 6, name: "Component")
        ])
        let spellGuard = SpellGuard()
        spellGuard.observe(selection.spells)
        return Loadout(selection: selection, page: page, spells: SpellPair(4, 14),
                       items: ItemSetPlan(champion: 103, map: 11, build: build, catalog: catalog), spellGuard: spellGuard)
    }

    static func client() -> LCUClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [DraftStub.self]
        return LCUClient(credentials: LCUCredentials(port: 12345, password: "fake"), session: URLSession(configuration: config))
    }
}

final class DraftStub: URLProtocol {
    struct State: Sendable {
        var spellsChanged = false
        var itemRace = false
        var staleReadback = false
        var losePickAfter: String?
        var lostPick = false
        var hoverAfter: String?
        var hoverNext = false
        var hoverDuringFinalCollectionRead = false
        var unavailableSelection = false
        var staleSpellReadback = false
        var staleRuneReadback = false
        var savedAsCurrent: Bool?
        var selections = 0
        var collectionReads = 0
        var writes: [String] = []
        var written: Data?
        var patch: Data?

        mutating func answer(_ method: String, _ path: String, _ body: Data?) -> Data {
            if method != "GET" { writes.append("\(method) \(path)") }
            defer {
                if "\(method) \(path)" == losePickAfter { lostPick = true }
                if "\(method) \(path)" == hoverAfter { hoverNext = true }
            }
            switch (method, path) {
            case ("GET", "/lol-champ-select/v1/session"):
                selections += 1
                if unavailableSelection { return DraftFixtures.data("{}") }
                if hoverNext {
                    hoverNext = false
                    return DraftFixtures.data(DraftFixtures.draft.replacingOccurrences(
                        of: #""championId":103"#, with: #""championId":0,"championPickIntent":103"#))
                }
                if lostPick { return DraftFixtures.data(DraftFixtures.draft.replacingOccurrences(of: "103", with: "104")) }
                let second = spellsChanged ? "7" : (patch == nil || staleSpellReadback ? "12" : "14")
                return DraftFixtures.data(DraftFixtures.draft.replacingOccurrences(of: "12", with: second))
            case ("GET", "/lol-lobby/v2/lobby"):
                if lostPick { return DraftFixtures.data("{}") }
                return DraftFixtures.data("""
                {"gameConfig":{"queueId":490},"localMember":{"playerSlots":[{"championId":103,"position":"middle"}]}}
                """)
            case ("GET", "/lol-perks/v1/inventory"):
                return DraftFixtures.data(#"{"ownedPageCount":3}"#)
            case ("PUT", "/lol-perks/v1/pages/2"), ("POST", "/lol-perks/v1/pages"):
                if let body, let payload = try? JSONSerialization.jsonObject(with: body) as? [String: Any] {
                    savedAsCurrent = payload["current"] as? Bool
                }
                return DraftFixtures.data(#"{"id":2}"#)
            case ("GET", "/lol-perks/v1/pages"):
                return DraftFixtures.data(#"[{"id":2,"name":"ganksense","isEditable":true,"isDeletable":true}]"#)
            case ("GET", "/lol-perks/v1/currentpage"):
                if staleRuneReadback { return DraftFixtures.data("{}") }
                return DraftFixtures.data(#"{"id":2,"primaryStyleId":8100,"subStyleId":8200,"selectedPerkIds":[8112,8139,8140,8106,8210,8226,5005,5008,5001]}"#)
            case ("PATCH", "/lol-champ-select/v1/session/my-selection"):
                patch = body
            case ("GET", "/lol-summoner/v1/current-summoner"):
                return DraftFixtures.data(#"{"summonerId":99,"accountId":55}"#)
            case ("GET", "/lol-item-sets/v1/item-sets/99/sets"):
                collectionReads += 1
                if hoverDuringFinalCollectionRead && collectionReads == 2 { hoverNext = true }
                if itemRace && collectionReads > 1 { return DraftFixtures.data("{}") }
                if !staleReadback, let written { return written }
                return DraftFixtures.data(DraftFixtures.sets)
            case ("PUT", "/lol-item-sets/v1/item-sets/99/sets"):
                written = body
            default: break
            }
            return DraftFixtures.data("{}")
        }
    }

    static let state = Mutex(State())

    static func reset(_ value: State) { state.withLock { $0 = value } }
    static func snapshot() -> State { state.withLock { $0 } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let url = request.url!
        // URLSession on macOS may replace a request body with a stream before URLProtocol sees it.
        var body = request.httpBody
        if body == nil, let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 4096)
            var bytes = Data()
            while true {
                let read = stream.read(&buffer, maxLength: 4096)
                guard read > 0 else { break }
                bytes.append(contentsOf: buffer.prefix(read))
            }
            body = bytes
        }
        let data = Self.state.withLock { $0.answer(request.httpMethod!, url.path, body) }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
