import AppKit
import SwiftUI
import Observation
import CompanionCore

extension NSScreen {
    var companionID: String? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.stringValue
    }
}

private final class CompanionPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// A normal-level, nonactivating auxiliary window. Its lifecycle is independent of the Tab overlay.
@MainActor
final class CompanionDisplayController {
    private let model: AppModel
    private var window: NSPanel?
    private var manualWindow: NSWindow?
    private var closeObserver: NSObjectProtocol?

    func showWindow() {
        let board = manualWindow ?? {
            let w = NSWindow(contentViewController: NSHostingController(rootView: CompanionBoard(model: model, close: nil)))
            w.title = "GankSense"
            w.styleMask = [.titled, .closable, .resizable, .miniaturizable]
            w.contentMinSize = NSSize(width: 640, height: 420)
            w.setContentSize(NSSize(width: 960, height: 490))
            w.isReleasedWhenClosed = false
            w.center()
            manualWindow = w
            closeObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: w, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.model.manualCompanionOpen = false }
            }
            return w
        }()
        NSApp.activate()
        board.makeKeyAndOrderFront(nil)
        model.manualCompanionOpen = true
    }

    private func eligible(_ c: Coordinator) -> Bool {
        guard !c.settings.companionDisplay.isEmpty else { return false }
        if model.tftSession.active { return model.tftSession.phase == .inProgress || model.tftSession.phase == .lobby }
        return c.phase == .client(.champSelect) || c.phase == .inGame
    }
    private var observer: NSObjectProtocol?
    private var tracking: Task<Void, Never>?
    private var running = false
    private var dismissed = false

    init(model: AppModel) { self.model = model }

    func start() {
        running = true
        GameScreen.companionScreen = { [weak self] in
            guard let self else { return nil }
            if let window, window.isVisible { return window.screen?.companionID }
            if let manualWindow, manualWindow.isVisible { return manualWindow.screen?.companionID }
            return nil
        }
        observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.window?.orderOut(nil)
                self?.place()
            }
        }
        observe()
    }

    func stop() {
        running = false
        GameScreen.companionScreen = nil
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        model.manualCompanionOpen = false
        if let observer { NotificationCenter.default.removeObserver(observer) }
        tracking?.cancel()
        window?.orderOut(nil)
    }

    private func observe() {
        guard running else { return }
        let c = model.coordinator
        let enabled = withObservationTracking {
            eligible(c)
        } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }
        if !enabled {
            tracking?.cancel()
            tracking = nil
            window?.orderOut(nil)
            dismissed = false
            model.overlayDiagnostics.record(.second, c.settings.companionDisplay.isEmpty ?
                "Disabled in Overlay settings" : "Waiting for draft, a game or TFT")
            return
        }
        place()
        guard tracking == nil else { return }
        tracking = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                self?.place()
            }
        }
    }

    private func place() {
        let c = model.coordinator
        let screens = NSScreen.screens
        guard running, eligible(c) else { window?.orderOut(nil); return }
        guard !dismissed, screens.count > 1 else {
            window?.orderOut(nil)
            model.overlayDiagnostics.record(.second, dismissed ? "Dismissed" : "No second display connected")
            return
        }
        let inGame = model.tftSession.active ? model.tftSession.phase == .inProgress : c.phase == .inGame
        let tftPID = model.tftSession.active ? NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.riotgames.league.teamfighttactics").first?.processIdentifier : nil
        let league: String?
        if inGame {
            // Use the display ID directly. AppKit frames can lag behind a full-screen switch.
            league = GameScreen.gameDisplay(preferred: c.settings.gameDisplay,
                                             companion: c.settings.companionDisplay,
                                             processID: tftPID).map { String($0) }
        } else {
            league = ClientWindow.frame().flatMap { frame in
                screens.first { $0.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) }?.companionID
            }
        }
        guard let id = CompanionDisplay.target(c.settings.companionDisplay, screens: screens.compactMap(\.companionID),
                                               league: league),
              let target = screens.first(where: { $0.companionID == id }) else {
            window?.orderOut(nil)
            model.overlayDiagnostics.record(.second, league == nil ? "Cannot locate the League display" :
                "Selected display unavailable or in use by League")
            return
        }
        let panel = window ?? makePanel()

        let area = target.visibleFrame.insetBy(dx: 12, dy: 12)
        let width = min(area.width, model.tftSession.active ? 860 : 980)
        let height = min(area.height, model.tftSession.active ? 720 : 490)
        if panel.isVisible, panel.screen?.companionID == id,
           panel.frame.width == width && panel.frame.height == height { return }
        guard width >= 600, height >= 360 else {
            panel.orderOut(nil)
            model.overlayDiagnostics.record(.second, "Display area too small")
            return
        }
        panel.setFrame(NSRect(x: area.midX - width / 2, y: area.midY - height / 2, width: width, height: height),
                       display: true)
        panel.orderFrontRegardless()
        model.overlayDiagnostics.record(.second, "Shown on a separate display")
    }

    private func makePanel() -> NSPanel {
        let panel = CompanionPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: true)
        panel.level = .normal
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovable = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.backgroundColor = NSColor(LeagueTheme.navyDeep)
        let host = NSHostingView(rootView: CompanionBoard(model: model) { [weak self] in
            self?.dismissed = true
            self?.window?.orderOut(nil)
        })
        host.sizingOptions = []
        panel.contentView = host
        window = panel
        return panel
    }
}

