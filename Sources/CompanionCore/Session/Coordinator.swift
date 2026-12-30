import Foundation
import Observation

public enum AppPhase: Equatable, Sendable {
    /// league closed: no tasks running, only process notifications.
    case asleep
    /// client open (or the game process is up but the live client api has not answered yet).
    case client(GameflowPhase)
    /// game process / live client up. `snapshot` stays nil during the loading screen.
    case inGame
    /// the game was finalized; lasts until the client reports a pre-game phase (lobby, champ select, …).
    case postGame
}

/// the app's state machine. event-driven: league process changed (from ns workspace) starts and stops the polling
/// loops; league closed → no tasks at all.
///
/// loops (cancelled on every phase change that no longer needs them):
/// - client loop, while the client process runs: gameflow phase every client poll interval (2 s); champ select
///   info while in champ select.
/// - live loop, while the game process runs or the client says the game is in progress: `live.fetch()` every
///   live poll interval (1 s). engines recompute only when the snapshot changed.
///
/// end of game: not running after a game end event, reconnect grace polls consecutive not running polls,
/// or the game process exiting while the client is gone / past the game. a crash (process exit, client in
/// reconnect) suspends the game instead; the same roster coming back resumes it, so deaths (keyed by eventid)
/// are never double-counted and one game makes exactly one record.
@MainActor @Observable
public final class Coordinator {

    public internal(set) var tft = TFTState()
    public internal(set) var phase: AppPhase = .asleep
    /// latest *ready* snapshot of the current game (never a loading-screen payload); nil outside a game.
    public internal(set) var snapshot: LiveGameSnapshot?
    /// The API is answering but the local player cannot be identified safely.
    public internal(set) var waitingForPlayer = false
    @ObservationIgnored var lastFrameTime: ContinuousClock.Instant?
    package internal(set) var pollGap: Double?
    func missFrame() {
        guard let lastFrameTime, snapshot != nil else { return }
        let seconds = lastFrameTime.duration(to: .now).components
        let gap = min(3, Double(seconds.seconds) + Double(seconds.attoseconds) / 1e18)
        if pollGap != gap { pollGap = gap }
    }
    public internal(set) var suggestion: BuildSuggestion?
    public internal(set) var threat: ThreatProfile?
    package internal(set) var teamPlan: TeamBuildPlan?
    package internal(set) var liveAlert: SpikeAlert?
    package internal(set) var dragonSummary: String?
    public internal(set) var buffReadings = [BuffReading]()

    public func markBuff(_ crest: Crest, _ action: BuffMark) {
        guard phase == .inGame, let game = session, let snapshot, liveStatus == .connected,
              snapshot.isSummonersRift || snapshot.isPracticeTool, let time = snapshot.gameData?.gameTime,
              time > 0, snapshot.me != nil, action != .collected || !snapshot.localPlayerDead else { return }
        game.timers.mark(crest, action, at: time)
        buffReadings = game.timers.readings(snapshot, settings: settings)
    }
    /// live goal badge; after the game, the final (latched) result until the next game starts.
    public internal(set) var goalProgress: GoalProgress?
    /// at most one alert; each shows for spike alert duration (4 s), further alerts queue.
    public internal(set) var spikeAlerts: [SpikeAlert] = []
    /// The activity feed stays separate from player marks and the empty HUD state.
    package internal(set) var jungleIndicator: JunglerStatus?
    public internal(set) var jungler: JunglerStatus?
    package internal(set) var laneGuide: LaneGuide?

    package func markLane(_ mark: LaneMark) {
        guard phase == .inGame, liveStatus == .connected, let game = session, let snapshot,
              snapshot.isSummonersRift || snapshot.isPracticeTool, let now = snapshot.gameData?.gameTime else { return }
        game.laneNotebook.mark(mark, now: now)
        updateLaneGuide(game, snapshot)
    }

