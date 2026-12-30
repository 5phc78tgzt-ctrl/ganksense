import Foundation

extension Coordinator {
    func liveTick() async {
        defer { providerActivity.observe(self) }
        do {
            let s = try await live.fetch()
            guard !Task.isCancelled else { return }
            handleSnapshot(s)
            liveStatus = waitingForPlayer || pollGap != nil ? .waiting : .connected
            currentMode = s.gameData?.gameMode
        } catch let error as LiveClientError {
            guard !Task.isCancelled else { return }
            missFrame()
            liveStatus = .unavailable
            switch error {
            case .notReady: liveStatus = .waiting; if snapshot == nil { handleNotReady() }
            case .notRunning: handleNotRunning()
            case .badPayload: break
            }
        } catch {
            if !Task.isCancelled { missFrame(); liveStatus = .unavailable }
        }
    }
}


extension Coordinator {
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
            if !s.isReady, snapshot != nil { missFrame(); return }
            handleNotReady(missingPlayer: s.isReady && s.hasLiveFeatures)
            return
        }
        if session?.isTruncatedRoster(s, gameTime: gameTime) == true {
            missFrame()
            return
        }
        lastFrameTime = .now
        if pollGap != nil { pollGap = nil }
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


extension Coordinator {
    func resetBuildSource() {
        lobby.update([])
        roleTask?.cancel()
        roleTask = nil
        prefetchKey = nil
        advisor.reset()
        draftCounters.reset()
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
        game.laneNotebook.clearSightings(through: game.jungler.lastDeath)
        if line != jungler { jungler = line }
        let lead = settings.showGoldLead ? GoldLead.compute(snapshot: s, catalog: itemCatalog) : nil
        if lead != goldLead { goldLead = lead }
        updateLaneGuide(game, s)
        if dragonSummary != game.timers.dragonSummary { dragonSummary = game.timers.dragonSummary }
        var parts = [ItemRef]()
        if let catalog = itemCatalog, let suggestion, let me = s.me {
            parts = ShoppingPlan.components(target: suggestion.next.id, catalog: catalog, inventory: me.items.map(\.itemID))
        }
        let skills = settings.useOPGG && settings.skillReminder ? s.me.map(advisor.skillPriority) ?? [] : []
        let signal = game.signals.update(s, timers: readings, parts: parts, spikes: game.freshSpikes, jungle: line, skills: skills)
        if signal != liveAlert { liveAlert = signal }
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
        game.freshSpikes = alerts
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
        liveAlert = nil
        dragonSummary = nil
        pollGap = nil
        lastFrameTime = nil
        advisor.reset()
        draftCounters.reset()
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
