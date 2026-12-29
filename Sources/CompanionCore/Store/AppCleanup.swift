import Foundation

public enum AppCleanup {
    public static func isDemoStore(_ name: String) -> Bool {
        let prefix = "\(AppInfo.name)-demo-"
        return name.hasPrefix(prefix) && UUID(uuidString: String(name.dropFirst(prefix.count))) != nil
    }

    public static func removeDownloads() throws {
        let fm = FileManager.default
        try removeDownloads(caches: fm.urls(for: .cachesDirectory, in: .userDomainMask).first,
                            temporary: fm.temporaryDirectory)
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
        for name in ["ddragon", "opgg", "icons", "tft-catalog-v1.json"] {
            try remove(root.appendingPathComponent(name))
        }
    }
}