    func updateLaneGuide(_ game: GameSession, _ s: LiveGameSnapshot) {
        let support = settings.wardAllRoles || s.me?.position.flatMap(Role.init(livePosition:)) == .support
        // Buff readings are sorted by remaining time within the objective group.
        let objective = buffReadings.first { ["Baron", "Dragon", "Elder"].contains($0.label) && (1...90).contains($0.seconds) }
        let wardCost = itemCatalog?.item(2055).flatMap {
            $0.onSummonersRift && $0.purchasable && $0.inStore ? $0.goldTotal : nil
        }
        let next = game.laneNotebook.guide(s, lead: goldLead, jungler: jungler, objective: objective?.label,
                                           support: support, objectiveSeconds: objective?.seconds,
                                           wardCost: wardCost, prioritizeItem: suggestion?.costRemaining == 0)
        if laneGuide != next { laneGuide = next }
        let line = settings.showJunglerLine ? game.laneNotebook.indicator(s, event: jungler) : nil
        if jungleIndicator != line { jungleIndicator = line }
    }
    /// item gold lead for the overlay; nil when disabled, unsupported or unknown. assigned only on change.
    public internal(set) var goldLead: GoldLead?
    public internal(set) var tilt: TiltStatus?
    public internal(set) var settings = Settings()
    public internal(set) var clientStatus: ConnectionState = .absent
    public internal(set) var liveStatus: ConnectionState = .absent
    public internal(set) var currentMode: String?
    public var buildStatus: String {
        if waitingForPlayer { return "Waiting for player identity" }
        if currentMode != nil, snapshot == nil { return "Unsupported mode · " + SetupStatus.displayMode(currentMode) }
        if baseBuild?.source == .opgg { return "OP.GG · " + (baseBuild?.patch ?? "") }
        if baseBuild != nil || !settings.useOPGG { return "Built-in builds" }
        return "OP.GG enabled"
    }
    public internal(set) var storageIssues: Set<StorageIssue> = []
    /// consecutive most recent non-void games whose goal was achieved (games without a goal are skipped).
    public internal(set) var goalStreak = 0
    /// wins/losses of the most recent play session from local records (games < 45 min apart); nil if none.
    public internal(set) var lastSession: (wins: Int, losses: Int)?
    /// the review to show right now: set when the end-of-game flow starts (and the game process is gone) for a game
    /// with a score or deaths, cleared by review lifecycle when that flow is left or league closes, or by dismiss review().
    /// the record itself stays in `records` either way (see latest reviewable record).
    public internal(set) var pendingReview: GameRecord?
    public internal(set) var itemCatalog: ItemCatalog?
    @ObservationIgnored var namesTask: Task<Void,Never>?
    @ObservationIgnored var namesVersion: String?
    @ObservationIgnored var nextLanguageRead = Date.distantPast
    package var uiLanguage:String { settings.languageMode.resolve(settings.lastGameLocale) }
    package var itemLanguage:String { settings.clientItems ? (settings.lastGameLocale ?? "en_US") : (uiLanguage == "de" ? "de_DE" : "en_US") }
    package internal(set) var localItemNames = [Int:String]()
    package var displaySuggestion: BuildSuggestion? {
        guard var value = suggestion else { return nil }
        value.next.name = displayItem(value.next)
        if let then = value.then { value.then?.name = displayItem(then) }
        if let option = value.optionalComponent { value.optionalComponent?.name = displayItem(option) }
        return value
    }

    package func displayItem(_ item: ItemRef) -> String { localItemNames[item.id] ?? item.name }
    /// primary likely-cause counts over the deaths of the 20 most recent games (death analyzer; "unclear" included).
    public internal(set) var deathCauseStats: [DeathCause: Int] = [:]
    /// patterns over the last 10 games with a result; nil below 3 games. recomputed only when records change.
    public internal(set) var patterns: GamePatterns?

