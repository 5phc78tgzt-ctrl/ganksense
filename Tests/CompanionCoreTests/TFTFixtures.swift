import Foundation
@testable import CompanionCore

func tftFixture<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
    try JSONDecoder().decode(type, from: Data(json.utf8))
}

func tftPayload(_ raw: String) -> Data { Data(raw.utf8) }
