import Foundation


public enum OverlayAnchor: String, Codable, CaseIterable, Sendable {
    case rightUpper, rightMiddle, leftUpper, topCenter
}

/// how the champ select banner is laid out: `auto` picks the slim bar when the full banner doesn't fit above the client.
public enum BannerStyle: String, Codable, CaseIterable, Sendable {
    case auto, full, slim
}

public struct Settings: Codable, Sendable, Equatable {
    public private(set) var schemaVersion = 3
    package var lastGameLocale: String?
    package var languageMode: UILanguage = .game
    package var clientItems: Bool = true
    package var artEnabled: Bool = true
    package var tftFavorites = Set<String>()
    package var tftSaved = [String:TFTPreferences]()
    package var autoTFT: Bool = true
    package var showGear: Bool = true
    package var layoutProfile: String = "1"
    package var splitMoments: Bool = false
    package var hudLayouts: [String:[String:HUDPlacement]] = [:]
    package var gearPositions: [String:HUDPlacement] = [:]
    package var markModifiers: [String:HUDModifier] = [:]
    package var coachEnabled: Bool = true

    /// goal for the next game. `nil` = no goal coach.
    public var goal: Goal?
    /// target per goal preset, keyed by goal preset raw value (e.g. "csat10"). one global target per preset;
    /// it takes precedence over `goal.target` (see effective goal()).
    public var goalTargets: [String: Double]
    /// minute per time-based goal preset, keyed like `goalTargets`; missing = the preset's default minute.
    public var goalMinutes: [String: Int]
    public var tilt: TiltSettings
    public var gameDisplay = ""
    public var showShopOverlay = true
    package var shopButton: ShopButton?
    public var quickHUD = true
    public var cardMoments = [String: Bool]()
    public var minimapLeft = false
    public var leagueHUDSize = 1.0
    public var panelOpacity = 0.86
    public var skillReminder = true
    public var shortcutKeys: [String: Int] = [:]
    public var hudMenuShortcut: HUDMenuShortcut = .commandOptionComma
    public var laneShortcuts = false
    public var clickToPin = true
    public var wardAllRoles = false
    /// Explicit recovery from the companion-only setup. Keep the requested game
    /// monitor, companion, layout, and any extra pins the player has selected.
    package mutating func restoreGameHUD() {
        overlayEnabled = true
        showWhileHoldingTab = true
        showJunglerLine = true
        persistentCards.formUnion(OverlayModule.recommended)
    }

    /// Only preferences available under Overlay. Goals, history, account and
    /// privacy choices, practice targets and TFT plans are independent.
    package mutating func resetOverlay() {
        let defaults = Settings()
        overlayEnabled = defaults.overlayEnabled
        shortcutKeys = [:]
        showGear = defaults.showGear
        layoutProfile = defaults.layoutProfile
        splitMoments = defaults.splitMoments
        hudLayouts = defaults.hudLayouts
        gearPositions = defaults.gearPositions
        markModifiers = defaults.markModifiers
        coachEnabled = defaults.coachEnabled

        cardMoments = [:]
        panelOpacity = defaults.panelOpacity
        minimapLeft = false
        leagueHUDSize = 1
        skillReminder = true
        quickHUD = defaults.quickHUD
        hudMenuShortcut = defaults.hudMenuShortcut
        gameDisplay = defaults.gameDisplay
        companionDisplay = defaults.companionDisplay
        overlayCorner = defaults.overlayCorner
        overlayScale = defaults.overlayScale
        overlayPreset = defaults.overlayPreset
        riftOrder = defaults.riftOrder
        aramOrder = defaults.aramOrder
        riftRails = defaults.riftRails
        aramRails = defaults.aramRails
        persistentCards = defaults.persistentCards
        showJunglerLine = defaults.showJunglerLine
        highlightLaneEvents = defaults.highlightLaneEvents
        clickToPin = defaults.clickToPin
        laneShortcuts = defaults.laneShortcuts
        wardAllRoles = defaults.wardAllRoles
        shopButton = nil
        showShopOverlay = defaults.showShopOverlay
        showWhileHoldingTab = defaults.showWhileHoldingTab
        showGoldLead = defaults.showGoldLead
        showObjectiveTimers = defaults.showObjectiveTimers
        buffShortcuts = defaults.buffShortcuts
        pickupSeconds = defaults.pickupSeconds
        heldSeconds = defaults.heldSeconds
        campSeconds = defaults.campSeconds
        bannerStyle = defaults.bannerStyle
    }