    /// all stored games, oldest first.
    public internal(set) var records: [GameRecord] = []
    public internal(set) var importingHistory = false
    public internal(set) var importStatus: String?
    @ObservationIgnored var importTask: Task<Void, Never>?
    @ObservationIgnored var historyOffset = 0
    public internal(set) var championCatalog: ChampionCatalog?
    /// last champ select pick/role read from the client.
    public internal(set) var champSelectInfo: ChampSelectInfo?
    public internal(set) var chosenOpponent: Int?

    /// Only retry the active pick or live game. No changes to the chosen provider or loadout.
    public func retryBuild() {
        guard settings.useOPGG else { return }
        if phase == .client(.champSelect), let info = champSelectInfo {
            advisor.reset()
            draftCounters.reset()
            prefetchTask?.cancel()
            prefetchKey = nil
            handleChampSelect(info)
        } else if phase == .inGame, let game = session, liveStatus == .connected, let base = game.base {
            game.baseFetch?.cancel()
            game.baseFetch = nil
            fetchOPGGBuild(for: game, championID: base.champion, role: base.role, aram: game.baseIsARAM == true)
        }
    }

    public func selectOpponent(_ key: Int?) {
        guard phase == .client(.champSelect), let info = champSelectInfo, !info.isARAM,
              key.map({ info.revealedEnemies.contains($0) }) ?? true else { return }
        chosenOpponent = key
        handleChampSelect(info)
    }
    // A provider can finish while the roster is incomplete. Keep the results for this
    // session without publishing stale advice or issuing duplicate requests on recovery.
    var cachedBuild: BaseBuild?
    var cachedAugments: [AramAugment] = []
    public internal(set) var baseBuild: BaseBuild? {
        get { snapshot == nil ? nil : cachedBuild }
        set { cachedBuild = newValue }
    }
    public internal(set) var augments: [AramAugment] {
        get { snapshot == nil ? [] : cachedAugments }
        set { cachedAugments = newValue }
    }
    /// when the current queue started (from the client's time in queue); nil outside matchmaking and ready checks.
    public internal(set) var queueStartedAt: Date?
    /// the client's queue time estimate in whole seconds.
    public internal(set) var queueEstimate: Double?
    /// the live game's clock has started, in any mode (the snapshot is only kept for modes with live features).
    /// false through the loading screen; reset when a game ends or the client goes back to pre-game.
    public internal(set) var gameClockRunning = false
    @ObservationIgnored var readyCheckHandled = false
    @ObservationIgnored var acceptAttempts = 0
    /// champ select rune page, spells, ban ideas and the lane matchup tip (kept through the game).
    package let draftCounters = DraftCounters()
    public let advisor = ChampSelectAdvisor()
    public let lobby = LobbyPreparation()
    public internal(set) var currentRunes: CurrentRunes?

    public var pickIdeas: [PickIdea] {
        guard let info = champSelectInfo, info.step == .pick, let catalog = championCatalog else { return [] }
        let enemy = (chosenOpponent ?? info.enemyLaner).flatMap { catalog.champion(key: $0)?.id } ?? advisor.enemyName
        return PickIdea.pool(records, info: info, catalog: catalog, opponent: enemy)
    }

    public var loadingPlan: String? {
        guard let info = champSelectInfo else { return nil }
        var parts: [String] = []
        if !info.isARAM, let goal = settings.effectiveGoal() {
            let percent = goal.preset == .killParticipation
            let target = percent ? goal.target * 100 : goal.target
            parts.append("\(goal.title) \(goal.preset.lowerIsBetter ? "≤" : "≥") \(target.formatted())\(percent ? "%" : "")")
        }
        if let build = draftBuild(matchup: false), let item = build.starter.first ?? build.core.first,
           let name = itemCatalog?.item(item)?.name { parts.append("Start with \(name)") }
        if let tip = advisor.matchup?.tip { parts.append(tip) }
        return parts.isEmpty ? nil : parts.joined(separator: "  ·  ")
    }
    public internal(set) var assumedRole: Role?
    public internal(set) var roleChosen = false
    public internal(set) var benchRecords: [BenchRecord] = []
    @ObservationIgnored var roleTask: Task<Void, Never>?
    @ObservationIgnored var prefetchKey: String?
    @ObservationIgnored var prefetchedARAM = false
    /// loading screen scout: both teams with ranks while the game is in progress (memory only).
    public let scout = ScoutTracker()
    /// called once each time the tilt guard starts nudging (reason goes from none to some, or changes kind).
    @ObservationIgnored public var onTiltNudge: ((String) -> Void)?
    /// called once per howling abyss game with the reported game mode string (to verify variants in a real game).
    @ObservationIgnored public var onHowlingAbyssGame: ((String) -> Void)?
    /// called once per ready check that is still open or that ganksense accepted (true); not when the player
    /// answered it in the client.
    @ObservationIgnored public var onMatchFound: ((Bool) -> Void)?