/// Keep the scoreboard at three lines per player even with seven items.
private struct ScoutFormLine: View {
    let form: ScoutForm

    var body: some View {
        HStack(spacing: 5) {
            if let rate = form.percent {
                Text(verbatim: "\(rate)% (\(form.games))")
                    .foregroundStyle(LeagueTheme.text)
                    .help("Solo/Duo season win rate and games played")
            }
            if case let .streak(won, count)? = form.streak {
                HStack(spacing: 2) {
                    Image(systemName: won ? "arrow.up" : "arrow.down")
                    Text(verbatim: String(count))
                }
                .foregroundStyle(won ? LeagueTheme.teal : LeagueTheme.red)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(won ? Text("\(count) wins in a row") : Text("\(count) losses in a row"))
                .help(won ? Text("\(count) wins in a row") : Text("\(count) losses in a row"))
            }
        }
        .font(LeagueTheme.body(11, .semibold)).monospacedDigit().fixedSize()
    }
}

private struct CompanionBoard: View {
    let model: AppModel
    let close: (() -> Void)?
    private var c: Coordinator { model.coordinator }

    @State private var details = false
    private var isLive: Bool { c.phase == .inGame || c.phase == .client(.champSelect) }

    private var page: CompanionDisplay.Page {
        CompanionDisplay.page(phase: c.phase, connected: c.liveStatus == .connected,
                              automatic: close != nil, details: details, tabHeld: model.companionTabHeld)
    }

