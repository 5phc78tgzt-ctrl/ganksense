import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import CompanionCore

private final class HistoryDown: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url else { return }
        let status = url.path.contains("match-history") ? 503 : 200
        let response = HTTPURLResponse(url:url,statusCode:status,httpVersion:nil,headerFields:nil)!
        client?.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
        client?.urlProtocol(self,didLoad:Data(#""Lobby""#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Test func history503DoesNotDiscardWorkingGameflow() async throws {
    actor Factory {
        var count = 0
        func make() -> LCUClient {
            count += 1
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [HistoryDown.self]
            return LCUClient(credentials:.init(port:1234,password:"fixture"), session:URLSession(configuration:config))
        }
    }
    let factory = Factory()
    let connection = LCUConnection { await factory.make() }
    #expect(try await connection.phase() == .lobby)
    await #expect(throws: LCUClient.HTTPError(status:503)) { try await connection.recentMatches(count:1) }
    #expect(try await connection.phase() == .lobby)
    #expect(await factory.count == 1)
    await connection.reset()
}
