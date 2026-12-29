import Foundation

/// A single normalized public catalog. Never persists requests, plans, notes or gameplay.
public struct TFTCatalogCache {
    private struct Download: Codable {
        let catalog: TFTCatalog
        let date: Date

        var valid: Bool {
            let c = catalog
            func unique<T: Identifiable>(_ rows: [T]) -> Bool {
                Set(rows.map(\.id)).count == rows.count
            }
            return date.timeIntervalSince1970 > 0 && date <= Date().addingTimeInterval(300)
                && (19...99).contains(c.sourceSet ?? 0)
                && c.version.hasPrefix("Set \(c.sourceSet ?? 0) · CommunityDragon")
                && (40...250).contains(c.units.count) && unique(c.units)
                && c.units.allSatisfy { (1...10).contains($0.cost) && !$0.name.isEmpty && !$0.traits.isEmpty }
                && (20...200).contains(c.items.count) && unique(c.items)
                && c.items.allSatisfy { $0.components.count == 2 }
                && (20...2_000).contains(c.augments.count) && unique(c.augments)
        }
    }

    private let file: URL?
    private static let limit = 2_000_000
    public private(set) var catalog = TFTCatalog.bundled
    public private(set) var fetched: Date?
    public private(set) var restored = false
    public private(set) var saveFailed = false

    public init(directory: URL?) {
        file = directory?.appendingPathComponent("tft-catalog-v1.json")
        guard let file,
              let info = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
              info.isRegularFile == true, let size = info.fileSize, size <= Self.limit,
              let bytes = try? Data(contentsOf: file), bytes.count <= Self.limit,
              let entry = try? JSONDecoder().decode(Download.self, from: bytes), entry.valid else { return }
        catalog = entry.catalog
        fetched = entry.date
        restored = true
    }

    /// Keep a good in-memory refresh even when the cache directory isn't writable.
    public mutating func update(_ next: TFTCatalog?) -> Bool {
        guard let next, let proposed = next.sourceSet else { return false }
        // A stale mirror can serve a complete, otherwise valid older catalog.
        if let current = catalog?.sourceSet {
            guard proposed >= current else { return false }
            if proposed == current, let previous = catalog?.sourceModified {
                guard let modified = next.sourceModified, modified >= previous else { return false }
            }
        }
        let entry = Download(catalog: next, date: Date())
        guard entry.valid else { return false }
        catalog = next
        fetched = entry.date
        restored = false
        saveFailed = false
        if let file {
            do {
                let bytes = try JSONEncoder().encode(entry)
                guard bytes.count <= Self.limit else { saveFailed = true; return true }
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                        withIntermediateDirectories: true)
                try bytes.write(to: file, options: .atomic)
            } catch {
                saveFailed = true
            }
        }
        return true
    }

    /// The caller deletes the app's entire cache directory as part of the privacy action.
    public mutating func reset() {
        catalog = TFTCatalog.bundled
        fetched = nil
        restored = false
        saveFailed = false
    }
}
