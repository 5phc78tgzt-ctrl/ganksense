import Foundation


public enum OverlayAnchor: String, Codable, CaseIterable, Sendable {
    case rightUpper, rightMiddle, leftUpper, topCenter
}

/// how the champ select banner is laid out: `auto` picks the slim bar when the full banner doesn't fit above the client.
public enum BannerStyle: String, Codable, CaseIterable, Sendable {
    case auto, full, slim
}

public struct Settings: Codable, Sendable, Equatable {
    /// goal for the next game. `nil` = no goal coach.
    public var goal: Goal?
    /// target per goal preset, keyed by goal preset raw value (e.g. "csat10"). one global target per preset;
    /// it takes precedence over `goal.target` (see effective goal()).
    public var goalTargets: [String: Double]
    /// minute per time-based goal preset, keyed like `goalTargets`; missing = the preset's default minute.
    public var goalMinutes: [String: Int]
    public var tilt: TiltSettings
    public var overlayEnabled: Bool
    public var overlayCorner: OverlayAnchor
    public var overlayScale: Double
    /// show the informational "enemy jungler last seen" line in the overlay.
    public var showJunglerLine: Bool
    /// show the overlay for as long as tab is held in game (reads the tab key state only while league is in front).
    public var showWhileHoldingTab: Bool
    /// show the item gold lead card while tab is held.
    public var showGoldLead = true
    public var useOPGG: Bool
    public var bannerStyle: BannerStyle = .auto
    /// accept the ready check as soon as it opens.
    public var autoAccept = false
    /// a notification when a match is found while the client is not in front.
    public var notifyMatchFound = true
    /// ask ganksense.app once a day whether a newer version exists.
    public var checkForUpdates = true
    public var launchAtLogin: Bool
    public var fullscreenTipShown: Bool

    public init(goal: Goal? = nil, goalTargets: [String: Double] = [:], goalMinutes: [String: Int] = [:], tilt: TiltSettings = TiltSettings(),
                overlayEnabled: Bool = true, overlayCorner: OverlayAnchor = .rightUpper, overlayScale: Double = 1.0,
                useOPGG: Bool = true, launchAtLogin: Bool = false,
                fullscreenTipShown: Bool = false, showJunglerLine: Bool = true, showWhileHoldingTab: Bool = true) {
        self.goal = goal; self.goalTargets = goalTargets; self.goalMinutes = goalMinutes; self.tilt = tilt
        self.overlayEnabled = overlayEnabled; self.overlayCorner = overlayCorner; self.overlayScale = overlayScale
        self.showWhileHoldingTab = showWhileHoldingTab; self.useOPGG = useOPGG; self.launchAtLogin = launchAtLogin
        self.fullscreenTipShown = fullscreenTipShown; self.showJunglerLine = showJunglerLine
    }

    /// stored target for a preset, else the preset's default.
    public func target(for preset: GoalPreset) -> Double {
        goalTargets[preset.rawValue] ?? preset.defaultTarget
    }

    /// stored minute for a time-based preset, else its default; nil for presets without a minute.
    public func minutes(for preset: GoalPreset) -> Int? {
        guard let d = preset.defaultMinutes else { return nil }
        return goalMinutes[preset.rawValue] ?? d
    }

    /// the goal actually tracked in a game: `goal` with its preset's stored target and minute applied.
    public func effectiveGoal() -> Goal? {
        guard let g = goal else { return nil }
        return Goal(preset: g.preset, target: goalTargets[g.preset.rawValue] ?? g.target,
                    minutes: goalMinutes[g.preset.rawValue] ?? g.minutes)
    }

    /// picker and settings title with the stored minute applied.
    public func title(for preset: GoalPreset) -> String {
        Goal(preset: preset, target: target(for: preset), minutes: minutes(for: preset)).title
    }

    /// sets the global minute for a time-based preset; also updates `goal` when it uses that preset.
    public mutating func setMinutes(_ value: Int, for preset: GoalPreset) {
        guard preset.hasMinutes else { return }
        let m = Goal.clamp(value)
        goalMinutes[preset.rawValue] = m
        if goal?.preset == preset { goal?.minutes = m }
    }

    /// sets the global target for a preset; also updates `goal` when it uses that preset.
    public mutating func setTarget(_ value: Double, for preset: GoalPreset) {
        goalTargets[preset.rawValue] = value
        if goal?.preset == preset { goal?.target = value }
    }

    /// clears every stored target; the current goal goes back to its preset's default.
    public mutating func resetTargets() {
        goalTargets = [:]
        goalMinutes = [:]
        if let p = goal?.preset { goal?.target = p.defaultTarget; goal?.minutes = p.defaultMinutes }
    }