    /// failed accepts are repeated on the next polls (every 2 s), then the player is told while there is time left.
    static let maxAcceptAttempts = 3
    public nonisolated static let livePollInterval: Duration = .seconds(1)
    public nonisolated static let clientPollInterval: Duration = .seconds(2)
    public nonisolated static let spikeAlertDuration: Duration = .seconds(4)
    /// consecutive not running live polls (≈ seconds) tolerated before a game without game end is finalized.
    public nonisolated static let reconnectGracePolls = 10
    /// games shorter than this are remakes: is void, no goal result, excluded from streaks.
    public nonisolated static let voidThreshold: Double = 300

    static let preGamePhases: Set<GameflowPhase> = [.none, .lobby, .matchmaking, .readyCheck, .champSelect]
    static let gameAlivePhases: Set<GameflowPhase> = [.inProgress, .reconnect, .gameStart]
    static let postGamePhases: Set<GameflowPhase> = [.waitingForStats, .preEndOfGame, .endOfGame]
    static let recentMatchCount = 20
    static let spikeHistoryLimit = 50

    @ObservationIgnored let store: Store
    @ObservationIgnored let dataDragon: DataDragon?
    @ObservationIgnored let makeClient: () -> ClientSource?
    @ObservationIgnored let live: LiveGameSource
    @ObservationIgnored let buildSource: BaseBuildSource?
    public let providerActivity: ProviderActivity
    @ObservationIgnored let sleep: @Sendable (Duration) async throws -> Void
    /// wall clock for records and the tilt guard (tests may replace it).
    @ObservationIgnored var now: () -> Date = { Date() }
    /// applied after settings load when no goal is set (demo only).
    @ObservationIgnored var defaultGoal: Goal?

    @ObservationIgnored var started = false
    @ObservationIgnored var checkingGameMode = false
    @ObservationIgnored var clientRunning = false
    @ObservationIgnored var gameRunning = false
    @ObservationIgnored var client: ClientSource?
    @ObservationIgnored var lcuPhase: GameflowPhase?
    @ObservationIgnored var matches: [MatchSummary]?
    @ObservationIgnored var tiltFetchedForClient = false
    @ObservationIgnored var tiltFailures = 0
    @ObservationIgnored var tiltRetry = Date.distantPast
    /// the client showed a post-game phase and has not yet returned to a pre-game one: history is re-fetched then.
    @ObservationIgnored var awaitingPostGameRefresh = false
    @ObservationIgnored var lastNudgeKind: String?
    @ObservationIgnored var liveResponding = false
    @ObservationIgnored var notRunningStreak = 0
    /// set when a game is finalized: keeps the live loop off until a pre-game phase or a new game process.
    @ObservationIgnored var finishedLatch = false
    /// the finished game whose review belongs to the current end-of-game flow (see sync review).
    @ObservationIgnored var reviewCandidateID: String?
    @ObservationIgnored let reviewLoader = ReviewLoader()
    @ObservationIgnored var lastFinishedRoster: String?
    @ObservationIgnored var session: GameSession?
    @ObservationIgnored var engine: CounterBuildEngine?
    public internal(set) var prefetchedBase: BaseBuild?
    @ObservationIgnored var spellGuard = SpellGuard()
    @ObservationIgnored var spikeQueue: [SpikeAlert] = []
    @ObservationIgnored var settingsTouched = false

