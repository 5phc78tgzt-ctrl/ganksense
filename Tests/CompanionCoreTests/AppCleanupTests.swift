import Foundation
import Testing
@testable import CompanionCore

@Test func demoCleanupRequiresACompleteGeneratedName() {
    let id = UUID().uuidString
    #expect(AppCleanup.isDemoStore("ganksense-demo-" + id))
    #expect(!AppCleanup.isDemoStore("ganksense-demo-notes-" + id))
    #expect(!AppCleanup.isDemoStore("ganksense-demo-saved"))
    #expect(!AppCleanup.isDemoStore("another-demo-" + id))
}

@Test func purgingFallbackDownloadsPreservesOtherFilesAndLinkedDirectories() throws {
    let fm = FileManager.default
    let base = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: base) }
    let root = base.appendingPathComponent("ganksense")
    let other = base.appendingPathComponent("other")
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    try fm.createDirectory(at: other, withIntermediateDirectories: true)
    let table = root.appendingPathComponent("tft-catalog-v1.json")
    let keep = root.appendingPathComponent("keep")
    try Data().write(to: table)
    try Data().write(to: keep)
    try AppCleanup.removeDownloads(caches: nil, temporary: base)
    try AppCleanup.removeDownloads(caches: nil, temporary: base)
    #expect(!fm.fileExists(atPath: table.path))
    #expect(fm.fileExists(atPath: keep.path))
    try fm.removeItem(at: root)
    try fm.createSymbolicLink(at: root, withDestinationURL: other)
    let linked = other.appendingPathComponent("tft-catalog-v1.json")
    try Data().write(to: linked)
    try AppCleanup.removeDownloads(caches: nil, temporary: base)
    #expect(fm.fileExists(atPath: linked.path))
}