    private var caption: String {
        if model.tftSession.active { return "Teamfight Tactics" }
        switch c.phase {
        case .client(.champSelect): return "Champion select"
        case .inGame: return "Live game"
        case .postGame: return "Game review"
        case .client(.matchmaking): return "In queue"
        case .client(.readyCheck): return "Match found"
        default: return "Preparation"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("GANKSENSE").leagueLabel(color: LeagueTheme.gold, size: 15)
                Text(LocalizedStringKey(caption)).font(.headline)
                if !model.tftSession.active && page == .scoreboard {
                    Text("Teams · Release Tab to return").foregroundStyle(LeagueTheme.gold)
                } else if close == nil && !model.tftSession.active && isLive {
                    Picker("View", selection: $details) {
                        Text("Overview").tag(false)
                        Text("Details").tag(true)
                    }
                    .labelsHidden().pickerStyle(.segmented).frame(width: 176)
                }
                if !model.tftSession.active, c.phase == .inGame, !c.settings.overlayEnabled {
                    Button("Game HUD off · Enable") {
                        var settings = c.settings
                        settings.overlayEnabled = true
                        c.updateSettings(settings)
                    }
                    .controlSize(.small)
                    .help("Enable the in-game overlay with your saved cards")
                } else if !model.tftSession.active, c.phase == .inGame, page != .scoreboard, c.settings.showWhileHoldingTab {
                    Text("Hold Tab in League for teams").font(.caption).foregroundStyle(LeagueTheme.muted)
                }
                Spacer()
                if c.liveStatus == .connected, let time = c.snapshot?.gameData?.gameTime, (0...86400).contains(time) {
                    Text(String(format: "%d:%02d", Int(time) / 60, Int(time) % 60))
                        .monospacedDigit().foregroundStyle(LeagueTheme.teal)
                }
                if let close {
                    Button(action: close) { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).help("Hide for this match")
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            Divider()
            if model.tftSession.active {
                TFTWorkspace(model: model)
            } else if page != .details {
                overview
            } else {
                league
            }
        }
        .background(LeagueTheme.navyDeep)
        .foregroundStyle(LeagueTheme.text)
        .environment(\.colorScheme, .dark)
        .environment(\.locale,model.uiLocale)
        .task(id: c.settings.artEnabled ? c.championCatalog?.version : nil) {
            if c.settings.artEnabled && !model.isDemo { model.loadIcons() }
        }
        .onChange(of: c.phase) { details = false }
    }

    /// Keep a predictable reading order and fit the whole overview without scrolling.
    private var overview: some View {
        GeometryReader { proxy in
            let height: CGFloat = c.phase == .inGame && c.settings.coachEnabled ? 482 : 410
            let scale = min(proxy.size.width / 956, proxy.size.height / height)
            Group {
                if c.phase == .client(.champSelect) {
                    HStack(alignment: .top, spacing: 16) {
                        DraftControls(model: model).frame(width: 470)
                        VStack(alignment: .leading, spacing: 10) {
                            if model.draftStep != .finish {
                                DraftBanner(model: model, width: 410, slim: true)
                            }
                            DraftSynergyView(model: model)
                            if let build = model.shownBuild {
                                HStack { portrait(build.champion,size:30); Text(build.champion).font(.title2.bold()) }
                                items(Array(build.starter.prefix(2)), title: "Start")
                                items(Array(build.core.prefix(4)), title: "Core")
                            }
                            if let tip = c.advisor.matchup?.tip { Text(tip).lineLimit(3) }
                        }.frame(width: 420, alignment: .leading)
                    }
                } else if c.phase == .inGame, !c.gameClockRunning, let board = c.scout.board {
                    ScoutCard(board: board, loadingRanks: c.scout.loadingRanks,
                              iconURL: { model.coordinator.settings.artEnabled ? model.championIconURL(key: $0) : nil },
                              championName: { c.championCatalog?.champion(key: $0)?.name },
                              scale: 1.2, plan: c.loadingPlan)
                } else if let snapshot = c.snapshot, c.liveStatus == .connected {
                    VStack(alignment:.leading,spacing:6) {
                        if let analysis = c.roleAnalysis(snapshot) { analysisBar(analysis, snapshot) }
                        if page == .scoreboard { scoreboard(snapshot) }
                        else { compactGame(snapshot) }
                    }
                } else {
                    Text(c.loadingPlan ?? "Waiting for live game data")
                }
            }
            .frame(width: 956, height: height, alignment: .top)
            .environment(\.hudScale, 1)
            .scaleEffect(scale)
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }.padding(10)
    }

    @ViewBuilder private func portrait(_ id:String?, size:CGFloat = 18) -> some View {
        if c.settings.artEnabled, let url = model.championIconURL(id:id) {
            ItemIcon(url:url,size:size,itemName:id)
        }
    }

    private func analysisBar(_ analysis:RoleAnalysis, _ snapshot:LiveGameSnapshot) -> some View {
        HStack(spacing:12) {
            portrait(snapshot.me?.championID,size:34)
            VStack(alignment:.leading,spacing:4) {
                Text(analysis.matchup).foregroundStyle(LeagueTheme.gold)
                Text(analysis.summary).fontWeight(.semibold)
            }.frame(maxWidth:.infinity,alignment:.leading)
            VStack(alignment:.leading,spacing:4) {
                Text(analysis.trade)
                Text(analysis.risk).foregroundStyle(LeagueTheme.teal)
            }.frame(maxWidth:.infinity,alignment:.leading)
        }.font(LeagueTheme.body(13,.medium)).lineLimit(2).padding(8).leaguePanel()
    }

    private func compactGame(_ snapshot: LiveGameSnapshot) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                if let info = MatchInsights(snapshot) {
                    MatchInsightsCard(insights: info, comparison: c.liveComparison)
                }
                if let pace = c.livePace { PaceCard(pace: pace) }
                if let plan = c.teamPlan { TeamPlanCard(plan: plan) }
                else if let lead = c.goldLead { GoldLeadCard(lead: lead) }
            }.frame(width: 298)
            VStack(alignment: .leading, spacing: 8) {
                if let buy = c.displaySuggestion {
                    NextBuyCard(suggestion: buy, iconURL: model.itemIconURL(buy.next.id),
                                thenIconURL: buy.then.flatMap { model.itemIconURL($0.id) }, why: c.teamPlan?.why)
                } else {
                    Text(c.buildStatus).foregroundStyle(LeagueTheme.gold)
                }
                if let jungler = c.jungleIndicator {
                    HStack { portrait(JunglerTracker.enemyJungler(in:snapshot)?.championID,size:22); JunglerRow(status: jungler) }
                }
                if !snapshot.isHowlingAbyss {
                    HStack {
                        ForEach(Crest.allCases, id: \.self) { crest in
                            let dropped = c.buffReadings.first { $0.pickup && $0.label.hasPrefix(crest.rawValue) }
                            Button(crest.rawValue + (dropped.map { " " + $0.clock + " · Taken" } ?? " · Drop")) {
                                c.markBuff(crest, dropped == nil ? .dropped : .collected)
                            }
                            .disabled(dropped != nil && snapshot.localPlayerDead)
                        }
                    }.controlSize(.small)
                    ForEach(Array(c.buffReadings.filter { !$0.pickup }.prefix(4)), id: \.label) { timer in
                        HStack { GameLabel(timer.label); Spacer(); Text(timer.clock).monospacedDigit() }.font(.caption)
                    }
                } else if !c.augments.isEmpty {
                    AugmentsCard(augments: c.augments)
                }
            }.frame(width: 298)
            VStack(alignment: .leading, spacing: 8) {
                if let guide = c.laneGuide { LaneGuideCard(guide: guide) }
                if !snapshot.isHowlingAbyss {
                    MarkerPad(model:model,compact:true)
                }
                if let tip = c.liveTip { CoachingCard(tip: tip) }
            }.frame(width: 312)
        }
    }

    /// Two five-player columns and a third column of context. Nothing needs a scroll or focus change.
    private func scoreboard(_ snapshot: LiveGameSnapshot) -> some View {
        let lookup = ScoutLookup(snapshot.allPlayers, board: c.scout.board)
        return HStack(alignment: .top, spacing: 12) {
            roster("Your team", players: snapshot.me.map { [$0] + snapshot.allies } ?? [], lookup: lookup)
            roster("Opponents", players: snapshot.enemies, lookup: lookup)
            VStack(alignment: .leading, spacing: 8) {
                if let lead = c.goldLead { GoldLeadCard(lead: lead) }
                if let jungler = c.jungleIndicator {
                    HStack { portrait(JunglerTracker.enemyJungler(in:snapshot)?.championID,size:22); JunglerRow(status: jungler) }
                }
                if let plan = c.teamPlan, !plan.equipment.isEmpty {
                    EquipmentCard(plan: plan)
                } else if let plan = c.teamPlan {
                    TeamPlanCard(plan: plan)
                }
                if !c.itemQueue.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Purchase queue").leagueLabel(color: LeagueTheme.gold)
                        ForEach(Array(c.itemQueue.prefix(3)), id: \.id) { item in
                            HStack {
                                if c.settings.artEnabled {
                                    ItemIcon(url:model.itemIconURL(item.id),size:18,itemName:c.displayItem(item))
                                }
                                Text(c.displayItem(item)).lineLimit(1)
                                Spacer()
                                Text(c.itemOptions.contains(item) ? "\(item.cost)g" : "Currently unavailable").monospacedDigit().foregroundStyle(LeagueTheme.gold)
                            }
                        }
                    }
                    .font(LeagueTheme.body(12, .medium)).padding(8).leaguePanel()
                } else if let goal = c.goalProgress { GoalBadge(progress: goal) }
            }.frame(width: 304)
        }
    }

    private func mostValuableItem(_ row: MatchRow) -> String? {
        guard let catalog = c.itemCatalog else { return nil }
        return row.items.compactMap { catalog.item($0) }.filter { $0.goldTotal > 0 }
            .max { $0.goldTotal < $1.goldTotal }.map { c.localItemNames[$0.id] ?? $0.name }
    }

    private func roster(_ title: String, players: [Player], lookup: ScoutLookup) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text(LocalizedStringKey(title)).leagueLabel(color: LeagueTheme.gold, size: 12)
                Spacer(minLength: 0)
                Text("Solo/Duo · Streak").font(.caption).foregroundStyle(LeagueTheme.muted)
            }
            if players.isEmpty { Text("Waiting for players").foregroundStyle(LeagueTheme.muted) }
            ForEach(Array(players.prefix(5).enumerated()), id: \.offset) { _, player in
                let row = MatchRow(player)
                let key = c.championCatalog?.champion(id: player.championID)?.key
                    ?? c.championCatalog?.champion(displayName: player.championName)?.key
                let form = lookup.form(for: player, championKey: key)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        portrait(player.championID)
                        Text(row.champion).fontWeight(.semibold)
                            .foregroundStyle(row.dead ? LeagueTheme.muted : LeagueTheme.text)
                        Text(row.role).foregroundStyle(LeagueTheme.muted)
                        if row.dead { Text("Dead").foregroundStyle(LeagueTheme.red) }
                        else if let level = row.level { Text("Lv \(level)") }
                        Spacer(minLength: 0)
                        Text(row.kda ?? "—").monospacedDigit()
                        if let cs = row.cs { Text("\(cs) CS").foregroundStyle(LeagueTheme.gold) }
                    }
                    HStack(spacing: 5) {
                        if c.settings.artEnabled, let icons = model.icons {
                            ForEach(Array(player.spellKeys.prefix(2).enumerated()),id:\.offset) { _, key in
                                if let url = icons.spellURL(name:key) { ItemIcon(url:url,size:14) }
                            }
                        }
                        Text(row.spells.isEmpty ? "—" : row.spells).foregroundStyle(LeagueTheme.teal)
                        Spacer(minLength: 0)
                        if c.settings.artEnabled, let id = player.runes?.keystone?.id, let url = model.icons?.runeURL(id:id) {
                            ItemIcon(url:url,size:14)
                        }
                        if let name = player.runes?.keystone?.displayName {
                            Text(name).foregroundStyle(LeagueTheme.muted)
                        }
                    }
                    HStack(spacing: 3) {
                        ForEach(Array((c.settings.artEnabled ? row.items : []).enumerated()), id: \.offset) { _, id in
                            ItemIcon(url: model.itemIconURL(id), size: form == nil ? 23 : 20, frameColor: LeagueTheme.bronze,
                                     itemName: c.localItemNames[id] ?? c.itemCatalog?.item(id)?.name ?? String(id))
                        }
                        if let name = mostValuableItem(row) {
                            Text(name).font(.caption).foregroundStyle(LeagueTheme.muted).layoutPriority(-1)
                        }
                        Spacer(minLength: 0)
                        if let form { ScoutFormLine(form: form) }
                    }.frame(height: 23)
                }
                .font(LeagueTheme.body(12, .medium))
                .lineLimit(1).minimumScaleFactor(0.75)
                .frame(height: 65).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(10)
        .frame(width: 304, alignment: .topLeading)
        .leaguePanel()
    }

    private var league: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if c.phase == .client(.champSelect) {
                    draft
                } else if c.phase != .inGame {
                    HStack {
                        Button("History") { model.openHistory?() }
                        if let record = c.latestReviewableRecord {
                            Button("Review last game") { model.openGameReview?(record) }
                        }
                        Button("Teamfight Tactics") { model.openTFT?() }
                        Button("Settings") { model.openSettings?() }
                    }
                    PracticeEditor(model: model)
                    ClientSection(model: model)
                } else if let snapshot = c.snapshot, c.liveStatus == .connected {
                    if let analysis = c.roleAnalysis(snapshot) { analysisBar(analysis,snapshot) }
                    live(snapshot)
                    if let timeline = c.paceTimeline {
                        PaceChart(timeline: timeline).padding(12).leaguePanel()
                    }
                    MatchDashboard(model: model, snapshot: snapshot)
                } else {
                    GameLabel(c.waitingForPlayer ? "Waiting for your champion" : "Waiting for live game data")
                    if let plan = c.loadingPlan { Text(plan) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
        }
    }

    @ViewBuilder private var draft: some View {
        if model.draftStep != .finish {
            DraftBanner(model: model, width: 550, slim: false)
        } else {
            DraftSynergyView(model: model)
        }
        DraftControls(model: model)
        if let build = model.shownBuild {
            HStack { portrait(build.champion,size:30); Text(build.champion).font(.largeTitle.bold()) }
            GameLabel(build.source == .template ? "Built-in build" : "OP.GG build").leagueLabel(color: LeagueTheme.gold)
            items(build.starter, title: "Start")
            items(build.core, title: "Core")
        } else {
            Text("Waiting for your pick").font(.title2)
        }
        if let advice = c.advisor.advice {
            if let rune = model.shownRunes?.keystoneName { Text(rune).font(.headline) }
            Text((advice.spellNames + [advice.skillMax.joined(separator: " → ")]).filter { !$0.isEmpty }.joined(separator: "   ·   "))
        }
        if let tip = c.advisor.matchup?.tip { Text(tip) }
        if let goal = c.settings.effectiveGoal() { Text(goal.title).foregroundStyle(LeagueTheme.teal) }
    }

    @ViewBuilder private func items(_ ids: [Int], title: String) -> some View {
        if !ids.isEmpty {
            Text(LocalizedStringKey(title)).leagueLabel()
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), alignment: .leading)], spacing: 8) {
                ForEach(Array(ids.enumerated()), id: \.offset) { _, id in
                    HStack {
                        ItemIcon(url: model.itemIconURL(id), size: 36, frameColor: LeagueTheme.gold)
                        Text(c.localItemNames[id] ?? c.itemCatalog?.item(id)?.name ?? "Item \(id)").font(.callout.weight(.medium))
                    }
                }
            }
        }
    }

    private func live(_ snapshot: LiveGameSnapshot) -> some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                if let info = MatchInsights(snapshot) {
                    MatchInsightsCard(insights: info, comparison: c.liveComparison)
                }
                if let pace = c.livePace { PaceCard(pace: pace, expanded: true) }
                if let buy = c.displaySuggestion {
                    NextBuyCard(suggestion: buy, iconURL: model.itemIconURL(buy.next.id),
                                thenIconURL: buy.then.flatMap { model.itemIconURL($0.id) }, why: c.teamPlan?.why)
                    if let catalog = c.itemCatalog, let me = snapshot.me {
                        let parts = ShoppingPlan.components(target: buy.next.id, catalog: catalog, inventory: me.items.map(\.itemID))
                        ForEach(Array(parts.enumerated()), id: \.offset) { _, item in
                            HStack {
                                ItemIcon(url: model.itemIconURL(item.id), size: 26, frameColor: LeagueTheme.bronze)
                                Text(c.displayItem(item))
                                Spacer()
                                Text("\(item.cost)g").monospacedDigit().foregroundStyle(LeagueTheme.gold)
                            }
                        }
                    }
                }
                if let comparison = c.personalComparison { Text(comparison) }
                if let goal = c.goalProgress { GoalBadge(progress: goal) }
            }.frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 12) {
                if let tip = c.liveTip { CoachingCard(tip: tip) }
                if !c.buffReadings.isEmpty { BuffTimerCard(readings: c.buffReadings) }
                if let lead = c.goldLead { GoldLeadCard(lead: lead) }
                if let plan = c.teamPlan {
                    TeamPlanCard(plan: plan, expanded: true)
                    if !plan.equipment.isEmpty { EquipmentCard(plan: plan, expanded: true) }
                }
                if let threat = c.threat, !snapshot.enemies.isEmpty {
                    DamageMix(adShare: threat.adShare)
                    if threat.heavyCC { Text("Enemy team has heavy crowd control").foregroundStyle(LeagueTheme.gold) }
                }
                if let jungler = c.jungleIndicator {
                    HStack { portrait(JunglerTracker.enemyJungler(in:snapshot)?.championID,size:22); JunglerRow(status: jungler) }
                }
                if let spike = c.spikeAlerts.first { SpikeRow(alert: spike) }
                if !c.augments.isEmpty { AugmentsCard(augments: c.augments) }
                if let tip = c.advisor.matchup?.tip { Text(tip) }
            }.frame(maxWidth: .infinity)
        }
        .environment(\.hudScale, 1.05)
    }
}