    @ObservationIgnored var eventTask: Task<Void, Never>?
    @ObservationIgnored var eventRevision = 0
    @ObservationIgnored var lastEvent: ContinuousClock.Instant?
    @ObservationIgnored var nextSubscription: ContinuousClock.Instant?
    @ObservationIgnored var clientTask: Task<Void, Never>?
    @ObservationIgnored var liveTask: Task<Void, Never>?
    @ObservationIgnored var spikeTask: Task<Void, Never>?
    @ObservationIgnored var prefetchTask: Task<Void, Never>?
    @ObservationIgnored var catalogTask: Task<Void, Never>?
    @ObservationIgnored var tiltTask: Task<Void, Never>?
    @ObservationIgnored var bootTask: Task<Void, Never>?
    @ObservationIgnored var persistTask: Task<Void, Never>?

    /// every alert ever shown, newest last (tests; capped).
    @ObservationIgnored var spikeHistory: [SpikeAlert] = []

    public init(store: Store, dataDragon: DataDragon?, makeClient: @escaping () -> ClientSource?,
                live: LiveGameSource, buildSource: BaseBuildSource?,
                clock: any Clock<Duration> = ContinuousClock(), providerActivity: ProviderActivity = .shared) {
        self.store = store
        self.dataDragon = dataDragon
        self.makeClient = makeClient
        self.live = live
        self.buildSource = buildSource
        self.providerActivity = providerActivity
        self.sleep = Self.sleeper(clock)
    }

    nonisolated static func sleeper<C: Clock>(_ clock: C) -> @Sendable (Duration) async throws -> Void
        where C.Duration == Duration {
        { try await clock.sleep(for: $0) }
    }

    /// demo: bundled catalogs, demo live source + demo client source sharing one demo timeline, template builds,
    /// no network. pair with a watcher that reports client and game running. use a throwaway `store` directory:
    /// the demo game is recorded like a real one.
    public static func demo(store: Store, stepDuration: Duration = .seconds(3),
                            clock: any Clock<Duration> = ContinuousClock()) -> Coordinator {
        let timeline = DemoTimeline.bundled(stepDuration: stepDuration)
        let client = DemoClientSource(timeline: timeline)
        let coordinator = Coordinator(store: store, dataDragon: nil, makeClient: { client },
                                      live: DemoLiveSource(timeline: timeline), buildSource: nil, clock: clock)
        coordinator.defaultGoal = Goal(preset: .deathsBefore14, target: 2)
        return coordinator
    }

    /// loads settings, records and catalogs (cached data dragon → bundled fallback), then checks data dragon for
    /// a newer patch. one-shot; starts no loop.
    public func start() {
        guard !started else { return }
        started = true
        bootTask = Task { [weak self] in await self?.bootstrap() }
    }

    /// cancels every task (app termination, tests).
    public func stop() {
        namesTask?.cancel()
        stopEvents()
        reviewLoader.cancel()
        cancelImport()
        for task in [clientTask, liveTask, spikeTask, prefetchTask, catalogTask, tiltTask, bootTask] { task?.cancel() }
        clientTask = nil
        liveTask = nil
        spikeTask = nil
        prefetchTask = nil
        catalogTask = nil
        tiltTask = nil
        bootTask = nil
        roleTask?.cancel()
        lobby.update([])
        session?.baseFetch?.cancel()
        session?.augmentFetch?.cancel()
        session?.paceFetch?.cancel()
    }

