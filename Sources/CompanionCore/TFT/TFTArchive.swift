import Foundation

/// Local results only. Store normalized values rather than the client's response or account IDs.
package struct TFTArchive: Sendable {
    package struct Finish: Identifiable, Codable, Sendable {
        package let id: Int64
        package let date: Date
        package let set: Int?
        package let patch: String?
        package let place: Int
        package let deckID, name: String?
        package let board, missing: [String]
    }

    package struct Summary: Identifiable, Sendable {
        package let id, name: String
        package let count: Int
        package let average, top4: Double
    }

    package private(set) var matches = [Finish]()
    private let file: URL?

    package init(directory: URL?) {
        file = directory?.appendingPathComponent("tft-results.json")
        guard let file, let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size < 8_000_000, let data = try? Data(contentsOf: file),
              let stored = try? JSONDecoder().decode([Finish].self, from:data) else { return }
        matches = stored.filter { $0.id > 0 && (1...8).contains($0.place) }
    }

    package var summary: [Summary] {
        let groups = Dictionary(grouping: matches.filter { $0.deckID != nil }) {
            "\($0.set ?? 0)-\($0.deckID ?? "")"
        }
        return groups.compactMap { id, rows in
            guard let name = rows.first?.name else { return nil }
            let n = Double(rows.count)
            return Summary(id:id, name:name, count:rows.count,
                           average:Double(rows.map(\.place).reduce(0,+)) / n,
                           top4:Double(rows.filter { $0.place <= 4 }.count) / n)
        }.sorted { $0.name < $1.name }
    }

    package mutating func record(_ result: TFTResult, deck: TFTDeck?, catalog: TFTCatalog?) throws {
        guard let place = result.placement, result.gameId > 0,
              !matches.contains(where: { $0.id == result.gameId }) else { return }
        var board = [String](), present = [String:[Int]](), equipment = [Int:[String]]()
        for piece in (result.localPlayer.boardPieces ?? []).prefix(28) {
            guard let raw = piece.name, !raw.isEmpty, raw.count <= 100 else { continue }
            let unit = catalog?.units.first { $0.id == raw || $0.name == raw }
            let key = unit?.id ?? raw
            let items = (piece.items ?? []).prefix(3).compactMap { item -> String? in
                guard let id = item.name, id.count <= 100 else { return nil }
                return catalog?.itemNames?[id] ?? id
            }
            if piece.items != nil { equipment[board.count] = items }
            present[key, default: []].append(board.count)
            let stars = piece.level.flatMap { (1...4).contains($0) ? String(repeating:"★",count:$0) : nil }
            board.append(([unit?.name ?? raw] + [stars].compactMap { $0 } + items).joined(separator:" · "))
        }
        var missing = [String]()
        if !board.isEmpty {
            for member in deck?.core ?? [] {
                let key = member.unit.id
                guard let slots = present[key], let best = slots.max(by: {
                    Set(equipment[$0] ?? []).intersection(member.items).count < Set(equipment[$1] ?? []).intersection(member.items).count
                }) else { missing.append(member.name); continue }
                present[key]?.removeAll { $0 == best }
                guard var gear = equipment[best] else { continue }
                for item in member.items {
                    if let index = gear.firstIndex(of:item) { gear.remove(at:index) }
                    else { missing.append(item) }
                }
            }
        }
        let finish = Finish(id:result.gameId,date:Date(),set:catalog?.sourceSet,patch:deck?.patch,
                            place:place,deckID:deck?.id,name:deck?.name,board:board,missing:missing)
        let updated = [finish] + matches.prefix(499)
        if let file {
            try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
            try JSONEncoder().encode(updated).write(to:file,options:.atomic)
        }
        matches = updated
    }

    package mutating func clear() throws {
        if let file {
            do { try FileManager.default.removeItem(at:file) } catch CocoaError.fileNoSuchFile { }
        }
        matches = []
    }
}
