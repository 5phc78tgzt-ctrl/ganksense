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

    public private(set) var tft = TFTState()
    public private(set) var phase: AppPhase = .asleep
    /// latest *ready* snapshot of the current game (never a loading-screen payload); nil outside a game.
    public private(set) var snapshot: LiveGameSnapshot?
    /// The API is answering but the local player cannot be identified safely.
    public private(set) var waitingForPlayer = false
    public private(set) var suggestion: BuildSuggestion?
    public private(set) var threat: ThreatProfile?
    package private(set) var teamPlan: TeamBuildPlan?
    public private(set) var buffReadings = [BuffReading]()

    public func markBuff(_ crest: Crest, _ action: BuffMark) {
        guard phase == .inGame, let game = session, let snapshot, liveStatus == .connected,
              snapshot.isSummonersRift || snapshot.isPracticeTool, let time = snapshot.gameData?.gameTime,
              time > 0, snapshot.me != nil, action != .collected || !snapshot.localPlayerDead else { return }
        game.timers.mark(crest, action, at: time)
        buffReadings = game.timers.readings(snapshot, settings: settings)
    }
    /// live goal badge; after the game, the final (latched) result until the next game starts.
    public private(set) var goalProgress: GoalProgress?
    /// at most one alert; each shows for spike alert duration (4 s), further alerts queue.
    public private(set) var spikeAlerts: [SpikeAlert] = []
    /// The activity feed stays separate from player marks and the empty HUD state.
    package private(set) var jungleIndicator: JunglerStatus?
    public private(set) var jungler: JunglerStatus?
    package private(set) var laneGuide: LaneGuide?

    package func markLane(_ mark: LaneMark) {
        guard phase == .inGame, liveStatus == .connected, let game = session, let snapshot,
              snapshot.isSummonersRift || snapshot.isPracticeTool, let now = snapshot.gameData?.gameTime else { return }
        game.laneNotebook.mark(mark, now: now)
        updateLaneGuide(game, snapshot)
    }

    private func updateLaneGuide(_ game: GameSession, _ s: LiveGameSnapshot) {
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
    public private(set) var goldLead: GoldLead?
    public private(set) var tilt: TiltStatus?
    public private(set) var settings = Settings()
    public private(set) var clientStatus: ConnectionState = .absent
    public private(set) var liveStatus: ConnectionState = .absent
    public private(set) var currentMode: String?
    public var buildStatus: String {
        if waitingForPlayer { return "Waiting for player identity" }
        if currentMode != nil, snapshot == nil { return "Unsupported mode · " + SetupStatus.displayMode(currentMode) }
        if baseBuild?.source == .opgg { return "OP.GG · " + (baseBuild?.patch ?? "") }
        if baseBuild != nil || !settings.useOPGG { return "Built-in builds" }
        return "OP.GG enabled"
    }
    public private(set) var storageIssues: Set<StorageIssue> = []
    /// consecutive most recent non-void games whose goal was achieved (games without a goal are skipped).
    public private(set) var goalStreak = 0
    /// wins/losses of the most recent play session from local records (games < 45 min apart); nil if none.
    public private(set) var lastSession: (wins: Int, losses: Int)?
    /// the review to show right now: set when the end-of-game flow starts (and the game process is gone) for a game
    /// with a score or deaths, cleared by review lifecycle when that flow is left or league closes, or by dismiss review().
    /// the record itself stays in `records` either way (see latest reviewable record).
    public private(set) var pendingReview: GameRecord?
    public private(set) var itemCatalog: ItemCatalog?
    /// primary likely-cause counts over the deaths of the 20 most recent games (death analyzer; "unclear" included).
    public private(set) var deathCauseStats: [DeathCause: Int] = [:]
    /// patterns over the last 10 games with a result; nil below 3 games. recomputed only when records change.
    public private(set) var patterns: GamePatterns?

    /// all stored games, oldest first.
    public private(set) var records: [GameRecord] = []
    public private(set) var importingHistory = false
    public private(set) var importStatus: String?
    @ObservationIgnored private var importTask: Task<Void, Never>?
    @ObservationIgnored private var historyOffset = 0
    public private(set) var championCatalog: ChampionCatalog?
    /// last champ select pick/role read from the client.
    public private(set) var champSelectInfo: ChampSelectInfo?
    public private(set) var chosenOpponent: Int?

    /// Only retry the active pick or live game. No changes to the chosen provider or loadout.
    public func retryBuild() {
        guard settings.useOPGG else { return }
        if phase == .client(.champSelect), let info = champSelectInfo {
            advisor.reset()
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
    private var cachedBuild: BaseBuild?
    private var cachedAugments: [AramAugment] = []
    public private(set) var baseBuild: BaseBuild? {
        get { snapshot == nil ? nil : cachedBuild }
        set { cachedBuild = newValue }
    }
    public private(set) var augments: [AramAugment] {
        get { snapshot == nil ? [] : cachedAugments }
        set { cachedAugments = newValue }
    }
    /// when the current queue started (from the client's time in queue); nil outside matchmaking and ready checks.
    public private(set) var queueStartedAt: Date?
    /// the client's queue time estimate in whole seconds.
    public private(set) var queueEstimate: Double?
    /// the live game's clock has started, in any mode (the snapshot is only kept for modes with live features).
    /// false through the loading screen; reset when a game ends or the client goes back to pre-game.
    public private(set) var gameClockRunning = false
    @ObservationIgnored private var readyCheckHandled = false
    @ObservationIgnored private var acceptAttempts = 0
    /// champ select rune page, spells, ban ideas and the lane matchup tip (kept through the game).
    public let advisor = ChampSelectAdvisor()
    public let lobby = LobbyPreparation()
    public private(set) var currentRunes: CurrentRunes?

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
    public private(set) var assumedRole: Role?
    public private(set) var roleChosen = false
    public private(set) var benchRecords: [BenchRecord] = []
    @ObservationIgnored private var roleTask: Task<Void, Never>?
    @ObservationIgnored private var prefetchKey: String?
    @ObservationIgnored private var prefetchedARAM = false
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

    private static let preGamePhases: Set<GameflowPhase> = [.none, .lobby, .matchmaking, .readyCheck, .champSelect]
    private static let gameAlivePhases: Set<GameflowPhase> = [.inProgress, .reconnect, .gameStart]
    private static let postGamePhases: Set<GameflowPhase> = [.waitingForStats, .preEndOfGame, .endOfGame]
    private static let recentMatchCount = 20
    private static let spikeHistoryLimit = 50

    @ObservationIgnored private let store: Store
    @ObservationIgnored private let dataDragon: DataDragon?
    @ObservationIgnored private let makeClient: () -> ClientSource?
    @ObservationIgnored private let live: LiveGameSource
    @ObservationIgnored private let buildSource: BaseBuildSource?
    public let providerActivity: ProviderActivity
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void
    /// wall clock for records and the tilt guard (tests may replace it).
    @ObservationIgnored var now: () -> Date = { Date() }
    /// applied after settings load when no goal is set (demo only).
    @ObservationIgnored var defaultGoal: Goal?

    @ObservationIgnored private var started = false
    @ObservationIgnored private var checkingGameMode = false
    @ObservationIgnored private var clientRunning = false
    @ObservationIgnored private var gameRunning = false
    @ObservationIgnored private var client: ClientSource?
    @ObservationIgnored private var lcuPhase: GameflowPhase?
    @ObservationIgnored private var matches: [MatchSummary]?
    @ObservationIgnored private var tiltFetchedForClient = false
    @ObservationIgnored private var tiltFailures = 0
    @ObservationIgnored private var tiltRetry = Date.distantPast
    /// the client showed a post-game phase and has not yet returned to a pre-game one: history is re-fetched then.
    @ObservationIgnored private var awaitingPostGameRefresh = false
    @ObservationIgnored private var lastNudgeKind: String?
    @ObservationIgnored private var liveResponding = false
    @ObservationIgnored private var notRunningStreak = 0
    /// set when a game is finalized: keeps the live loop off until a pre-game phase or a new game process.
    @ObservationIgnored private var finishedLatch = false
    /// the finished game whose review belongs to the current end-of-game flow (see sync review).
    @ObservationIgnored private var reviewCandidateID: String?
    @ObservationIgnored private let reviewLoader = ReviewLoader()
    @ObservationIgnored private var lastFinishedRoster: String?
    @ObservationIgnored private var session: GameSession?
    @ObservationIgnored private var engine: CounterBuildEngine?
    public private(set) var prefetchedBase: BaseBuild?
    @ObservationIgnored private var spellGuard = SpellGuard()
    @ObservationIgnored private var spikeQueue: [SpikeAlert] = []
    @ObservationIgnored private var settingsTouched = false

    @ObservationIgnored private var eventTask: Task<Void, Never>?
    @ObservationIgnored private var eventRevision = 0
    @ObservationIgnored private var lastEvent: ContinuousClock.Instant?
    @ObservationIgnored private var nextSubscription: ContinuousClock.Instant?
    @ObservationIgnored private var clientTask: Task<Void, Never>?
    @ObservationIgnored private var liveTask: Task<Void, Never>?
    @ObservationIgnored private var spikeTask: Task<Void, Never>?
    @ObservationIgnored private var prefetchTask: Task<Void, Never>?
    @ObservationIgnored private var catalogTask: Task<Void, Never>?
    @ObservationIgnored private var tiltTask: Task<Void, Never>?
    @ObservationIgnored private var bootTask: Task<Void, Never>?
    @ObservationIgnored private var persistTask: Task<Void, Never>?

    /// every alert ever shown, newest last (tests; capped).
    @ObservationIgnored private(set) var spikeHistory: [SpikeAlert] = []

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

    private nonisolated static func sleeper<C: Clock>(_ clock: C) -> @Sendable (Duration) async throws -> Void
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

    @ObservationIgnored private var currentQueue: Int?
    @ObservationIgnored private var flowID: Int64?
    @ObservationIgnored private var customGame = false
    public private(set) var liveComparison: String?
    public private(set) var livePace: LivePace?
    public private(set) var paceTimeline: PaceTimeline?
    public var liveTip: CoachingTip? {
        guard liveStatus == .connected, let snapshot else { return nil }
        return CoachingTip.select(snapshot, lead: goldLead, pace: livePace, threat: threat,
                                  matchup: advisor.matchup, spike: spikeAlerts.first, suggestion: suggestion)
    }
    public private(set) var itemQueue = [ItemRef]()
    public private(set) var itemOptions = [ItemRef]()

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

    private func cancelImport() {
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


private extension Coordinator {
    func bootstrap() async {
        var loaded = await store.loadSettings()
        // A missing file uses the usual first-run defaults. A failed read must not undo opt-out.
        if await store.issues.contains(.settingsRead) { loaded.useOPGG = false }
        if !settingsTouched {
            settings = loaded
            if settings.goal == nil, let goal = defaultGoal { settings.goal = goal }
        }
        records = await store.records()
        storageIssues = await store.issues
        if engine == nil, let (items, champions) = await dataDragon?.loadCached() ?? Self.bundledCatalogs() {
            await installCatalogs(items: items, champions: champions)
        }
        recomputeHistoryStats()
        refreshCatalogsFromNetwork()
    }

    func refreshCatalogsFromNetwork() {
        guard let dataDragon, catalogTask == nil else { return }
        catalogTask = Task { [weak self] in
            defer { self?.catalogTask = nil }
            guard let version = try? await dataDragon.latestVersion(), version != self?.itemCatalog?.version,
                  let items = try? await dataDragon.items(version: version),
                  let champions = try? await dataDragon.champions(version: version) else { return }
            await self?.installCatalogs(items: items, champions: champions)
        }
    }
}


private extension Coordinator {
    var lcuReportsGameAlive: Bool { lcuPhase.map { Self.gameAlivePhases.contains($0) } ?? false }
    var lcuReportsGameStarted: Bool { lcuPhase == .inProgress || lcuPhase == .gameStart }

    func beginClientSession() {
        client = nil
        tiltFailures = 0
        tiltRetry = .distantPast
        tiltFetchedForClient = false
        refreshCatalogsFromNetwork()
    }

    func handleGameProcessExit() {
        guard let game = session, game.lastSnapshot != nil else { return }
        if game.ended || !clientRunning {
            finalize()
            return
        }
        // crash or quit mid-game: keep the game, hide the overlay, wait for reconnect or the client.
        game.suspended = true
        clearPlayerOutputs()
    }

    /// starts and stops the loops for the current process and client state, then derives the phase.
    func reconcile() {
        defer { providerActivity.observe(self) }
        defer { syncReview() }
        guard clientRunning || gameRunning else {
            goToSleep()
            return
        }
        if clientRunning {
            if clientTask == nil { startClientLoop() }
        } else {
            stopClientLoop()
        }
        let wantLive = !checkingGameMode && !tft.active && (gameRunning || lcuReportsGameAlive) && !finishedLatch
        if wantLive {
            if liveTask == nil { startLiveLoop() }
        } else {
            stopLiveLoop()
        }
        let next = nextPhase(wantLive: wantLive)
        if phase != next { phase = next }
    }

    func goToSleep() {
        if session != nil { finalize() }
        clearSelection()
        spellGuard = SpellGuard()
        lobby.update([])
        advisor.reset()
        scout.reset()
        if gameClockRunning { gameClockRunning = false }
        stopClientLoop()
        stopLiveLoop()
        prefetchTask?.cancel()
        prefetchTask = nil
        finishedLatch = false
        phase = .asleep
    }

    func nextPhase(wantLive: Bool) -> AppPhase {
        if let game = session, game.suspended { return .client(lcuPhase ?? .reconnect) }
        if wantLive && (liveResponding || session != nil || lcuReportsGameStarted) { return .inGame }
        if finishedLatch { return .postGame }
        return .client(lcuPhase ?? .none)
    }

    func handlePhase(_ p: GameflowPhase) {
        lcuPhase = p
        if Self.postGamePhases.contains(p) { awaitingPostGameRefresh = true }
        if Self.preGamePhases.contains(p) { enterPreGame() }
        if p != .lobby { lobby.update([]) }
        if p != .champSelect {
            // Preserve a completed prefetch for game start, but never retry a departed draft.
            prefetchTask?.cancel()
            prefetchTask = nil
            prefetchKey = nil
            spellGuard = SpellGuard()
            if Self.preGamePhases.contains(p), champSelectInfo != nil { clearSelection() }
        }
        if p != .champSelect { advisor.leftChampSelect(keepMatchup: !Self.preGamePhases.contains(p)) }
        scout.phase(p, env: scoutEnv)
        if let game = session, game.suspended, !Self.gameAlivePhases.contains(p) { finalize() }
        if !tiltFetchedForClient { refreshTilt() }
        reconcile()
    }

    func enterPreGame() {
        finishedLatch = false
        if gameClockRunning { gameClockRunning = false }
        // the client adds the finished game to match history only after the end-of-game screen, so the
        // fetch in `finalize()` can miss it: fetch once more now (once per game end).
        guard awaitingPostGameRefresh else { return }
        awaitingPostGameRefresh = false
        refreshTilt()
    }

    func clearSelection() {
        chosenOpponent = nil
        currentRunes = nil
        roleTask?.cancel()
        roleTask = nil
        assumedRole = nil
        roleChosen = false
        benchRecords = []
        prefetchTask?.cancel()
        prefetchTask = nil
        prefetchedBase = nil
        prefetchKey = nil
        champSelectInfo = nil
    }

    func handleChampSelect(_ info: ChampSelectInfo?) {
        defer { providerActivity.observe(self) }
        guard let info else {
            clearSelection()
            advisor.reset()
            return
        }
        if let previous = champSelectInfo?.gameID, let next = info.gameID, previous != next {
            spellGuard = SpellGuard()
        }
        spellGuard.observe(info.spells)
        if champSelectInfo?.championKey != info.championKey || champSelectInfo?.role != info.role ||
            champSelectInfo?.mapID != info.mapID || champSelectInfo?.gameID != info.gameID {
            clearSelection()
            advisor.reset()
        }
        if let chosenOpponent, !info.revealedEnemies.contains(chosenOpponent) { self.chosenOpponent = nil }
        if champSelectInfo != info { champSelectInfo = info }
        guard settings.useOPGG, let catalog = championCatalog else { return }
        let bench = info.isARAM ? BenchRecord.records(keys: info.bench, recent: matches ?? [], catalog: catalog) : []
        if benchRecords != bench { benchRecords = bench }
        guard let key = info.championKey, let champion = catalog.champion(key: key) else { return }
        var effective = info
        if let chosenOpponent { effective.enemyLaner = chosenOpponent }
        if info.isARAM {
            // OP.GG requires a position for ARAM, but ignores it. Never assign this to the player's live role.
            effective.role = .mid
        } else if info.isBlind {
            guard let assumedRole else {
                if roleTask == nil { inferRole(for: champion) }
                return
            }
            effective.role = assumedRole
        }
        guard let role = effective.role else { return }
        advisor.champSelect(effective, env: adviceEnv)
        prefetchBaseBuild(for: champion, role: role, aram: info.isARAM)
    }

    func inferRole(for champion: DDChampion) {
        let sleep = self.sleep
        let source = buildSource as? ChampSelectAdviceSource
        roleTask = Task { [weak self] in
            do { try await sleep(.milliseconds(500)) } catch { return }
            let role = await source?.popularRole(championID: champion.id)
            guard !Task.isCancelled, let self, let info = self.champSelectInfo,
                  info.isBlind, info.championKey == champion.key, !self.roleChosen else { return }
            self.assumedRole = role ?? Self.defaultRole(for: ChampionArchetype(champion: champion))
            self.handleChampSelect(info)
        }
    }

    func prefetchBaseBuild(for champion: DDChampion, role: Role, aram: Bool) {
        guard settings.useOPGG, let buildSource else { return }
        let key = "\(champion.id)|\(role.rawValue)|\(aram)"
        guard prefetchKey != key else { return }
        prefetchTask?.cancel()
        prefetchedBase = nil
        prefetchKey = key
        prefetchedARAM = aram
        let delayed = champSelectInfo?.step != .finish
        let sleep = self.sleep
        prefetchTask = Task { [weak self] in
            if delayed { do { try await sleep(.milliseconds(500)) } catch { return } }
            guard !Task.isCancelled else { return }
            let build = await ClientRecovery.retryBuild {
                await buildSource.baseBuild(championID: champion.id, role: role, aram: aram)
            }
            guard !Task.isCancelled, let self, self.prefetchKey == key else { return }
            self.prefetchedBase = build
            self.providerActivity.draftItems(self)
        }
    }
}


private extension Coordinator {
    func startClientLoop() {
        clientTask = pollingTask(every: Self.clientPollInterval) { await $0.clientTick() }
    }

    func startLiveLoop() {
        notRunningStreak = 0
        liveStatus = .waiting
        liveTask = pollingTask(every: Self.livePollInterval) { await $0.liveTick() }
    }

    func stopClientLoop() {
        stopEvents()
        clientTask?.cancel()
        clientTask = nil
    }

    func stopLiveLoop() {
        liveStatus = .absent
        currentMode = nil
        liveTask?.cancel()
        liveTask = nil
        if waitingForPlayer { waitingForPlayer = false }
        liveResponding = false
        notRunningStreak = 0
    }

    /// runs `tick` then sleeps, until cancelled or the coordinator is gone; holds no strong reference while asleep.
    func pollingTask(every interval: Duration,
                     tick: @escaping @MainActor (Coordinator) async -> Void) -> Task<Void, Never> {
        let sleep = self.sleep
        return Task { [weak self] in
            while !Task.isCancelled {
                if let coordinator = self { await tick(coordinator) } else { return }
                do { try await sleep(interval) } catch { return }
            }
        }
    }

    func stopEvents() {
        eventTask?.cancel()
        eventTask = nil
        lastEvent = nil
        nextSubscription = nil
    }

    func listen(_ source: ClientSource) {
        guard let stream = source as? ClientEvents, eventTask == nil,
              nextSubscription.map({ $0 <= .now }) ?? true else { return }
        nextSubscription = .now.advanced(by: .seconds(15))
        eventTask = Task { [weak self] in
            defer {
                if !Task.isCancelled {
                    self?.eventTask = nil
                    self?.lastEvent = nil
                }
            }
            guard let events = try? await stream.events() else { return }
            for await event in events {
                guard !Task.isCancelled, let self else { return }
                // Phase events do not identify the queue. Confirm a change of game via the
                // session response before allowing League scouting, picks or ready checks.
                if source is TFTSource {
                    if self.tft.active { self.lastEvent = nil; continue }
                    if case .phase(let next) = event, self.lcuPhase != next {
                        self.eventRevision &+= 1
                        self.lastEvent = nil
                        continue
                    }
                }
                switch event {
                case .phase(let phase):
                    self.handlePhase(phase)
                case .draft(let info):
                    guard self.lcuPhase == .champSelect else { continue }
                    guard !info.isBlind else { self.lastEvent = nil; continue }
                    self.handleChampSelect(info)
                case .readyCheck:
                    self.eventRevision &+= 1
                    // Keep accepts serialized in the existing polling loop. Always re-read the response there.
                    self.lastEvent = nil
                    continue
                case .endOfGame:
                    self.eventRevision &+= 1
                    self.awaitingPostGameRefresh = true
                    self.lastEvent = nil
                    continue
                }
                self.eventRevision &+= 1
                self.lastEvent = .now
            }
        }
    }

    func routeTFT(_ flow: TFTSession?, phase: GameflowPhase, source: TFTSource) async -> Bool {
        let previous = tft
        var state = previous
        state.update(session: flow, phase: phase)
        if state != previous { tft = state }
        guard state.active else { return false }
        if !previous.active {
            if session != nil { finalize() }
            clearLiveOutputs()
            scout.reset()
            clearSelection()
            spellGuard = SpellGuard()
            lobby.update([])
            finishedLatch = false
            reviewCandidateID = nil
        }
        lcuPhase = GameflowPhase.none
        reconcile()
        if state.wantsResult, let result = await source.tftResult(), !Task.isCancelled {
            tft.accept(result)
        }
        return true
    }

    func clientTick() async {
        if client == nil { client = makeClient() }
        guard let client else { return }
        // Quiet or broken sockets automatically fall back to the original two-second polling.
        if !checkingGameMode, let lastEvent, .now - lastEvent < .seconds(6), lcuPhase == .champSelect, champSelectInfo?.step != .finish { return }
        let revision = eventRevision
        let p: GameflowPhase
        let source = client as? TFTSource
        let flow = await source?.gameSession()
        guard !Task.isCancelled else { return }
        do {
            if let phase = flow?.phase, phase != .unknown { p = phase }
            else { p = try await client.phase() }
        } catch {
            if !Task.isCancelled { clientStatus = .unavailable }
            if !Task.isCancelled, tft.active {
                tft.update(session: nil, phase: .reconnect)
            }
            if !Task.isCancelled, checkingGameMode {
                checkingGameMode = false
                reconcile()
            }
            if !Task.isCancelled { providerActivity.observe(self) }
            // stale credentials / client restarting: rediscover next tick.
            if !Task.isCancelled, ClientRecovery.discard(error) { stopEvents(); self.client = nil }
            return
        }
        guard !Task.isCancelled, revision == eventRevision else { return }
        listen(client)
        clientStatus = .connected
        checkingGameMode = false
        if let source, await routeTFT(flow, phase: p, source: source) {
            await handleMatchmaking(.none, client: client)
            return
        }
        if Self.preGamePhases.contains(p) { currentQueue = nil; flowID = nil; customGame = false }
        if Self.gameAlivePhases.contains(p), let flow {
            currentQueue = flow.queueID ?? currentQueue
            flowID = flow.gameID ?? flowID
            customGame = customGame || flow.custom
            if let game = session { applyFlow(to: game) }
        }
        handlePhase(p)
        await handleMatchmaking(p, client: client)
        guard !Task.isCancelled else { return }
        if p == .lobby, settings.useOPGG, let source = client as? LobbySource {
            let picks = await source.swiftplayPicks()
            guard revision == eventRevision, !Task.isCancelled, settings.useOPGG else { return }
            lobby.update(picks)
        }
        guard p == .champSelect else { return }
        let info: ChampSelectInfo?
        do { info = try await client.champSelect() }
        catch let error as LCUClient.HTTPError where error.status == 404 { info = nil }
        catch { return }
        guard revision == eventRevision, !Task.isCancelled else { return }
        handleChampSelect(info)
        if settings.useOPGG, info?.step == .finish, let source = client as? CurrentRunesSource {
            let page = await source.currentRunes()
            guard !Task.isCancelled, revision == eventRevision, settings.useOPGG else { return }
            if currentRunes != page { currentRunes = page }
        } else if currentRunes != nil {
            currentRunes = nil
        }
    }

    func liveTick() async {
        defer { providerActivity.observe(self) }
        do {
            let s = try await live.fetch()
            guard !Task.isCancelled else { return }
            handleSnapshot(s)
            liveStatus = waitingForPlayer ? .waiting : .connected
            currentMode = s.gameData?.gameMode
        } catch let error as LiveClientError {
            guard !Task.isCancelled else { return }
            liveStatus = .unavailable
            switch error {
            case .notReady: liveStatus = .waiting; handleNotReady()
            case .notRunning: handleNotRunning()
            case .badPayload: break
            }
        } catch {
            if !Task.isCancelled { liveStatus = .unavailable }
        }
    }
}


private extension Coordinator {
    func handleNotReady(missingPlayer: Bool = false) {
        notRunningStreak = 0
        if !waitingForPlayer, missingPlayer || snapshot != nil {
            waitingForPlayer = true
            // Keep the game clock, trusted session snapshot, and event history intact.
            clearPlayerOutputs()
        }
        guard !liveResponding else { return }
        liveResponding = true
        reconcile()
    }

    func handleNotRunning() {
        guard let game = session, game.lastSnapshot != nil, !game.suspended else {
            if liveResponding {
                liveResponding = false
                reconcile()
            }
            return
        }
        notRunningStreak += 1
        // while the game process is alive a silent api is a stall or hitch, not the end of the game: keep the
        // game until game end or the process exits (league process changed).
        guard game.ended || (!gameRunning && notRunningStreak >= Self.reconnectGracePolls) else { return }
        finalize()
        reconcile()
    }

    func handleSnapshot(_ s: LiveGameSnapshot) {
        notRunningStreak = 0
        guard s.isReady, let gameTime = s.gameData?.gameTime, let me = s.me else {
            handleNotReady(missingPlayer: s.isReady && s.hasLiveFeatures)
            return
        }
        if session?.isTruncatedRoster(s, gameTime: gameTime) == true {
            handleNotReady()
            return
        }
        let clock = gameTime > 0
        if clock != gameClockRunning { gameClockRunning = clock }
        if waitingForPlayer { waitingForPlayer = false }
        // summoner's rift, the practice tool and howling abyss only: other modes (arena, custom maps) get no session.
        // only summoner's rift is recorded (goal result, death review, history entry).
        guard s.hasLiveFeatures else {
            if session != nil { finalize() }
            liveResponding = true
            reconcile()
            return
        }
        guard let game = trackedSession(for: s, me: me, gameTime: gameTime) else { return }
        applyFlow(to: game)
        game.ingest(s, gameTime: gameTime, catalog: itemCatalog)
        liveResponding = true
        if let current = game.lastSnapshot, current != snapshot {
            snapshot = current
            recompute(game)
        }
        reconcile()
    }

    /// the session `s` belongs to: a different game finalizes the current one first, then a new session opens.
    /// nil for a finished game the api still serves (post-game screen).
    func trackedSession(for s: LiveGameSnapshot, me: Player, gameTime: Double) -> GameSession? {
        let roster = Self.rosterKey(s)
        if let game = session {
            if game.continues(roster: roster, gameTime: gameTime) { return game }
            finalize()
            // a game was still running, so this is the next one and not the post-game screen, even with the same
            // players (a practice tool reset, a restarted custom game).
            finishedLatch = false
        }
        if finishedLatch, roster == lastFinishedRoster { return nil }
        finishedLatch = false
        let game = newSession(s, me: me, roster: roster, gameTime: gameTime)
        reviewLoader.cancel()
        cancelImport()
        session = game
        goalProgress = nil
        if s.isHowlingAbyss { onHowlingAbyssGame?(s.gameData?.gameMode ?? "") }
        return game
    }

    func newSession(_ s: LiveGameSnapshot, me: Player, roster: String, gameTime: Double) -> GameSession {
        let start = Date(timeIntervalSince1970: (now().timeIntervalSince1970 - gameTime).rounded())
        let champion = Self.champion(of: me, in: championCatalog)
        let championID = champion?.id ?? me.championID
        return GameSession(id: "\(Int(start.timeIntervalSince1970))-\(championID)", startDate: start,
                           champion: championID, role: sessionRole(me: me, champion: champion),
                           rosterKey: roster, gameTime: gameTime)
    }

    /// Prefer the live assignment, then the matching pick, then the archetype.
    func sessionRole(me: Player, champion: DDChampion?) -> Role? {
        if let role = me.position.flatMap({ Role(livePosition: $0) }) { return role }
        if let info = champSelectInfo, let key = info.championKey, champion?.key == key, let role = info.role {
            return role
        }
        return champion.map { Self.defaultRole(for: ChampionArchetype(champion: $0)) }
    }

    static func champion(of player: Player, in catalog: ChampionCatalog?) -> DDChampion? {
        catalog?.champion(id: player.championID) ?? catalog?.champion(displayName: player.championName)
    }
}


private extension Coordinator {
    func resetBuildSource() {
        lobby.update([])
        roleTask?.cancel()
        roleTask = nil
        prefetchKey = nil
        advisor.reset()
        scout.clearPools()
        prefetchTask?.cancel()
        prefetchTask = nil
        prefetchedBase = nil
        augments = []
        if let game = session {
            game.baseFetch?.cancel()
            game.baseFetch = nil
            game.base = nil
            game.augmentFetch?.cancel()
            game.augmentFetch = nil
            game.augmentsRequested = false
            baseBuild = nil
            suggestion = nil
            recompute(game)
        } else if settings.useOPGG, lcuPhase == .champSelect, let info = champSelectInfo {
            champSelectInfo = nil
            handleChampSelect(info)
        }
    }

    var scoutEnv: ScoutTracker.Env {
        .init(scout: client as? ScoutSource, pool: buildSource as? ChampionPoolSource, poolEnabled: settings.useOPGG,
              sleep: sleep)
    }

    var adviceEnv: ChampSelectAdvisor.Env {
        .init(source: buildSource as? ChampSelectAdviceSource, catalog: championCatalog, enabled: settings.useOPGG,
              sleep: sleep)
    }

    func applyFlow(to game: GameSession) {
        guard game.clientID == nil || flowID == nil || game.clientID == flowID else { return }
        game.clientID = flowID ?? game.clientID
        game.queue = currentQueue ?? game.queue
        game.excludeStats = game.excludeStats || customGame || game.queue.map { !LeagueQueue.rift.contains($0) } == true
    }

    func recompute(_ game: GameSession) {
        guard let s = snapshot else { return }
        let confirmed = s.me?.position.flatMap(Role.init(livePosition:))
        if game.paceRole != confirmed || game.paceQueue != currentQueue {
            game.paceFetch?.cancel()
            game.paceFetch = nil
            game.tierPace = nil
            game.paceRole = confirmed
            game.paceQueue = currentQueue
            game.paceTimelineDirty = true
        }
        if !game.excludeStats, s.isSummonersRift, let queue = currentQueue, LeagueQueue.ranked.contains(queue),
           let role = s.me?.position.flatMap(Role.init(livePosition:)), let source = client as? PaceSource,
           game.paceFetch == nil {
            game.paceFetch = Task { [weak self, weak game, sleep] in
                for delay in [0, 10, 30] {
                    if delay > 0 {
                        do { try await sleep(.seconds(delay)) } catch { return }
                    }
                    guard !Task.isCancelled, let self, let game, self.session === game,
                          self.currentQueue == queue, game.paceRole == role else { return }
                    let result = await source.nextTierPace(role: role, queue: queue, tier: nil)
                    guard !Task.isCancelled, self.session === game, self.currentQueue == queue,
                          game.paceRole == role else { return }
                    if let result {
                        game.tierPace = result
                        self.recompute(game)
                        return
                    }
                }
            }
        }
        if !game.excludeStats, s.isSummonersRift, currentQueue == 420, game.tierPace == nil,
           let role = s.me?.position.flatMap(Role.init(livePosition:)) {
            game.tierPace = scout.roleSamples[role]
        }
        let comparison = game.excludeStats && s.isSummonersRift ? nil : Performance.live(s, target: game.tierPace)
        if liveComparison != comparison { liveComparison = comparison }
        let pace = game.excludeStats && s.isSummonersRift ? nil : LivePace.make(s, queue: currentQueue, tier: game.tierPace, catalog: itemCatalog,
                                 records: records, rates: settings.practiceRates)
        if livePace != pace { livePace = pace }
        if game.excludeStats { paceTimeline = nil }
        else if game.paceTimelineDirty || (paceTimeline == nil && !game.paceMinutes.isEmpty) {
            paceTimeline = PaceTimeline.make(minutes: game.paceMinutes, role: confirmed, queue: currentQueue,
                                             tier: game.tierPace, history: records)
            game.paceTimelineDirty = false
        }
        let readings = game.timers.readings(s, settings: settings)
        if readings != buffReadings { buffReadings = readings }
        advisor.inGame(s, env: adviceEnv)
        if let engine { updateBuildOutputs(game, snapshot: s, engine: engine) }
        // independent of the engine; assign only on change so an unchanged line never invalidates observers.
        let line = settings.showJunglerLine && !s.isHowlingAbyss
            ? game.jungler.update(s, highlight: settings.highlightLaneEvents, includeHistory: true) : nil
        if line != jungler { jungler = line }
        let lead = settings.showGoldLead ? GoldLead.compute(snapshot: s, catalog: itemCatalog) : nil
        if lead != goldLead { goldLead = lead }
        updateLaneGuide(game, s)
        updateGoal(game)
    }

    func updateBuildOutputs(_ game: GameSession, snapshot s: LiveGameSnapshot, engine: CounterBuildEngine) {
        defer {
            let plan = threat.flatMap { TeamBuildPlan(snapshot: s, enemy: $0, suggestion: suggestion, engine: engine) }
            if teamPlan != plan { teamPlan = plan }
        }
        let gameTime = s.gameData?.gameTime ?? 0
        threat = ThreatProfile.analyze(enemies: s.enemies, catalog: engine.catalog, champions: engine.champions,
                                       gameTime: gameTime, classifier: engine.classifier)
        ensureBaseBuild(game, snapshot: s, engine: engine)
        ensureAugments(game, snapshot: s, engine: engine)
        let alerts = game.spikes.update(s, catalog: engine.catalog)
        game.logSpikes(alerts, at: gameTime)
        enqueueSpikes(alerts)
        // Revalidate the saved queue once the inventory is available.
        guard let me = s.me, me.hasInventory else {
            if !itemQueue.isEmpty { itemQueue = [] }
            if !itemOptions.isEmpty { itemOptions = [] }
            suggestion = nil
            return
        }
        var options = [ItemRef]()
        if game.shopper?.matchesPlayer(me) == true {
            let owned = Set(me.items.map(\.itemID))
            game.shoppingList.removeAll { owned.contains($0) }
        } else {
            game.shoppingList = []
            game.shopper = nil
        }
        suggestion = engine.suggest(snapshot: s, base: game.base, previous: suggestion,
                                    queue: game.shoppingList, choices: &options)
        // An unavailable choice can become legal again after the next purchase.
        let queue = game.shoppingList.compactMap { id in
            engine.catalog.item(id).map(ItemRef.init) ?? itemQueue.first { $0.id == id }
        }
        if itemQueue != queue { itemQueue = queue }
        if options != itemOptions { itemOptions = options }
    }

    func updateGoal(_ game: GameSession) {
        if game.excludeStats || game.lastSnapshot?.isHowlingAbyss == true {
            if goalProgress != nil { goalProgress = nil }
            return
        }
        if let latched = game.goalLatched {
            goalProgress = latched
            return
        }
        guard let s = game.lastSnapshot, let goal = settings.effectiveGoal() else {
            goalProgress = nil
            return
        }
        if let deadline = goal.deadline, let t = s.gameData?.gameTime, t <= deadline,
           let value = GoalTracker.pacedValue(goal, snapshot: s, catalog: itemCatalog) {
            game.goalBefore = (t, value)
        }
        let progress = GoalTracker.evaluate(goal, snapshot: s, catalog: itemCatalog, final: false, before: game.goalBefore)
        if progress.state == .achieved || progress.state == .failed { game.goalLatched = progress }
        goalProgress = progress
    }

    /// template immediately; op.gg (prefetched in champ select or fetched now) replaces it when it arrives.
    func ensureBaseBuild(_ game: GameSession, snapshot s: LiveGameSnapshot, engine: CounterBuildEngine) {
        guard let me = s.me else { return }
        let champion = Self.champion(of: me, in: engine.champions)
        let championID = champion?.id ?? me.championID
        let role = me.position.flatMap(Role.init(livePosition:)) ?? game.role ?? .mid
        guard game.base?.champion != championID || game.base?.role != role ||
                game.baseIsARAM != s.isHowlingAbyss else { return }
        game.baseIsARAM = s.isHowlingAbyss
        game.baseFetch?.cancel()
        game.baseFetch = nil
        suggestion = nil
        let aram = s.isHowlingAbyss
        if settings.useOPGG, prefetchedARAM == aram, prefetchedBase?.champion == championID,
           let prefetched = prefetchedBase?.forLiveRole(role, aram: aram) {
            setBaseBuild(prefetched, for: game)
            return
        }
        let catalog = engine.catalog
        let template = champion.map {
            ClassTemplates.baseBuild(for: $0, role: role, aram: aram, catalog: catalog, patch: catalog.version)
        } ?? ClassTemplates.baseBuild(archetype: .fighter, champion: championID, role: role, aram: aram,
                                      catalog: catalog, patch: catalog.version)
        setBaseBuild(template, for: game)
        fetchOPGGBuild(for: game, championID: championID, role: role, aram: aram)
    }

    func fetchOPGGBuild(for game: GameSession, championID: String, role: Role, aram: Bool) {
        guard settings.useOPGG, let buildSource, game.baseFetch == nil else { return }
        game.baseFetch = Task { [weak self, weak game] in
            guard !Task.isCancelled else { return }
            guard let fetched = await ClientRecovery.retryBuild({
                await buildSource.baseBuild(championID: championID, role: role, aram: aram)
            }),
                  !Task.isCancelled, fetched.champion == championID,
                  let build = fetched.forLiveRole(role, aram: aram),
                  let self, self.settings.useOPGG, let game, self.session === game else { return }
            self.setBaseBuild(build, for: game)
            if self.snapshot != nil { self.recompute(game) }
        }
    }

    /// howling abyss: the champion's best augments, fetched once per game (a failed fetch is not retried).
    func ensureAugments(_ game: GameSession, snapshot s: LiveGameSnapshot, engine: CounterBuildEngine) {
        guard s.isHowlingAbyss, !game.augmentsRequested, let me = s.me,
              let key = Self.champion(of: me, in: engine.champions)?.key, key > 0 else { return }
        guard settings.useOPGG, let buildSource else { return }
        game.augmentsRequested = true
        game.augmentFetch = Task { [weak self, weak game] in
            guard !Task.isCancelled else { return }
            let list = await buildSource.augments(championKey: key)
            guard !Task.isCancelled, let self, let game, self.session === game else { return }
            self.augments = list
        }
    }

    func setBaseBuild(_ build: BaseBuild, for game: GameSession) {
        game.base = build
        baseBuild = build
        providerActivity.observe(self)
    }

    func enqueueSpikes(_ alerts: [SpikeAlert]) {
        guard !alerts.isEmpty else { return }
        spikeQueue.append(contentsOf: alerts)
        showNextSpike()
    }

    func showNextSpike() {
        guard spikeAlerts.isEmpty, !spikeQueue.isEmpty else { return }
        let alert = spikeQueue.removeFirst()
        spikeAlerts = [alert]
        spikeHistory.append(alert)
        if spikeHistory.count > Self.spikeHistoryLimit { spikeHistory.removeFirst() }
        let sleep = self.sleep
        spikeTask = Task { [weak self] in
            do { try await sleep(Self.spikeAlertDuration) } catch { return }
            guard !Task.isCancelled, let self else { return }
            self.spikeAlerts = []
            self.spikeTask = nil
            self.showNextSpike()
        }
    }

    func clearLiveOutputs() {
        if gameClockRunning { gameClockRunning = false }
        scout.clearData()
        clearPlayerOutputs()
        baseBuild = nil
        augments = []
    }

    func clearPlayerOutputs() {
        advisor.reset()
        snapshot = nil
        goalProgress = nil
        suggestion = nil
        threat = nil
        teamPlan = nil
        buffReadings = []
        liveComparison = nil
        livePace = nil
        paceTimeline = nil
        itemQueue = []
        itemOptions = []
        jungler = nil
        jungleIndicator = nil
        laneGuide = nil
        goldLead = nil
        spikeTask?.cancel()
        spikeTask = nil
        spikeQueue = []
        spikeAlerts = []
    }
}


private extension Coordinator {
    /// builds and stores the record, posts the review, refreshes tilt. does not touch loops (call `reconcile`).
    func finalize() {
        guard let game = session else { return }
        session = nil
        currentQueue = nil
        flowID = nil
        customGame = false
        game.paceFetch?.cancel()
        game.baseFetch?.cancel()
        game.augmentFetch?.cancel()
        guard let last = game.lastSnapshot else { return }
        if game.excludeStats || !last.isRecordable {
            resetAfterGame(game, goalResult: nil)
            return
        }
        var record = game.makeRecord(finalSnapshot: last, goal: settings.effectiveGoal(), catalog: itemCatalog)
        record.clientGameID = game.clientID
        record.queueID = game.queue
        record = record.mergingGame(in: records)
        save(record)
        // shown by sync review once the game process has exited and the end-of-game flow is on screen.
        reviewCandidateID = record.canReview ? record.id : nil
        if !record.isVoid, let source = client as? PostGameSource,
           let key = championCatalog?.champion(id: record.champion)?.key {
            reviewLoader.load(record, championKey: key, client: source, sleep: sleep) { [weak self] updated in
                guard let self, let enriched = updated.enriching(self.records) else { return }
                self.save(enriched)
                if self.pendingReview?.id == enriched.id { self.pendingReview = enriched }
            }
        }
        resetAfterGame(game, goalResult: record.goalResult)
    }

    func save(_ record: GameRecord) {
        if let index = records.firstIndex(where: { $0.id == record.id }) {
            records[index] = record
        } else {
            records.append(record)
        }
        persist { store in await store.append(record) }
        recomputeHistoryStats()
    }

    func resetAfterGame(_ game: GameSession, goalResult: GoalProgress?) {
        clearLiveOutputs()
        goalProgress = goalResult
        finishedLatch = true
        lastFinishedRoster = game.rosterKey
        liveResponding = false
        notRunningStreak = 0
        clearSelection()
        refreshTilt()
    }

    /// applies review lifecycle after every phase evaluation: shows the review of the finished game once the end
    /// flow is on screen and the game process has exited; closes it when the flow is left or league exits.
    func syncReview() {
        guard let id = reviewCandidateID, !ReviewLifecycle.shouldClose(phase: phase) else {
            closeReview()
            return
        }
        guard let record = records.first(where: { $0.id == id }), pendingReview?.id != id,
              ReviewLifecycle.shouldShow(phase: phase, hasReviewableRecord: record.canReview,
                                         gameProcessRunning: gameRunning) else { return }
        pendingReview = record
    }

    func closeReview() {
        reviewCandidateID = nil
        if pendingReview != nil { pendingReview = nil }
    }
}


private extension Coordinator {
    func refreshTilt() {
        guard let client, now() >= tiltRetry else { return }
        tiltFetchedForClient = true
        tiltTask?.cancel()
        tiltTask = Task { [weak self] in
            let recent = try? await client.recentMatches(count: Self.recentMatchCount)
            guard !Task.isCancelled, let self else { return }
            guard let recent else {
                self.tiltRetry = self.now().addingTimeInterval(Double(ClientRecovery.historyDelay(self.tiltFailures)))
                self.tiltFailures = min(2, self.tiltFailures + 1)
                self.tiltFetchedForClient = false
                return
            }
            self.tiltFailures = 0
            self.tiltRetry = .distantPast
            self.matches = recent
            self.evaluateTilt()
        }
    }

    func evaluateTilt() {
        guard let matches else { return }
        let status = TiltGuard.evaluate(matches: matches, now: now(), settings: settings.tilt)
        tilt = status
        let kind: String? = switch status.reason {
        case .lossStreak?: "lossStreak"
        case .longSession?: "longSession"
        case nil: nil
        }
        if let kind, kind != lastNudgeKind, let message = status.message { onTiltNudge?(message) }
        lastNudgeKind = kind
    }

    func recomputeHistoryStats() {
        let stats = HistoryStats(records: records)
        goalStreak = stats.goalStreak
        lastSession = stats.lastSession
        deathCauseStats = stats.deathCauses
        let patterns = GamePatterns.compute(records: records)
        if patterns != self.patterns { self.patterns = patterns }
    }

    /// store writes run one after another, in call order.
    func persist(_ operation: @escaping @Sendable (Store) async -> Void) {
        let store = self.store
        let previous = persistTask
        persistTask = Task { [weak self] in
            await previous?.value
            await operation(store)
            self?.storageIssues = await store.issues
        }
    }
}


extension Coordinator {
    /// queue clock while queued, and the ready check: auto-accept (when on, and the player hasn't answered) then
    /// `onmatchfound`, once per ready check.
    func handleMatchmaking(_ p: GameflowPhase, client: ClientSource) async {
        guard p == .matchmaking || p == .readyCheck else {
            if queueStartedAt != nil { queueStartedAt = nil }
            if queueEstimate != nil { queueEstimate = nil }
            readyCheckHandled = false
            acceptAttempts = 0
            return
        }
        let revision = eventRevision
        let source = client as? MatchmakingSource
        let search = await source?.queueSearch()
        guard !Task.isCancelled, eventRevision == revision else { return }
        let start = search.map { now().addingTimeInterval(-$0.timeInQueue) } ?? queueStartedAt ?? now()
        // the poll runs every 2 s: only a real jump moves the clock, so it doesn't stutter.
        if queueStartedAt.map({ abs($0.timeIntervalSince(start)) > 2 }) ?? true { queueStartedAt = start }
        let estimate = search?.estimate.map { $0.rounded() }
        if estimate != queueEstimate { queueEstimate = estimate }

        guard p == .readyCheck else { readyCheckHandled = false; acceptAttempts = 0; return }
        guard !readyCheckHandled else { return }
        let response = search?.readyCheckResponse
        if let response, response != "None" {
            readyCheckHandled = true
            // our request can get through although its answer was lost; otherwise the player was faster.
            if response == "Accepted", acceptAttempts > 0 { onMatchFound?(true) }
            return
        }
        if settings.autoAccept, let modes = client as? TFTSource {
            let flow = await modes.gameSession()
            guard !Task.isCancelled, eventRevision == revision else { return }
            if flow?.canAcceptLeagueMatch != true {
                if flow?.phase == .readyCheck, let mode = flow?.mode, !mode.hasPrefix("TFT") {
                    readyCheckHandled = true
                    onMatchFound?(false)
                }
                return
            }
        }
        var accepted = false
        if settings.autoAccept, let source {
            // the check can still be opening (no response yet): try again next poll.
            guard response != nil else { return }
            acceptAttempts += 1
            accepted = await source.acceptReadyCheck()
            guard !Task.isCancelled else { return }
            if !accepted, acceptAttempts < Self.maxAcceptAttempts { return }
        }
        readyCheckHandled = true
        onMatchFound?(accepted)
    }
}