    public func leagueProcessChanged(clientRunning: Bool, gameRunning: Bool) {
        let clientOpened = clientRunning && !self.clientRunning
        let gameStarted = gameRunning && !self.gameRunning
        let gameExited = !gameRunning && self.gameRunning
        self.clientRunning = clientRunning
        self.gameRunning = gameRunning

        if clientOpened { clientStatus = .waiting; beginClientSession() }
        if !clientRunning {
            clientStatus = .absent
            reviewLoader.cancel()
            cancelImport()
            tft = TFTState()
            client = nil
            lcuPhase = nil
            if queueStartedAt != nil { queueStartedAt = nil }
            queueEstimate = nil
        }
        // The shared game process can also be TFT. When attaching mid-match, wait for the
        // first client read before opening the League live loop. Offline League still works.
        if !clientRunning || !gameRunning {
            checkingGameMode = false
        } else if gameStarted || clientOpened {
            if client == nil { client = makeClient() }
            checkingGameMode = client is TFTSource
        }
        if gameStarted { finishedLatch = false }
        if gameExited { handleGameProcessExit() }
        reconcile()
    }

    /// Share the validated core between the banner and both click actions. A rune reply
    /// can beat the build request, and the provider can return IDs from another patch.
    public func draftBuild(matchup: Bool) -> BaseBuild? {
        guard let info = champSelectInfo, let key = info.championKey,
              let champion = championCatalog?.champion(key: key), let items = itemCatalog else { return nil }
        let role = info.isARAM ? .mid : info.role ?? assumedRole ?? Self.defaultRole(for: ChampionArchetype(champion: champion))
        func validated(_ build: BaseBuild) -> BaseBuild? {
            guard let plan = ItemSetPlan(champion: key, map: info.mapID, build: build, catalog: items),
                  let core = plan.blocks.first(where: { $0.title == "Core" }) else { return nil }
            var value = build
            value.core = core.ids
            return value
        }
        if settings.useOPGG, prefetchedARAM == info.isARAM, let build = prefetchedBase,
           build.champion == champion.id, info.isARAM || build.role == role {
            if matchup, let core = advisor.matchup?.coreItemIDs, !core.isEmpty {
                var alternative = build
                alternative.core = core
                if let resolved = validated(alternative) { return resolved }
            }
            if let resolved = validated(build) { return resolved }
        }
        return validated(ClassTemplates.baseBuild(for: champion, role: role, aram: info.isARAM,
                                                  catalog: items, patch: items.version))
    }

    public func itemsForClick(matchup: Bool) -> ItemSetRequest? {
        guard phase == .client(.champSelect), let info = champSelectInfo, info.step == .finish,
              let key = info.championKey, let items = itemCatalog, let build = draftBuild(matchup: matchup),
              let plan = ItemSetPlan(champion: key, map: info.mapID, build: build, catalog: items) else { return nil }
        return ItemSetRequest(selection: info, plan: plan)
    }

    /// Only called from the banner's Apply button. Freeze the displayed pick and recommendations together.
    public func loadoutForClick(page: RunePage, matchup: Bool) -> Loadout? {
        guard phase == .client(.champSelect), settings.useOPGG, let info = champSelectInfo, info.step == .finish,
              let key = info.championKey, let champion = championCatalog?.champion(key: key),
              champion.id == advisor.myChampionID,
              page == (matchup ? advisor.matchup?.runes : advisor.advice?.runes) else { return nil }
        let plan = itemsForClick(matchup: matchup)?.plan
        let pair = info.spells?.recommendation(advisor.advice?.spellIDs ?? [], flash: settings.flashSlot)
        return Loadout(selection: info, page: page, spells: pair, items: plan, spellGuard: spellGuard)
    }

    public func chooseBlindRole(_ role: Role) {
        guard phase == .client(.champSelect), let info = champSelectInfo, info.isBlind else { return }
        roleTask?.cancel()
        roleTask = nil
        assumedRole = role
        roleChosen = true
        handleChampSelect(info)
    }

    public func prepareLobbyRunes(for pick: LobbyPick) {
        guard phase == .client(.lobby), settings.useOPGG, let client = client as? LobbySource,
              let source = buildSource as? ChampSelectAdviceSource,
              let champion = championCatalog?.champion(key: pick.championKey) else { return }
        lobby.prepare(pick, championID: champion.id, source: source, client: client)
    }

