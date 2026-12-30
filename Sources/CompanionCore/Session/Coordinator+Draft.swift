import Foundation

extension Coordinator {
    func clearSelection(preserveOpponent: Bool = false) {
        if !preserveOpponent {
            chosenOpponent = nil
            draftCounters.reset()
        }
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
            clearSelection(preserveOpponent: champSelectInfo?.gameID == info.gameID &&
                           champSelectInfo?.mapID == info.mapID && champSelectInfo?.role == info.role)
            advisor.reset()
        }
        if let chosenOpponent, !info.revealedEnemies.contains(chosenOpponent) { self.chosenOpponent = nil }
        if champSelectInfo != info { champSelectInfo = info }
        draftCounters.update(info, chosen: chosenOpponent, env: adviceEnv)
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