    private enum CodingKeys: String, CodingKey {
        case goal, goalTargets, goalMinutes, tilt, overlayEnabled, overlayCorner, overlayScale, useOPGG
        case launchAtLogin, fullscreenTipShown, showJunglerLine, showWhileHoldingTab, showGoldLead, bannerStyle
        case autoAccept, notifyMatchFound, checkForUpdates
    }

    /// every key optional: a missing or unreadable value falls back to its default instead of failing the whole file.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Settings()
        goal = (try? c.decodeIfPresent(Goal.self, forKey: .goal)) ?? nil
        goalTargets = (try? c.decodeIfPresent([String: Double].self, forKey: .goalTargets)) ?? d.goalTargets
        goalMinutes = (try? c.decodeIfPresent([String: Int].self, forKey: .goalMinutes)) ?? d.goalMinutes
        tilt = (try? c.decodeIfPresent(TiltSettings.self, forKey: .tilt)) ?? d.tilt
        overlayEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .overlayEnabled)) ?? d.overlayEnabled
        overlayCorner = (try? c.decodeIfPresent(OverlayAnchor.self, forKey: .overlayCorner)) ?? d.overlayCorner
        overlayScale = (try? c.decodeIfPresent(Double.self, forKey: .overlayScale)) ?? d.overlayScale
        useOPGG = (try? c.decodeIfPresent(Bool.self, forKey: .useOPGG)) ?? d.useOPGG
        launchAtLogin = (try? c.decodeIfPresent(Bool.self, forKey: .launchAtLogin)) ?? d.launchAtLogin
        fullscreenTipShown = (try? c.decodeIfPresent(Bool.self, forKey: .fullscreenTipShown)) ?? d.fullscreenTipShown
        showJunglerLine = (try? c.decodeIfPresent(Bool.self, forKey: .showJunglerLine)) ?? d.showJunglerLine
        showWhileHoldingTab = (try? c.decodeIfPresent(Bool.self, forKey: .showWhileHoldingTab)) ?? d.showWhileHoldingTab
        showGoldLead = (try? c.decodeIfPresent(Bool.self, forKey: .showGoldLead)) ?? d.showGoldLead
        bannerStyle = (try? c.decodeIfPresent(BannerStyle.self, forKey: .bannerStyle)) ?? d.bannerStyle
        autoAccept = (try? c.decodeIfPresent(Bool.self, forKey: .autoAccept)) ?? d.autoAccept
        notifyMatchFound = (try? c.decodeIfPresent(Bool.self, forKey: .notifyMatchFound)) ?? d.notifyMatchFound
        checkForUpdates = (try? c.decodeIfPresent(Bool.self, forKey: .checkForUpdates)) ?? d.checkForUpdates
    }
}


public struct GameRecord: Codable, Sendable, Identifiable, Equatable {
    /// `"<start epoch seconds>-<champion id>"`; stable across reconnects within one game.
    public var id: String
    /// game start (wall clock).
    public var date: Date
    /// data dragon champion id (e.g. "jinx").
    public var champion: String
    public var role: Role?
    /// from the game end event (result "win"/"lose"); nil when the game ended without one.
    public var win: Bool?
    /// latched goal result; nil when no goal was set or the game is void.
    public var goalResult: GoalProgress?
    public var deaths: [DeathEvent]
    public var durationSec: Double
    /// remake / early end (< 5 min): excluded from goal streaks and session stats.
    public var isVoid: Bool
    /// roster and kill/objective events (champion names only) the likely death causes are estimated from; nil when
    /// no event log was captured (previews).
    public var context: GameContext?

    public init(id: String, date: Date, champion: String, role: Role?, win: Bool?, goalResult: GoalProgress?,
                deaths: [DeathEvent], durationSec: Double, isVoid: Bool, context: GameContext? = nil) {
        self.id = id; self.date = date; self.champion = champion; self.role = role; self.win = win
        self.goalResult = goalResult; self.deaths = deaths; self.durationSec = durationSec; self.isVoid = isVoid
        self.context = context
    }
}


/// Safe to display directly. File names, account names and system errors stay out of the UI.
public enum StorageIssue: String, Sendable, CaseIterable {
    case settingsRead = "Couldn’t load settings. Online builds are off until you review settings."
    case settings = "Couldn’t save settings. Check disk space and try again."
    case history = "Game history may be incomplete or unsaved. Check disk space and folder access."
    case purge = "Couldn’t delete all game history. Check folder access and try again."
}