    @ObservationIgnored var currentQueue: Int?
    @ObservationIgnored var flowID: Int64?
    @ObservationIgnored var customGame = false
    public internal(set) var liveComparison: String?
    public internal(set) var livePace: LivePace?
    public internal(set) var paceTimeline: PaceTimeline?
    public var liveTip: CoachingTip? {
        guard liveStatus == .connected, let snapshot else { return nil }
        return CoachingTip.select(snapshot, lead: goldLead, pace: livePace, threat: threat,
                                  matchup: advisor.matchup, spike: spikeAlerts.first, suggestion: suggestion)
    }
    public internal(set) var itemQueue = [ItemRef]()
    public internal(set) var itemOptions = [ItemRef]()

    /// A match-local shopping list. Only legal candidates from the current engine can be pinned.
    public func queueItem(_ id: Int) {
        guard let item = itemOptions.first(where: { $0.id == id }), itemQueue.count < 6,
              !itemQueue.contains(item), let game = session, liveStatus == .connected else { return }
        game.shopper = snapshot?.me
        game.shoppingList.append(item.id)
        recompute(game)
    }

    public func removeItem(_ id: Int) {
        guard let game = session else { return }
        game.shoppingList.removeAll { $0 == id }
        suggestion = nil
        recompute(game)
    }

    /// Personal comparisons are available while dead, including with the scoreboard open.
    public var personalComparison: String? {
        guard let snapshot, let game = session else { return nil }
        return PersonalPace.line(snapshot: snapshot, champion: game.champion, role: game.role,
                                 records: records, catalog: itemCatalog, gold: settings.goal?.preset == .goldAt15)
    }

    public func setGoal(_ goal: Goal?) {
        var s = settings
        s.goal = goal
        updateSettings(s)
    }

    /// returns once the stored settings are loaded (immediately if `start` was never called).
    public func waitForSettings() async {
        await bootTask?.value
    }

    public func updateSettings(_ s: Settings) {
        defer { providerActivity.observe(self) }
        let old = settings
        settings = s
        settingsTouched = true
        persist { store in await store.save(s) }
        if old.languageMode != s.languageMode || old.clientItems != s.clientItems {
            namesTask?.cancel()
            namesTask = nil
            namesVersion = nil
            localItemNames = [:]
            nextLanguageRead = .distantPast
        }
        if old.useOPGG != s.useOPGG { resetBuildSource() }
        if old.tilt != s.tilt { evaluateTilt() }
        if old.showJunglerLine != s.showJunglerLine, !s.showJunglerLine { jungler = nil }
        if let game = session, let snapshot {
            if old.wardAllRoles != s.wardAllRoles || old.showObjectiveTimers != s.showObjectiveTimers ||
                old.practiceRates != s.practiceRates || old.showGoldLead != s.showGoldLead || old.highlightLaneEvents != s.highlightLaneEvents ||
                old.showJunglerLine != s.showJunglerLine { recompute(game) }
            else { buffReadings = game.timers.readings(snapshot, settings: s) }
        }
        if old.goal != s.goal || old.goalTargets != s.goalTargets || old.goalMinutes != s.goalMinutes, let game = session {
            game.goalLatched = nil
            game.goalBefore = nil
            if snapshot != nil { updateGoal(game) }
        }
    }

    /// a scout row was opened: fetches that player's champion pool (op.gg, only when enabled).
    public func scoutLoadPool(playerID: String) {
        scout.loadPool(playerID: playerID, env: scoutEnv)
    }

    public var draftReminder: String? {
        guard phase == .client(.champSelect), let info = champSelectInfo,
              let role = info.role, let key = info.championKey, let catalog = championCatalog,
              let champion = catalog.champion(key: key) else { return nil }
        let opponent = info.enemyLaner.flatMap { catalog.champion(key: $0)?.id }
        return GameRecord.reminder(in: records, champion: champion.id, role: role, opponent: opponent)
    }

