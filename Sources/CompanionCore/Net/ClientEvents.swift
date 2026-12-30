import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Optional change stream. REST remains the source of the initial state and recovery snapshots.
public protocol ClientEvents: Sendable {
    func events() async throws -> AsyncStream<ClientEvent>
}

public enum ClientEvent: Equatable, Sendable {
    case phase(GameflowPhase)
    case draft(ChampSelectInfo)
    case readyCheck(response: String)
    case endOfGame

    static let topics = ["lol-gameflow_v1_gameflow-phase", "lol-champ-select_v1_session",
                         "lol-matchmaking_v1_ready-check", "lol-end-of-game_v1_eog-stats-block"]
        .map { "OnJsonApiEvent_" + $0 }

    static func decode(_ text: String) -> Self? {
        guard let frame = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [Any],
              frame.count == 3, frame[0] as? Int == 8,
              let topic = frame[1] as? String, let event = frame[2] as? [String: Any],
              event["eventType"] as? String != "Delete", let value = event["data"] else { return nil }
        switch topic {
        case topics[0]:
            guard let raw = value as? String, let phase = GameflowPhase(rawValue: raw) else { return nil }
            return .phase(phase)
        case topics[1]:
            guard let object = value as? [String: Any], let data = try? JSONSerialization.data(withJSONObject: object),
                  let info = LCUClient.decodeChampSelect(data) else { return nil }
            return .draft(info)
        case topics[2]:
            guard let check = value as? [String: Any], let response = check["playerResponse"] as? String else { return nil }
            return .readyCheck(response: response)
        case topics[3]:
            return value is [String: Any] ? .endOfGame : nil
        default: return nil
        }
    }
}

extension LCUClient: ClientEvents {
    public func events() async throws -> AsyncStream<ClientEvent> {
        guard let url = URL(string: "wss://127.0.0.1:\(credentials.port)/") else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.setValue(authorization, forHTTPHeaderField: "Authorization")
        let socket = session.webSocketTask(with: request)
        return AsyncStream(bufferingPolicy: .bufferingNewest(32)) { continuation in
            let reader = Task {
                defer { continuation.finish() }
                socket.resume()
                do {
                    for topic in ClientEvent.topics {
                        try await socket.send(.string("[5,\"\(topic)\"]"))
                    }
                    while !Task.isCancelled {
                        let text: String
                        switch try await socket.receive() {
                        case .string(let value): text = value
                        case .data(let data): text = String(decoding: data, as: UTF8.self)
                        @unknown default: continue
                        }
                        if let event = ClientEvent.decode(text) { continuation.yield(event) }
                    }
                } catch {
                    // Coordinator keeps polling when this stream ends. Never log client payloads.
                }
            }
            continuation.onTermination = { _ in
                reader.cancel()
                socket.cancel(with: .goingAway, reason: nil)
            }
        }
    }
}
