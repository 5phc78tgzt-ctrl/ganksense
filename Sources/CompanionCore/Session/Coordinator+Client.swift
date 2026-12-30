import Foundation

extension Coordinator {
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


extension Coordinator {
    var lcuReportsGameAlive: Bool { lcuPhase.map { Self.gameAlivePhases.contains($0) } ?? false }
    var lcuReportsGameStarted: Bool { lcuPhase == .inProgress || lcuPhase == .gameStart }

    func beginClientSession() {
        namesTask?.cancel()
        namesTask = nil
        nextLanguageRead = .distantPast
        namesVersion = nil
        localItemNames = [:]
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
            draftCounters.reset()
            advisor.leftChampSelect(keepMatchup: !Self.preGamePhases.contains(p))
        }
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

}

extension Coordinator {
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
        // A client language is independent of the catalog being available.
        if let source = client as? LCUConnection, namesTask == nil, Date() >= nextLanguageRead {
            nextLanguageRead = Date().addingTimeInterval(10)
            namesTask = Task { [weak self] in
                guard let self else { return }
                defer { if !Task.isCancelled { self.namesTask = nil } }
                if let locale = await source.language(), !Task.isCancelled,
                   locale.range(of:"^[a-z]{2}_[A-Z]{2}$",options:.regularExpression) != nil {
                    self.nextLanguageRead = Date().addingTimeInterval(60)
                    if locale != self.settings.lastGameLocale {
                        var changed = self.settings
                        changed.lastGameLocale = locale
                        self.updateSettings(changed)
                    }
                }
                guard !Task.isCancelled, let dragon = self.dataDragon, let version = self.itemCatalog?.version else { return }
                let language = self.itemLanguage
                let identifier = version + "-" + language
                guard identifier != self.namesVersion else { return }
                if !self.localItemNames.isEmpty { self.localItemNames = [:] }
                if language == "en_US" { self.namesVersion = identifier; return }
                guard let names = try? await dragon.names(version:version,language:language),
                      !Task.isCancelled, self.itemCatalog?.version == version, self.itemLanguage == language else { return }
                self.namesVersion = identifier
                self.localItemNames = names
            }
        }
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
