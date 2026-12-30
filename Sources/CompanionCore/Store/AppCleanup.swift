import Foundation
import Synchronization

/// A download takes its generation before starting I/O. Deleting the caches invalidates
/// earlier downloads and waits for any atomic write already in progress.
public final class DownloadCache: Sendable {
    public static let shared = DownloadCache()
    private let current = Mutex<UInt64>(0)
    public var generation: UInt64 { current.withLock { $0 } }

    public func write(_ data: Data, to file: URL, generation: UInt64) {
        current.withLock { value in
            guard value == generation, !Task.isCancelled else { return }
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
    }

    func purge(_ remove: () throws -> Void) rethrows {
        try current.withLock { value in
            value &+= 1
            try remove()
        }
    }
}

public enum AppCleanup {
    public static func isDemoStore(_ name: String) -> Bool {
        let prefix = "\(AppInfo.name)-demo-"
        return name.hasPrefix(prefix) && UUID(uuidString: String(name.dropFirst(prefix.count))) != nil
    }

    public static func removeDownloads() throws {
        let fm = FileManager.default
        try DownloadCache.shared.purge {
            try removeDownloads(caches: fm.urls(for: .cachesDirectory, in: .userDomainMask).first,
                                temporary: fm.temporaryDirectory)
        }
    }

    static func removeDownloads(caches: URL?, temporary: URL) throws {
        let fm = FileManager.default
        func remove(_ path: URL) throws {
            do { try fm.removeItem(at: path) }
            catch CocoaError.fileNoSuchFile { }
        }
        if let caches {
            try remove(caches.appendingPathComponent(AppInfo.name, isDirectory: true))
        }
        // A previous launch may have used the temporary directory as a fallback.
        // Leave unrelated files alone and never follow a link at the cache root.
        let root = temporary.appendingPathComponent(AppInfo.name, isDirectory: true)
        guard fm.fileExists(atPath: root.path) else { return }
        let info = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard info.isDirectory == true, info.isSymbolicLink == false else { return }
        for name in ["ddragon", "opgg", "icons", "tft-catalog-v1.json", "tft-catalog-v2.json", "tft-meta-v1.json", "tft-art"] {
            try remove(root.appendingPathComponent(name))
        }
    }
}