    public func saveNote(_ text: String, for id: String) {
        guard let index = records.firstIndex(where: { $0.id == id }), !records[index].isVoid else { return }
        records[index].setNote(text)
        let updated = records[index]
        if pendingReview?.id == id { pendingReview = updated }
        persist { store in await store.update(updated) }
    }

    public func dismissReview() {
        closeReview()
    }

    /// the most recent stored game with a score or death log: what "review last game" reopens. closing the review
    /// window never removes it.
    public var latestReviewableRecord: GameRecord? {
        ReviewLifecycle.latestReviewable(in: records)
    }

    /// deletes the game history (records and everything derived from it); settings stay. the review window
    /// closes, the streak, session and death-cause stats reset. queued store writes finish first.
    public func purgeHistory() {
        reviewLoader.cancel()
        cancelImport()
        records = []
        if let game = session {
            game.paceTimelineDirty = true
            recompute(game)
        }
        reviewCandidateID = nil
        pendingReview = nil
        persist { store in await store.purgeHistory() }
        recomputeHistoryStats()
    }

    func cancelImport() {
        importTask?.cancel()
        importTask = nil
        importingHistory = false
        historyOffset = 0
        importStatus = nil
    }

    /// Explicit, paged import. A purge cancels in-flight reads. Never repopulate deleted games on launch.
    public func importOlderGames() {
        guard !importingHistory, phase != .inGame else { return }
        guard let source = client as? HistorySource, let catalog = championCatalog else {
            importStatus = "Open the League client to import games."
            return
        }
        importingHistory = true
        importStatus = nil
        let offset = historyOffset
        importTask = Task { [weak self] in
            let page = await source.historyPage(offset: offset, catalog: catalog)
            guard !Task.isCancelled, let self else { return }
            self.importingHistory = false
            guard let page else {
                self.importStatus = "The client could not load history. Try again."
                return
            }
            let added = page.additions(to: self.records)
            if !added.isEmpty {
                self.records = (self.records + added).sorted { $0.date < $1.date }
                self.persist { store in await store.append(contentsOf: added) }
                self.recomputeHistoryStats()
            }
            self.historyOffset = page.count < 20 ? 0 : offset + page.count
            let end = page.count < 20 ? " End of available history." : ""
            self.importStatus = "Added \(added.count) games from \(page.count) matches." + end
        }
    }

    /// the data dragon snapshot shipped in the bundle (offline fallback and demo).
    public nonisolated static func bundledCatalogs() -> (ItemCatalog, ChampionCatalog)? {
        struct Version: Decodable { var version: String? }
        guard let items = try? DemoTimeline.fixtureData("item_sr"),
              let champs = try? DemoTimeline.fixtureData("champion_all") else { return nil }
        let version = (try? JSONDecoder().decode(Version.self, from: items))?.version ?? "16.23.1"
        guard let itemCatalog = try? ItemCatalog.decode(items, version: version),
              let championCatalog = try? ChampionCatalog.decode(champs, version: version) else { return nil }
        return (itemCatalog, championCatalog)
    }

    /// installs catalogs; the engine (item classifier) is built off the main actor, once per catalog.
    public func installCatalogs(items: ItemCatalog, champions: ChampionCatalog) async {
        let built = await Task.detached { CounterBuildEngine(catalog: items, champions: champions) }.value
        engine = built
        itemCatalog = items
        championCatalog = champions
        if let game = session, snapshot != nil { recompute(game) }
    }

    var hasActiveLoops: Bool { clientTask != nil || liveTask != nil }

    /// waits for queued store writes.
    public func flushPersistence() async {
        await persistTask?.value
    }

    static func rosterKey(_ s: LiveGameSnapshot) -> String {
        s.allPlayers.map { "\($0.team)-\($0.championID)" }.sorted().joined(separator: ",")
    }

    static func defaultRole(for archetype: ChampionArchetype) -> Role {
        switch archetype {
        case .marksman: .adc
        case .mage, .assassinAD: .mid
        case .fighter, .tank: .top
        case .enchanter: .support
        }
    }
}
