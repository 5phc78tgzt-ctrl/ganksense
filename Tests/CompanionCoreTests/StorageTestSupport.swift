import Foundation
@testable import CompanionCore

/// Use a file where a directory is expected, or vice versa, even when running as root.
func blockStoreDirectory(_ store: Store) throws {
    try Data().write(to: URL(fileURLWithPath: store.directory.path))
}

func blockStorageFile(_ store: Store, _ name: String) throws {
    try FileManager.default.createDirectory(at: store.directory.appendingPathComponent(name),
                                            withIntermediateDirectories: true)
}

func unblockStorage(_ store: Store, _ name: String? = nil) throws {
    let path = name.map { store.directory.appendingPathComponent($0) } ?? store.directory
    try FileManager.default.removeItem(atPath: path.path)
}

func recoveryStore() -> Store {
    Store(directory: makeTempStore().directory, backupID: { "test" })
}

func reopenStore(_ store: Store) -> Store { Store(directory: store.directory) }

func historyData(_ store: Store) throws -> Data {
    try Data(contentsOf: store.directory.appendingPathComponent("records.json"))
}
