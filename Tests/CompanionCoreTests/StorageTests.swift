import Testing
@testable import CompanionCore

@Suite struct StorageTests {
    @MainActor @Test func unreadablePreferencesDoNotEnableOnlineBuilds() async throws {
        let store = makeTempStore()
        defer { try? unblockStorage(store) }
        _ = await store.loadSettings()
        #expect(await store.issues.isEmpty)
        writeGarbage(store, file: "settings.json")
        let coordinator = makeCoordinator(live: ControlledLive(), store: store)
        coordinator.start()
        defer { coordinator.stop() }
        await coordinator.waitForSettings()
        #expect(coordinator.storageIssues.contains(.settingsRead))
        #expect(!coordinator.settings.useOPGG)
        coordinator.updateSettings(coordinator.settings)
        await coordinator.flushPersistence()
        #expect(!coordinator.storageIssues.contains(.settingsRead))
        #expect(await !reopenStore(store).loadSettings().useOPGG)
    }

    @Test func failedSettingsAccessIsReportedUntilReload() async throws {
        let store = makeTempStore()
        defer { try? unblockStorage(store) }
        try blockStorageFile(store, "settings.json")
        _ = await store.loadSettings()
        #expect(await store.issues.contains(.settingsRead))
        try unblockStorage(store, "settings.json")
        await reopenStore(store).save(Settings(overlayScale: 1.2))
        #expect(await store.loadSettings().overlayScale == 1.2)
        #expect(await store.issues.isEmpty)
    }

    @MainActor @Test func reportsFailedSettingsAndPurgeUntilEachSucceeds() async throws {
        let store = makeTempStore()
        defer { try? unblockStorage(store) }
        let c = makeCoordinator(live: ControlledLive(), store: store)
        try blockStoreDirectory(store)
        c.updateSettings(Settings(overlayScale: 1.2))
        c.purgeHistory()
        await c.flushPersistence()
        #expect(c.storageIssues == [.settings, .purge])
        try unblockStorage(store)
        c.updateSettings(Settings(overlayScale: 1.2))
        await c.flushPersistence()
        #expect(c.storageIssues == [.purge])
        c.purgeHistory()
        await c.flushPersistence()
        #expect(c.storageIssues.isEmpty)
        #expect(await reopenStore(store).loadSettings().overlayScale == 1.2)
    }

    @Test func retryIncludesOnlyTheLatestVersionOfEachUnsavedGame() async throws {
        let store = makeTempStore()
        defer { try? unblockStorage(store) }
        #expect(await store.records().isEmpty)
        try blockStoreDirectory(store)
        await store.append(sampleRecord())
        var updated = sampleRecord()
        updated.win = true
        await store.update(updated)
        #expect(await store.issues == [.history])
        #expect(await store.records().isEmpty)
        try unblockStorage(store)
        await store.append(sampleRecord(id: "next"))
        #expect(await store.issues.isEmpty)
        #expect(await reopenStore(store).records() == [updated, sampleRecord(id: "next")])
    }

    @Test func failedBackupPreservesOriginalUntilARecoveryCopyExists() async throws {
        let store = recoveryStore()
        defer { try? unblockStorage(store) }
        try blockStorageFile(store, "records.corrupt-test.json")
        writeRecordsWithOneBad(store, good: sampleRecord())
        let before = try historyData(store)
        #expect(await store.records() == [sampleRecord()])
        await store.append(sampleRecord(id: "next"))
        #expect(await store.issues == [.history])
        #expect(try historyData(store) == before)
        try unblockStorage(store, "records.corrupt-test.json")
        await store.append(sampleRecord(id: "next"))
        #expect(await store.issues.isEmpty)
        #expect(backupCount(store) == 1)
        #expect(await reopenStore(store).records() == [sampleRecord(), sampleRecord(id: "next")])
    }

    @Test func partialPurgeReportsFailureAndDiscardsPendingWrites() async throws {
        let store = makeTempStore()
        defer { try? unblockStorage(store) }
        await store.purgeHistory()
        #expect(await store.issues.isEmpty)
        try blockStorageFile(store, "records.json")
        await store.append(sampleRecord())
        await store.purgeHistory()
        #expect(await store.issues.contains(.purge))
        #expect(fileNames(store).contains("records.json"))
        try unblockStorage(store, "records.json")
        await store.purgeHistory()
        #expect(await store.issues.isEmpty)
        await store.append(sampleRecord(id: "next"))
        #expect(await reopenStore(store).records() == [sampleRecord(id: "next")])
    }
}

extension StorageTests {
    @Test func retriesPartlyWrittenMonthlyBatchAndProtectsUnexpectedFolders() async throws {
        let store = makeTempStore()
        defer { try? unblockStorage(store) }
        #expect(await store.records().isEmpty)
        let december = "records-2023-12.json"
        try blockStorageFile(store, december)
        let november = (0..<250).map { sampleRecord(id: "game-\($0)") }
        var last = sampleRecord(id: "next")
        last.date = last.date.addingTimeInterval(32 * 86400)
        await store.append(contentsOf: november + [last])
        #expect(await store.issues == [.history])
        #expect(fileNames(store).contains("records-2023-11.json"))
        try unblockStorage(store, december)
        last.win = true
        await store.update(last)
        #expect(await store.issues.isEmpty)
        let saved = await reopenStore(store).records()
        #expect(saved.count == 251)
        #expect(saved.last == last)
        try blockStorageFile(store, "records-2024-01.json")
        await store.purgeHistory()
        #expect(await store.issues.contains(.purge))
        #expect(fileNames(store).contains("records-2024-01.json"))
    }
}