    package var jungleLineEnabled: Bool {
        get { showJunglerLine }
        set {
            showJunglerLine = newValue
            if newValue { persistentCards.insert(.jungler) }
        }
    }

    package func isPinned(_ module: OverlayModule) -> Bool {
        isSelected(module, for: .alive)
    }

    private func sourceEnabled(_ module: OverlayModule) -> Bool {
        (module != .jungler || showJunglerLine) && (module != .gold || showGoldLead)
    }

    package func isSelected(_ card: OverlayModule, for moment: OverlayMoment) -> Bool {
        guard sourceEnabled(card) else { return false }
        return moment.includes(card, preset: overlayPreset, pins: moment.pins(lane: persistentCards, temporary: nil),
                               custom: cardMoments)
    }

    package mutating func select(_ card: OverlayModule, for moment: OverlayMoment, enabled: Bool) {
        if moment == .alive {
            if isPinned(card) != enabled { togglePin(card) }
        } else {
            if card == .jungler && enabled { showJunglerLine = true }
            if card == .gold && enabled { showGoldLead = true }
            cardMoments[moment.rawValue + "." + card.rawValue] = enabled
        }
    }

    package mutating func togglePin(_ module: OverlayModule) {
        let remove = isPinned(module)
        if module == .spike { cardMoments["alive.spike"] = !remove }
        if remove {
            persistentCards.remove(module)
        } else {
            persistentCards.insert(module)
            if module == .jungler { showJunglerLine = true }
            if module == .gold { showGoldLead = true }
        }
    }