/// json persistence under one directory (`settings.json`, `records.json`). writes are atomic. a corrupt settings
/// file reads as defaults. records decode one by one: unreadable (corrupt) ones are
/// skipped, and the original file is first copied to `records.corrupt-<uuid>.json` so no history is lost.
public actor Store {
    public nonisolated let directory: URL
    public private(set) var issues: Set<StorageIssue> = []
    private var cachedRecords: [GameRecord]?
    /// Retry after a failed read without replacing unreadable history with an empty file.
    private var pendingRecords: [GameRecord] = []

    /// ~/library/application support/<app name>/
    public static var defaultDirectory: URL {
        applicationSupport.appendingPathComponent(AppInfo.name, isDirectory: true)
    }

    private static var applicationSupport: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
    }

    private let backupID: @Sendable () -> String

    public init(directory: URL) {
        self.init(directory: directory, backupID: { UUID().uuidString })
    }

    init(directory: URL, backupID: @escaping @Sendable () -> String) {
        self.directory = directory
        self.backupID = backupID
    }

    private var settingsURL: URL { directory.appendingPathComponent("settings.json") }
    private var recordsURL: URL { directory.appendingPathComponent("records.json") }

    public func loadSettings() -> Settings {
        do {
            let data = try Data(contentsOf: settingsURL)
            let settings = try JSONDecoder().decode(Settings.self, from: data)
            issues.remove(.settingsRead)
            return settings
        } catch CocoaError.fileReadNoSuchFile {
            issues.remove(.settingsRead)
            return Settings()
        } catch {
            // Corruption or a permissions error is different from a first launch.
            issues.insert(.settingsRead)
            return Settings()
        }
    }

    public func save(_ s: Settings) {
        do {
            try write(s, to: settingsURL)
            issues.remove(.settings)
            issues.remove(.settingsRead)
        } catch {
            issues.insert(.settings)
        }
    }

    public func records() -> [GameRecord] {
        if let cachedRecords { return cachedRecords }
        let data: Data
        do {
            data = try Data(contentsOf: recordsURL)
        } catch CocoaError.fileReadNoSuchFile {
            cachedRecords = []
            return []
        } catch {
            issues.insert(.history)
            return []
        }
        let boxes = try? JSONDecoder().decode([LossyRecord].self, from: data)
        let loaded = boxes?.compactMap(\.value) ?? []
        if boxes == nil || loaded.count != boxes?.count {
            let backup = directory.appendingPathComponent("records.corrupt-\(backupID()).json")
            do {
                try data.write(to: backup, options: .atomic)
            } catch {
                // Do not cache until a subsequent read succeeds. Refuse to overwrite the original.
                issues.insert(.history)
                return loaded
            }
        }
        cachedRecords = loaded
        return loaded
    }

    /// A record whose id already exists replaces it. Retry any unsaved records on the next write.
    public func append(_ r: GameRecord) {
        var all = records()
        if let i = pendingRecords.firstIndex(where: { $0.id == r.id }) { pendingRecords[i] = r }
        else { pendingRecords.append(r) }
        guard cachedRecords != nil else { return }
        for record in pendingRecords {
            if let i = all.firstIndex(where: { $0.id == record.id }) { all[i] = record }
            else { all.append(record) }
        }
        do {
            try write(all, to: recordsURL)
            cachedRecords = all
            pendingRecords = []
            issues.remove(.history)
        } catch {
            issues.insert(.history)
        }
    }

    /// replaces the record with the same id; no-op if absent.
    public func update(_ r: GameRecord) {
        guard records().contains(where: { $0.id == r.id }) || pendingRecords.contains(where: { $0.id == r.id }) else { return }
        append(r)
    }

    /// Delete only history and backups. Never resurrect unsaved games after a purge.
    public func purgeHistory() {
        pendingRecords = []
        cachedRecords = nil
        let fm = FileManager.default
        let files: [String]
        do {
            files = try fm.contentsOfDirectory(atPath: directory.path)
        } catch CocoaError.fileReadNoSuchFile {
            files = []
        } catch {
            issues.insert(.purge)
            return
        }
        var failed = false
        for name in files where name == "records.json" || (name.hasPrefix("records.corrupt-") && name.hasSuffix(".json")) {
            let url = directory.appendingPathComponent(name)
            do {
                // Never recursively delete an unexpected folder at a file path.
                guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                    throw CocoaError(.fileWriteUnknown)
                }
                try fm.removeItem(at: url)
            } catch {
                failed = true
            }
        }
        if failed {
            issues.insert(.purge)
            return
        }
        cachedRecords = []
        issues.remove(.purge)
        issues.remove(.history)
    }

    private func write<T: Encodable>(_ value: T, to url: URL) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try enc.encode(value)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}

/// one element of `records.json`: nil when that record doesn't decode.
private struct LossyRecord: Decodable {
    let value: GameRecord?
    init(from decoder: Decoder) throws { value = try? GameRecord(from: decoder) }
}
