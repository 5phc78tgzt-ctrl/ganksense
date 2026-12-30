import Foundation

extension Coordinator {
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


extension Coordinator {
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