    private var pinnedCards = OverlayModule.recommended
    package var persistentCards: Set<OverlayModule> {
        get {
            var cards = pinnedCards
            if pinGoal { cards.insert(.goal) }
            if pinPace { cards.insert(.pace) }
            if pinTips { cards.insert(.coaching) }
            return cards
        }
        set {
            pinnedCards = newValue
            pinGoal = pinnedCards.remove(.goal) != nil
            pinPace = pinnedCards.remove(.pace) != nil
            pinTips = pinnedCards.remove(.coaching) != nil
        }
    }
    public var overlayPreset: OverlayPreset = .standard
    public var pinGoal = false
    public var pinPace = false
    public var pinTips = false
    public var practiceRates = [String: PracticeRates]()
    public var riftOrder: [OverlayModule] = []
    public var aramOrder: [OverlayModule] = []
    public var riftRails: [String: OverlayRail] = [:]
    public var aramRails: [String: OverlayRail] = [:]
    public var companionDisplay = ""
    public var overlayEnabled: Bool
    public var overlayCorner: OverlayAnchor
    public var overlayScale: Double
    /// show the informational "enemy jungler last seen" line in the overlay.
    public var showJunglerLine: Bool
    public var highlightLaneEvents = true
    /// show the overlay for as long as tab is held in game (reads the tab key state only while league is in front).
    public var showWhileHoldingTab: Bool
    /// show the item gold lead card on Tab and while dead.
    public var showGoldLead = true
    public var showObjectiveTimers = true
    public var buffShortcuts = false
    public var pickupSeconds = 240
    public var heldSeconds = 120
    public var campSeconds = 300
    public var setupComplete = true
    public var useOPGG: Bool
    public var flashSlot = FlashSlot.keep
    public var bannerStyle: BannerStyle = .auto
    /// accept the ready check as soon as it opens.
    public var autoAccept = false
    /// a notification when a match is found while the client is not in front.
    public var notifyMatchFound = true
    /// ask GitHub once a day whether a newer version exists.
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
        case tftFavorites, tftSaved, lastGameLocale, languageMode, clientItems, artEnabled, autoTFT, showGear, layoutProfile, splitMoments, hudLayouts, gearPositions, markModifiers, coachEnabled
        case schemaVersion, shortcutKeys, minimapLeft, leagueHUDSize, panelOpacity, cardMoments, skillReminder
        case pinnedCards, laneShortcuts, clickToPin, wardAllRoles
        case gameDisplay, quickHUD, hudMenuShortcut, shopButton, showShopOverlay, overlayPreset, riftOrder, aramOrder, companionDisplay
        case highlightLaneEvents, showObjectiveTimers, buffShortcuts, pickupSeconds, heldSeconds, campSeconds
        case flashSlot
        case pinGoal, pinPace, pinTips, practiceRates, riftRails, aramRails
        case goal, goalTargets, goalMinutes, tilt, overlayEnabled, overlayCorner, overlayScale, useOPGG
        case launchAtLogin, fullscreenTipShown, showJunglerLine, showWhileHoldingTab, showGoldLead, bannerStyle
        case setupComplete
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
        companionDisplay = (try? c.decode(String.self, forKey: .companionDisplay)) ?? ""
        pinnedCards = (try? c.decode([String].self, forKey: .pinnedCards)).map { Set($0.compactMap(OverlayModule.init(rawValue:))) } ?? OverlayModule.recommended
        laneShortcuts = (try? c.decode(Bool.self, forKey: .laneShortcuts)) ?? false
        clickToPin = (try? c.decode(Bool.self, forKey: .clickToPin)) ?? true
        wardAllRoles = (try? c.decode(Bool.self, forKey: .wardAllRoles)) ?? false
        if !c.contains(.schemaVersion), pinnedCards == [.vision, .jungler, .nextBuy] { pinnedCards = OverlayModule.recommended }
        cardMoments = (try? c.decode([String: Bool].self, forKey: .cardMoments)) ?? [:]
        minimapLeft = (try? c.decode(Bool.self, forKey: .minimapLeft)) ?? false
        skillReminder = (try? c.decode(Bool.self, forKey: .skillReminder)) ?? true
        leagueHUDSize = min(1.3, max(0.7, (try? c.decode(Double.self, forKey: .leagueHUDSize)) ?? 1))
        panelOpacity = min(1, max(0.6, (try? c.decode(Double.self, forKey: .panelOpacity)) ?? 0.86))
        shortcutKeys = ((try? c.decode([String: Int].self, forKey: .shortcutKeys)) ?? [:]).filter { (0...127).contains($0.value) }
        tftFavorites = (try? c.decode(Set<String>.self,forKey:.tftFavorites)) ?? []
        tftSaved = (try? c.decode([String:TFTPreferences].self,forKey:.tftSaved)) ?? [:]
        lastGameLocale = try? c.decode(String.self, forKey:.lastGameLocale)
        languageMode = (try? c.decode(UILanguage.self, forKey: .languageMode)) ?? d.languageMode
        clientItems = (try? c.decode(Bool.self, forKey: .clientItems)) ?? d.clientItems
        artEnabled = (try? c.decode(Bool.self, forKey: .artEnabled)) ?? d.artEnabled
        autoTFT = (try? c.decode(Bool.self, forKey: .autoTFT)) ?? d.autoTFT
        showGear = (try? c.decode(Bool.self, forKey: .showGear)) ?? d.showGear
        layoutProfile = (try? c.decode(String.self, forKey: .layoutProfile)) ?? d.layoutProfile
        splitMoments = (try? c.decode(Bool.self, forKey: .splitMoments)) ?? d.splitMoments
        hudLayouts = (try? c.decode([String:[String:HUDPlacement]].self, forKey: .hudLayouts)) ?? d.hudLayouts
        gearPositions = (try? c.decode([String:HUDPlacement].self, forKey: .gearPositions)) ?? d.gearPositions
        markModifiers = (try? c.decode([String:HUDModifier].self, forKey: .markModifiers)) ?? d.markModifiers
        coachEnabled = (try? c.decode(Bool.self, forKey: .coachEnabled)) ?? d.coachEnabled
        shortcutKeys = shortcutKeys.filter { name, code in
            ["Scoreboard","Shop"].contains(name) || !Self.numbers.contains(code)
        }
        quickHUD = (try? c.decode(Bool.self, forKey: .quickHUD)) ?? true
        hudMenuShortcut = (try? c.decode(HUDMenuShortcut.self, forKey: .hudMenuShortcut)) ?? d.hudMenuShortcut
        shopButton = try? c.decode(ShopButton.self, forKey: .shopButton)
        showShopOverlay = (try? c.decode(Bool.self, forKey: .showShopOverlay)) ?? d.showShopOverlay
        gameDisplay = (try? c.decode(String.self, forKey: .gameDisplay)) ?? ""
        overlayPreset = (try? c.decode(OverlayPreset.self, forKey: .overlayPreset)) ?? .standard
        riftOrder = (try? c.decode([String].self, forKey: .riftOrder))?.compactMap(OverlayModule.init(rawValue:)) ?? []
        aramOrder = (try? c.decode([String].self, forKey: .aramOrder))?.compactMap(OverlayModule.init(rawValue:)) ?? []
        pinTips = (try? c.decode(Bool.self, forKey: .pinTips)) ?? false
        pinPace = (try? c.decode(Bool.self, forKey: .pinPace)) ?? false
        practiceRates = (try? c.decode([String: PracticeRates].self, forKey: .practiceRates)) ?? [:]
        pinGoal = (try? c.decode(Bool.self, forKey: .pinGoal)) ?? false
        riftRails = (try? c.decode([String: String].self, forKey: .riftRails))?.compactMapValues(OverlayRail.init(rawValue:)) ?? [:]
        aramRails = (try? c.decode([String: String].self, forKey: .aramRails))?.compactMapValues(OverlayRail.init(rawValue:)) ?? [:]
        overlayEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .overlayEnabled)) ?? d.overlayEnabled
        overlayCorner = (try? c.decodeIfPresent(OverlayAnchor.self, forKey: .overlayCorner)) ?? d.overlayCorner
        overlayScale = (try? c.decodeIfPresent(Double.self, forKey: .overlayScale)) ?? d.overlayScale
        setupComplete = (try? c.decode(Bool.self, forKey: .setupComplete)) ?? c.contains(.useOPGG)
        useOPGG = setupComplete && ((try? c.decode(Bool.self, forKey: .useOPGG)) ?? false)
        launchAtLogin = (try? c.decodeIfPresent(Bool.self, forKey: .launchAtLogin)) ?? d.launchAtLogin
        fullscreenTipShown = (try? c.decodeIfPresent(Bool.self, forKey: .fullscreenTipShown)) ?? d.fullscreenTipShown
        showJunglerLine = (try? c.decodeIfPresent(Bool.self, forKey: .showJunglerLine)) ?? d.showJunglerLine
        showWhileHoldingTab = (try? c.decodeIfPresent(Bool.self, forKey: .showWhileHoldingTab)) ?? d.showWhileHoldingTab
        showGoldLead = (try? c.decodeIfPresent(Bool.self, forKey: .showGoldLead)) ?? d.showGoldLead
        highlightLaneEvents = (try? c.decode(Bool.self, forKey: .highlightLaneEvents)) ?? true
        showObjectiveTimers = (try? c.decode(Bool.self, forKey: .showObjectiveTimers)) ?? true
        buffShortcuts = (try? c.decode(Bool.self, forKey: .buffShortcuts)) ?? false
        let pickup = (try? c.decode(Int.self, forKey: .pickupSeconds)) ?? d.pickupSeconds
        // Previously 60s was the shipped default and the picker stopped at 180s.
        pickupSeconds = !c.contains(.pinnedCards) && pickup == 60 ? 240 : min(300, max(5, pickup))
        heldSeconds = min(300, max(5, (try? c.decode(Int.self, forKey: .heldSeconds)) ?? d.heldSeconds))
        campSeconds = min(600, max(5, (try? c.decode(Int.self, forKey: .campSeconds)) ?? d.campSeconds))
        flashSlot = (try? c.decodeIfPresent(FlashSlot.self, forKey: .flashSlot)) ?? .keep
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
    public var note: String?
    /// Own observations keyed by minute. No entry means the local client missed that checkpoint.
    public var checkpoints: [Int: FarmCheckpoint]?
    /// Local scoreboard samples keyed by whole minute. Missing on older records.
    public var paceMinutes: [Int: PaceSample]?
    public var score: Scoreline?
    public var queueID: Int?
    public var rank: RankedResult?
    public var tierPace: TierPace?
    public var timeline: ReviewTimeline?
    public var confirmedByClient: Bool?
    public var imported: Bool?
    public var clientGameID: Int64?

    private var roster: [String]? {
        guard let players = context?.participants, !players.isEmpty else { return nil }
        return players.map { ($0.isAlly ? "+" : "-") + ($0.championID ?? $0.champion).lowercased() }.sorted()
    }

    func mergingGame(in records: [GameRecord]) -> GameRecord {
        guard let old = records.first(where: { other in
            if let a = clientGameID, let b = other.clientGameID { return a > 0 && a == b }
            guard abs(other.date.timeIntervalSince(date)) <= 120,
                  champion.caseInsensitiveCompare(other.champion) == .orderedSame,
                  let roster else { return false }
            return roster == other.roster
        }), old.id != id else { return self }
        var result = self
        result.id = old.id
        result.date = old.date
        result.clientGameID = clientGameID ?? old.clientGameID
        result.note = old.note ?? note
        result.goalResult = goalResult ?? old.goalResult
        result.win = win ?? old.win
        result.role = role ?? old.role
        result.score = score ?? old.score
        result.queueID = queueID ?? old.queueID
        result.timeline = timeline ?? old.timeline
        result.rank = rank ?? old.rank
        result.tierPace = tierPace ?? old.tierPace
        result.confirmedByClient = confirmedByClient ?? old.confirmedByClient
        if let prior = old.checkpoints { result.checkpoints = prior.merging(checkpoints ?? [:]) { _, new in new } }
        if let prior = old.paceMinutes { result.paceMinutes = prior.merging(paceMinutes ?? [:]) { _, new in new } }
        if (context?.events.count ?? -1) < (old.context?.events.count ?? -1) { result.context = old.context }
        if old.deaths.count > deaths.count { result.deaths = old.deaths }
        return result
    }

    public init(id: String, date: Date, champion: String, role: Role?, win: Bool?, goalResult: GoalProgress?,
                deaths: [DeathEvent], durationSec: Double, isVoid: Bool, context: GameContext? = nil) {
        self.id = id; self.date = date; self.champion = champion; self.role = role; self.win = win
        self.goalResult = goalResult; self.deaths = deaths; self.durationSec = durationSec; self.isVoid = isVoid
        self.context = context
    }
}


