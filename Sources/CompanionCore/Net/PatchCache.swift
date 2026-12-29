import Foundation

/// caches with one folder per patch ("16.24.1").
public enum PatchCache {
    /// keeps the newest `keep` patch folders and drops the rest, so a cache stops growing by a patch's worth of files
    /// every two weeks. folders not named like a patch are left alone.
    public static func prune(_ root: URL, keep: Int = 2) {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: root.path) else { return }
        let versions = names.compactMap { name in parts(name).map { (name, $0) } }
            .sorted { $0.1.lexicographicallyPrecedes($1.1) }
        for (name, _) in versions.dropLast(keep) {
            try? fm.removeItem(at: root.appendingPathComponent(name, isDirectory: true))
        }
    }

    static func isPatch(_ name: String) -> Bool { parts(name) != nil }

    private static func parts(_ name: String) -> [Int]? {
        let comps = name.split(separator: ".", omittingEmptySubsequences: false)
        let nums = comps.compactMap { Int($0) }
        return comps.count >= 2 && nums.count == comps.count ? nums : nil
    }
}