/// Safe to display directly. File names, account names and system errors stay out of the UI.
public enum StorageIssue: String, Sendable, CaseIterable {
    case recovered = "Recovered game history. The original file was backed up locally."
    case settingsRead = "Couldn’t load settings. Online builds are off until you review settings."
    case settings = "Couldn’t save settings. Check disk space and try again."
    case history = "Game history may be incomplete or unsaved. Check disk space and folder access."
    case purge = "Couldn’t delete all game history. Check folder access and try again."
}

/// Keep small histories in records.json. Beyond 250 games, write only the months that change.
/// Read monthly files after the original, so a newer value for the same ID takes precedence.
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

    private let backupID: (@Sendable () -> String)?
    private var settingsBlocked = false

    public init(directory: URL) {
        self.init(directory: directory, backupID: nil)
    }

    init(directory: URL, backupID: (@Sendable () -> String)?) {
        self.directory = directory
        self.backupID = backupID
    }

    private func backup(_ data: Data, prefix: String) throws {
        // Stable FNV-1a file label. Never overwrite another recovery file on collision.
        let hash = data.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1)) &* 1099511628211 }
        let label = backupID?() ?? String(hash, radix: 16)
        let url = directory.appendingPathComponent("\(prefix).corrupt-\(label).json")
        if !FileManager.default.fileExists(atPath: url.path) { try data.write(to: url, options: .atomic) }
        guard try Data(contentsOf: url) == data else { throw CocoaError(.fileWriteUnknown) }
    }

    private var settingsURL: URL { directory.appendingPathComponent("settings.json") }
    private var recordsURL: URL { directory.appendingPathComponent("records.json") }

    public func loadSettings() -> Settings {
        settingsBlocked = false
        do {
            let data = try Data(contentsOf: settingsURL)
            guard let settings = try? JSONDecoder().decode(Settings.self, from: data) else {
                try backup(data, prefix: "settings")
                issues.insert(.settingsRead)
                return Settings()
            }
            issues.remove(.settingsRead)
            return settings
        } catch CocoaError.fileReadNoSuchFile {
            issues.remove(.settingsRead)
            return Settings()
        } catch {
            settingsBlocked = true
            issues.insert(.settingsRead)
            return Settings()
        }
    }

    public func save(_ s: Settings) {
        guard !settingsBlocked else { issues.insert(.settings); return }
        do {
            try write(s, to: settingsURL)
            issues.remove(.settings)
            issues.remove(.settingsRead)
        } catch {
            issues.insert(.settings)
        }
    }

    private static func month(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let parts = calendar.dateComponents([.year, .month], from: date)
        return String(format: "records-%04d-%02d.json", parts.year ?? 0, parts.month ?? 0)
    }

    private static func isMonthFile(_ name: String) -> Bool {
        name.wholeMatch(of: /records-[0-9]{4}-[0-9]{2}\.json/) != nil
    }

    private func historyFiles() throws -> [String] {
        do {
            return try FileManager.default.contentsOfDirectory(atPath: directory.path)
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
    }

    public func records() -> [GameRecord] {
        if let cachedRecords { return cachedRecords }
        var unique: [String: GameRecord] = [:]
        var incomplete = false
        let files: [String]
        do {
            files = try historyFiles()
        } catch {
            issues.insert(.history)
            return []
        }
        let history = files.filter { $0 == "records.json" } + files.filter(Self.isMonthFile).sorted()
        for name in history {
            do {
                let data = try Data(contentsOf: directory.appendingPathComponent(name))
                let boxes = try? JSONDecoder().decode([LossyRecord].self, from: data)
                let loaded = boxes?.compactMap(\.value) ?? []
                for record in loaded { unique[record.id] = record }
                if boxes == nil || loaded.count != boxes?.count {
                    try backup(data, prefix: "records")
                    if Self.isMonthFile(name) {
                        try write(loaded, to: directory.appendingPathComponent(name))
                        issues.insert(.recovered)
                    }
                }
            } catch {
                // Refuse to overwrite any file until the whole history could be read and backed up.
                issues.insert(.history)
                incomplete = true
            }
        }
        let loaded = unique.values.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
        if !incomplete { cachedRecords = loaded }
        return loaded
    }

    public func append(_ r: GameRecord) {
        append(contentsOf: [r])
    }

    /// Keep a full batch pending until every affected month has been written. Replaying a partly
    /// written batch is safe because each record has a stable ID.
    public func append(contentsOf changes: [GameRecord]) {
        guard !changes.isEmpty else { return }
        var unique = Dictionary(uniqueKeysWithValues: records().map { ($0.id, $0) })
        for record in changes {
            if let i = pendingRecords.firstIndex(where: { $0.id == record.id }) { pendingRecords[i] = record }
            else { pendingRecords.append(record) }
        }
        guard cachedRecords != nil else { return }
        var changed = Set<String>()
        for incoming in pendingRecords {
            let record = unique[incoming.id] == nil ? incoming.mergingGame(in: Array(unique.values)) : incoming
            if let old = unique[record.id] { changed.insert(Self.month(old.date)) }
            changed.insert(Self.month(record.date))
            unique[record.id] = record
        }
        let all = unique.values.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
        do {
            if all.count <= 250, try !historyFiles().contains(where: Self.isMonthFile) {
                try write(all, to: recordsURL)
            } else {
                let grouped = Dictionary(grouping: all) { Self.month($0.date) }
                for name in changed.sorted() {
                    try write(grouped[name] ?? [], to: directory.appendingPathComponent(name))
                }
            }
            cachedRecords = all
            pendingRecords = []
            issues.remove(.history)
        } catch {
            issues.insert(.history)
        }
    }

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
            files = try historyFiles()
        } catch {
            issues.insert(.purge)
            return
        }
        var failed = false
        for name in files where name == "records.json" || Self.isMonthFile(name)
            || (name.hasPrefix("records.corrupt-") && name.hasSuffix(".json")) {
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

/// one element of a history file: nil when that record doesn't decode.
private struct LossyRecord: Decodable {
    let value: GameRecord?
    init(from decoder: Decoder) throws { value = try? GameRecord(from: decoder) }
}
