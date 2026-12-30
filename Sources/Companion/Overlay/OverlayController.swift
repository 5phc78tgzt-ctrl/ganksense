import AppKit
import SwiftUI
import Observation
import CompanionCore

/// Nonactivating, click-through panels. Tab, the starting purchase and death show their own
/// card sets. Otherwise only active alerts show, with independent expiry timers.
@MainActor
final class OverlayController {
    private let model: AppModel
    private var coordinator: Coordinator { model.coordinator }
    private let state = OverlayState()
    private lazy var panel = OverlayPanel(state: state, opposite: false)
    private lazy var otherPanel = OverlayPanel(state: state, opposite: true)
    private lazy var controls = HUDControls(model:model,state:state) { [weak self] in self?.quickCommand(.menu) }
    private var previewARAM = false
    private var previewMoment = OverlayMoment.tab

    private enum Preview { case off, timed, persistent }
    private var preview: Preview = .off
    private var previewContent: OverlayContent?
    private var previewTask: Task<Void, Never>?

    private var lastNextID: Int?
    private var lastSpikeID: String?
    private var lastJunglerKey: String?
    private var lastLaneEvent: Double?
    private var alertTimers: [OverlayAlert: AlertTimer] = [:]
    private var alertTasks: [OverlayAlert: Task<Void, Never>] = [:]
    private var alertToken = 0
    private var collapseTask: Task<Void, Never>?
    /// `--overlay-preview alerts`: the preview runs the alert mode on a loop instead of the whole hud.
    private let alertsDemo: Bool = {
        let a = ProcessInfo.processInfo.arguments
        return a.firstIndex(of: "--overlay-preview").map { $0 + 1 < a.count && a[$0 + 1] == "alerts" } ?? false
    }()
    private let tab = TabWatcher()
    private lazy var quickHUD = QuickHUDPanel(model: model) { [weak self] command in
        self?.quickCommand(command)
    }
    private var tabHeld = false
    private var previousShop = false
    private var learnShopUntil: TimeInterval?
    private var shopClickArea: CGRect?
    private var frozen = false
    private var lastGoalState: GoalState?

    private var shown = false
    private var layoutDetached = Set<OverlayModule>()
    private var layoutReady = false
    private var targetDisplay: CGDirectDisplayID?
    private var orderNote = ""
    private var screenObserver: NSObjectProtocol?
    private var spaceObserver: NSObjectProtocol?
    private var recheck: Task<Void, Never>?

    static let previewDuration: Duration = .seconds(5)

    init(model: AppModel) {
        self.model = model
    }

    func start() {
        tab.onChange = { [weak self] held in
            guard let self else { return }
            self.tabHeld = held
            if held { self.coordinator.scout.dismissOpening() }
            if held { self.model.lastTab = .now; self.model.feedback("Tab") }
            self.model.companionTabHeld = held
            AppLog.app.notice("Tab \(held ? "held" : "released", privacy: .public)")
            self.refreshActive()
        }
        tab.onQuickCommand = { [weak self] in self?.quickCommand($0) }
        tab.onShortcutRegistration = { [weak self] key, success in
            self?.model.unavailableHUDShortcut = success ? nil : key
        }
        model.clearOverlayPin = { [weak self] in
            self?.state.temporaryPin = nil
        }
        model.overlayChoicesChanged = { [weak self] card in
            guard let self else { return }
            if self.state.temporaryPin == card { self.state.temporaryPin = nil }
            self.update()
        }
        model.learnShopButton = { [weak self] in self?.learnShopButton() }
        tab.onShopClick = { [weak self] point in self?.shopClick(point) }
        tab.quickOpen = { [weak self] in self?.quickHUD.isOpen == true || self?.model.editingHUD == true }
        tab.onUnavailable = { [weak self] keys in
            if self?.model.unregisteredKeys != keys { self?.model.unregisteredKeys = keys }
        }
        tab.onMark = { [weak self] crest, action in
            self?.coordinator.markBuff(crest,action)
            self?.model.feedback(crest.rawValue)
        }
        tab.onPointer = { [weak self] in self?.samplePointer() }
        tab.onMarkLane = { [weak self] mark in self?.coordinator.markLane(mark); self?.model.feedback(mark.rawValue) }
        tab.onShopChange = { [weak self] trigger in
            guard let self else { return }
            if self.tab.shopOpen {
                self.model.lastShop = (.now, trigger)
                self.coordinator.scout.dismissOpening()
            }
            self.update()
        }
        tab.onFrontmostChange = { [weak self] in
            guard let self else { return }
            self.update()
            if self.tab.gameFrontmost { self.displayChanged() }
        }
        observe()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.displayChanged()
            }
        }
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.displayChanged() }
        }
        model.showOverlayPreview = { [weak self] in self?.showPreview(persistent: false) }
        model.previewLayout = { [weak self] aram, moment in
            self?.showPreview(persistent: false, aram: aram, moment: moment)
        }
    }

    /// shows the overlay with static demo data at full opacity: 5 s, with a countdown (settings button) or until quit
    /// (`--overlay-preview`, always full opacity).
    func showPreview(persistent: Bool, aram: Bool = false, moment: OverlayMoment = .tab) {
        guard persistent || model.canPreviewOverlays else { return }
        previewTask?.cancel()
        previewTask = Task { [weak self] in
            let sample = await PreviewData.overlay()
            guard let self, !Task.isCancelled else { return }
            guard let data = sample else {
                self.model.overlayDiagnostics.record(.game, "Preview unavailable · Missing sample data")
                return
            }
            guard persistent || self.model.canPreviewOverlays else { return }
            self.previewARAM = aram || Self.aramDemo
            self.previewMoment = moment
            self.previewContent = self.content(from: data)
            self.preview = persistent ? .persistent : .timed
            let end = persistent ? nil : Date().addingTimeInterval(Double(Self.previewDuration.components.seconds))
            self.state.previewEndsAt = end
            self.model.overlayPreviewEndsAt = end
            self.update()
            if self.alertsDemo { self.runAlertsDemo(); return }
            guard !persistent else { return }
            try? await Task.sleep(for: Self.previewDuration)
            guard !Task.isCancelled else { return }
            self.endTimedPreview()
            self.update()
        }
    }

    private func endTimedPreview() {
        previewTask?.cancel()
        previewTask = nil
        state.previewEndsAt = nil
        model.overlayPreviewEndsAt = nil
        preview = .off
        previewContent = nil
        resetEdges()
    }

    private func observe() {
        withObservationTracking { update() } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }
    }

    /// reads every coordinator property the overlay depends on (so they are all tracked) and applies them.
    private func update() {
        let c = coordinator
        let settings = c.settings

        // Read this even while idle so a new session also cancels a preview started between polls.
        let canPreview = model.canPreviewOverlays
        if preview == .timed, !canPreview { endTimedPreview() }
        let feed = OverlayVisibility.feed(phase: c.phase, status: c.liveStatus, snapshot: c.snapshot, gap: c.pollGap)
        if feed == .frozen, shown, settings.overlayEnabled, !model.popoverOpen, preview == .off {
            tab.syncFrontmost()
            if tab.gameFrontmost {
                controls.freeze()
                learnShopUntil = nil
                frozen = true
                tab.paused = true
                for window in [panel, otherPanel] where window.isVisible { window.alphaValue = 0.55 }
                model.overlayDiagnostics.record(.game, "Live data delayed · Timers paused")
                return
            }
        }
        if frozen {
            tab.paused = false
            frozen = false
            for window in [panel, otherPanel] where window.isVisible { window.alphaValue = 1 }
        }
        tab.bindings = settings.shortcutKeys
        tab.modifiers = settings.markModifiers
        if let snapshot = c.snapshot { tab.updateDeath(snapshot.localPlayerDead) }
        let running = feed == .live && !model.popoverOpen
        let liveVisible = running && settings.overlayEnabled
        let stalled = preview == .off && settings.overlayEnabled && feed == .stalled
        // A game can switch to fullscreen without a fresh workspace activation notification.
        if running { tab.syncFrontmost() }
        let background = liveVisible && OverlayVisibility.isBackgroundGame(
            gameFrontmost: tab.gameFrontmost, preview: preview != .off, demo: model.isDemo)
        if background || stalled || model.popoverOpen || feed == .frozen, shown {
            // Order out before stopping Tab. Releasing it can synchronously refresh the remaining alert rows.
            hide()
            set(\.active, false)
            collapse()
        }
        // Sample enabled shortcuts only during a foreground game.
        let buffs = settings.buffShortcuts && c.snapshot?.isHowlingAbyss == false && c.liveStatus == .connected
        let shopEnabled = settings.overlayEnabled && settings.showShopOverlay
        let tabEnabled = settings.showWhileHoldingTab && (settings.overlayEnabled || !settings.companionDisplay.isEmpty || model.manualCompanionOpen)
        let pointer = liveVisible && settings.clickToPin
        let lane = liveVisible && settings.laneShortcuts && c.snapshot?.isHowlingAbyss == false
        let quick = settings.quickHUD && !c.tft.active
        let gameActive = running && tab.gameFrontmost && preview == .off && !c.tft.active
        if !gameActive || !quick || !shopEnabled || model.editingHUD {
            learnShopUntil = nil
        } else if let end = learnShopUntil, ProcessInfo.processInfo.systemUptime >= end {
            learnShopUntil = nil
            model.feedback("Position not saved")
        }
        let watchButton = gameActive && shopEnabled && (learnShopUntil != nil || settings.shopButton != nil)
        let gameArea = gameActive && (quick || watchButton) ? targetArea() : nil
        // Toggling the Dock can change visibleFrame without moving the game's gold counter.
        shopClickArea = watchButton ? gameArea?.frame : nil
        if !gameActive || !quick {
            controls.close()
            if model.editingHUD { model.editingHUD = false }
        } else if let area = gameArea {
            controls.refresh(area)
            if model.editingHUD { quickHUD.close() }
        }
        if !quick || !running || !tab.gameFrontmost || preview != .off { quickHUD.close() }
        tab.setActive(gameActive && TabGate.isActive(
            phase: c.phase, hasActiveSnapshot: TabGate.isActiveSnapshot(c.snapshot),
            gameFrontmost: tab.gameFrontmost, enabled: tabEnabled || buffs || shopEnabled || lane || pointer || quick),
            tab: tabEnabled, buffs: buffs, shopEnabled: shopEnabled, shopClick: watchButton,
            lane: lane, pointer: pointer, quick: quick, shortcut: settings.hudMenuShortcut)

        if quickHUD.isOpen, let area = gameArea { quickHUD.place(in: area.visible) }
        if stalled || model.popoverOpen || feed == .frozen {
            // Let existing alert deadlines expire without replaying them on recovery.
            model.overlayDiagnostics.record(.game, c.waitingForPlayer ?
                "Waiting for a unique player identity" : "Waiting for live game data")
            return
        }
        if preview != .off, var previewContent {
            if !settings.showJunglerLine { previewContent.jungler = nil }
            if !settings.showGoldLead { previewContent.goldLead = nil }
            set(\.content, previewContent)
            show(reason: "preview")
            refreshActive()
        } else if liveVisible, let snapshot = c.snapshot {
            var content = OverlayContent(
                goal: c.goalProgress,
                suggestion: snapshot.localPlayerDead || tab.shopOpen ? c.suggestion : c.suggestion?.quantizedForDisplay(),
                nextIconURL: c.suggestion.flatMap { model.itemIconURL($0.next.id) },
                thenIconURL: c.suggestion?.then.flatMap { model.itemIconURL($0.id) },
                adShare: snapshot.enemies.isEmpty ? nil : c.threat.map { ($0.adShare * 100).rounded() / 100 },
                spike: c.liveAlert,
                jungler: c.jungleIndicator,
                augments: snapshot.isHowlingAbyss ? c.augments : [],
                goldLead: c.goldLead)
            content.language = c.uiLanguage
            content.report = c.roleAnalysis(snapshot)?.summary
            if !settings.artEnabled { content.nextIconURL = nil; content.thenIconURL = nil }
            else if let j = JunglerTracker.enemyJungler(in:snapshot) {
                content.jungleIcon = model.championIconURL(id:j.championID)
            }
            if let suggestion = c.suggestion, let catalog = c.itemCatalog, let me = snapshot.me {
                content.nextLabel = c.displayItem(suggestion.next)
                let gold = snapshot.activePlayer?.currentGold ?? 0
                let parts = ShoppingPlan.components(target: suggestion.next.id, catalog: catalog,
                                                    inventory: me.items.map(\.itemID))
                if settings.artEnabled {
                    let budget = Int(exactly:gold.rounded(.down)) ?? 0
                    let selected = ShoppingPlan.affordable(parts,gold:budget)
                    let purchase = suggestion.costRemaining == 0 ? [suggestion.next] : (selected.isEmpty ? parts : selected)
                    content.partIcons = purchase.prefix(4).compactMap { model.itemIconURL($0.id) }
                }
                if suggestion.costRemaining == 0 { content.shopping = ["Can buy now · " + c.displayItem(suggestion.next)] }
                else {
                    let budget = Int(exactly: gold.rounded(.down)) ?? 0
                    let now = ShoppingPlan.affordable(parts, gold: budget)
                    if now.isEmpty {
                        content.shopping = parts.prefix(3).map { c.displayItem($0) + " · " + String($0.cost) }
                    } else {
                        let amount = now.reduce(0) { $0 + $1.cost }
                        content.shopping = ["Buy now: " + now.map { c.displayItem($0) }.joined(separator: " + ") + " = \(amount)g"]
                    }
                }
                if let extra = suggestion.optionalComponent { content.shopping.append("Optional · " + c.displayItem(extra)) }
                if let build = c.baseBuild {
                    content.source = (build.source == .opgg ? "OP.GG" : "Built-in") + " · " + build.patch
                }
            }
            if c.suggestion == nil {
                let status = ShoppingPlan.unavailableReason(snapshot: snapshot, catalogReady: c.itemCatalog != nil)
                content.purchaseStatus = status
                content.shopping = [status]
            } else if content.shopping.isEmpty, let suggestion = c.suggestion {
                // Starting items and a recipe with every part owned can still
                // require gold. Keep the shopping row useful in either case.
                content.shopping = [(content.nextLabel ?? suggestion.next.name) + " · \(suggestion.costRemaining)g left"]
            }
            content.insights = MatchInsights(snapshot)
            content.liveComparison = c.liveComparison
            if c.liveStatus == .connected {
                content.timers = c.buffReadings
                content.soul = c.dragonSummary
                if !snapshot.isHowlingAbyss, settings.clickToPin { content.pickupDuration = settings.pickupSeconds }
                content.pace = c.livePace
                content.tip = c.liveTip
                content.spells = snapshot.enemies.prefix(5).map(MatchRow.init).filter { !$0.spells.isEmpty }
            }
            if settings.showGoldLead { content.comparison = c.personalComparison }
            content.guide = c.laneGuide
            content.plan = c.teamPlan
            set(\.content, content)
            // Keep the original alert deadlines and trigger history. Returning to League must not replay old alerts.
            guard !background else {
                model.overlayDiagnostics.record(.game, "Hidden · League is in the background")
                return
            }
            show(reason: "live")
            refreshActive()
            if !state.active && tab.gameFrontmost {
                // A quiet period can be the only time macOS supplies usable full-screen bounds.
                _ = targetArea()
            }
        } else {
            hide()
            resetEdges()
            let reason: String
            if !settings.overlayEnabled { reason = "Disabled in Overlay settings" }
            else if c.tft.active { reason = "TFT session · League cards are off" }
            else if c.waitingForPlayer { reason = "Waiting for a unique player identity" }
            else if c.phase != .inGame { reason = "Waiting for a League game" }
            else if c.snapshot != nil { reason = "Waiting for the game clock" }
            else if c.liveStatus == .connected { reason = "Unsupported game mode" }
            else { reason = "Waiting for live game data" }
            model.overlayDiagnostics.record(.game, reason)
        }
    }

    private func quickCommand(_ command: QuickHUDShortcut.Command) {
        guard tab.gameFrontmost, coordinator.settings.quickHUD, !coordinator.tft.active, preview == .off,
              OverlayVisibility.feed(phase: coordinator.phase, status: coordinator.liveStatus,
                                     snapshot: coordinator.snapshot) == .live else {
            quickHUD.close()
            return
        }
        if command == .menu {
            learnShopUntil = nil
            coordinator.scout.dismissOpening()
            if model.editingHUD { model.editingHUD = false; return }
            if quickHUD.isOpen { quickHUD.close() }
            else if let area = targetArea() { quickHUD.open(in: area.visible) }
            return
        }
        guard quickHUD.isOpen else { return }
        var settings = coordinator.settings
        switch command {
        case .menu: return
        case .restore: settings.restoreGameHUD()
        case .overlay: settings.overlayEnabled.toggle()
        case .tab: settings.showWhileHoldingTab.toggle()
        case .shop:
            guard settings.overlayEnabled, settings.showShopOverlay else { return }
            quickHUD.close()
            tab.showShop(from: .menu)
            return
        }
        coordinator.updateSettings(settings)
        if command == .restore {
            quickHUD.close()
            // Match the focus change that recovers a lost full-screen surface.
            for window in [panel, otherPanel] where window.isVisible { window.orderOut(nil) }
            update()
            displayChanged()
        }
    }

    /// Opt in by clicking the fixed gold control once. A moving shopkeeper
    /// has no stable position or public live event, so never guess its location.
    private func learnShopButton() {
        guard quickHUD.isOpen, tab.gameFrontmost, !frozen, !coordinator.tft.active,
              preview == .off, coordinator.settings.overlayEnabled, coordinator.settings.showShopOverlay,
              coordinator.liveStatus == .connected else { return }
        quickHUD.close()
        learnShopUntil = ProcessInfo.processInfo.systemUptime + 8
        model.feedback("Click your gold")
        update()
    }

    private func shopClick(_ point: CGPoint) {
        guard tab.gameFrontmost, !quickHUD.isOpen, !model.editingHUD, !frozen, preview == .off,
              !coordinator.tft.active, coordinator.phase == .inGame, coordinator.liveStatus == .connected,
              coordinator.settings.overlayEnabled, coordinator.settings.showShopOverlay,
              let area = shopClickArea, let snapshot = coordinator.snapshot else { return }
        var settings = coordinator.settings
        if let until = learnShopUntil {
            learnShopUntil = nil
            guard ProcessInfo.processInfo.systemUptime < until,
                  let target = ShopButton(point: point, in: area, aram: snapshot.isHowlingAbyss) else {
                model.feedback("Position not saved")
                update()
                return
            }
            settings.shopButton = target
            coordinator.updateSettings(settings)
            model.feedback("Gold button saved")
        } else {
            guard settings.shopButton?.matches(point, in: area, aram: snapshot.isHowlingAbyss) == true else { return }
        }
        tab.showShop(from: .button)
    }

    /// Only observe the button while the game is foreground and the HUD is visible.
    /// The nonactivating panels continue to pass all clicks through to League.
    private func samplePointer() {
        guard shown, state.active, preview == .off, !frozen, tabHeld, state.moment == .tab,
              coordinator.settings.clickToPin, tab.gameFrontmost else { return }
        let mouse = NSEvent.mouseLocation
        var surfaces: [(NSWindow,[OverlayModule])] = [(panel,state.rails.main.cards),(otherPanel,state.rails.opposite.cards)]
        if let custom = controls.hitSurface { surfaces.append(custom) }
        for (window, cards) in surfaces where window.isVisible && window.isOnActiveSpace {
            guard let point = HUDPlacement.localMouse(mouse,in:window.frame) else { continue }
            let bounds = window === panel || window === otherPanel ? state.bounds : state.freeBounds
            guard let card = cards.first(where: { bounds[$0]?.contains(point) == true }) else { continue }
            if card == .timers, state.moment == .tab, state.content.pickupDuration != nil,
               let crest = Crest.allCases.first(where: { state.buffBounds[$0]?.contains(point) == true }) {
                let dropped = state.content.timers.contains { $0.pickup && $0.label.hasPrefix(crest.rawValue) }
                coordinator.markBuff(crest, dropped ? .collected : .dropped)
                return
            }
            state.temporaryPin = state.temporaryPin == card ? nil : card
            refreshActive()
            return
        }
    }

    /// The new Space can become active before the window server reports the final game bounds.
    private func displayChanged() {
        recheck?.cancel()
        guard shown else { return }
        recheck = Task { [weak self] in
            for delay in [0, 250, 750] {
                if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
                guard let self, !Task.isCancelled, self.shown else { return }
                self.update()
                self.keepHUDInFront()
            }
            // Fullscreen may reclaim the front surface well after a Space change.
            // Keep checking even when there are no new game events or key presses.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self, self.shown, self.preview == .off,
                      self.tab.gameFrontmost else { return }
                self.tab.syncFrontmost()
                guard self.tab.gameFrontmost else { self.update(); return }
                self.keepHUDInFront()
            }
        }
    }

    private func keepHUDInFront() {
        guard shown, state.active, !frozen, preview == .off, tab.gameFrontmost else { return }
        let stacks = [(panel, state.rails.main), (otherPanel, state.rails.opposite)]
        for (window, stack) in stacks where !stack.cards.isEmpty {
            if !window.isVisible || !window.isOnActiveSpace || window.alphaValue < 0.99 {
                refreshActive()
                break
            }
            window.orderFrontRegardless()
        }
        quickHUD.keepAboveCards()
    }

    /// Recalculate when controls, the game display, a visibility trigger or the card set changes.
    private func applyLayout(raise: Bool) {
        layoutReady = false
        guard shown, let area = targetArea() else { return }
        let settings = coordinator.settings
        let aram = preview != .off ? previewARAM : coordinator.snapshot?.isHowlingAbyss == true
        let args = CommandLine.arguments
        var exactScale: CGFloat?
        if let i = args.firstIndex(of: "--overlay-scale"), i + 1 < args.count, let v = Double(args[i + 1]), v.isFinite {
            exactScale = CGFloat(min(max(v, 0.6), 1.6))
        }
        var placements = aram ? settings.aramRails : settings.riftRails
        if state.moment == .dead {
            for card in [OverlayModule.shopping,.timers] where !state.pinned.contains(card) && state.temporaryPin != card {
                if (placements[card.rawValue] ?? .automatic) == .automatic {
                    placements[card.rawValue] = (settings.overlayCorner == .leftUpper) == (card == .timers) ? .main : .opposite
                }
            }
        }
        let screen = NSScreen.screens.first { GameScreen.displayID($0) == area.display }
        let detached = preview == .off && model.coordinator.settings.quickHUD ? controls.detached(in:area) : []
        layoutReady = true
        layoutDetached = detached
        let rails = OverlayRails(cards: state.visibleCards.filter { !detached.contains($0) },
                                placements: placements,
                                anchor: settings.overlayCorner, visible: area.visible,
                                requestedScale: CGFloat(settings.overlayScale) * Self.screenFactor(area),
                                width: LeagueTheme.moduleWidth, padding: OverlayLayout.shadowPadding,
                                scoreboard: state.moment == .tab || state.moment == .shop || tab.shopOpen,
                                timer: state.previewEndsAt != nil,
                                exactScale: exactScale, heights: state.cardHeights, reference: state.layoutReference,
                                readable: true, minimapLeft: settings.minimapLeft, hudSize: CGFloat(settings.leagueHUDSize),
                                safeTop: screen?.safeAreaInsets.top ?? 0)
        set(\.rails, rails)
        let changedDisplay = targetDisplay != area.display
        targetDisplay = area.display
        orderNote = ""
        place(panel, stack: rails.main, raise: raise || changedDisplay, order: area.order)
        place(otherPanel, stack: rails.opposite, raise: raise || changedDisplay, order: area.order)
    }

    private func place(_ window: OverlayPanel, stack: OverlayRails.Stack, raise: Bool, order: GameDisplay.Order) {
        guard !stack.frame.isEmpty else {
            if window.isVisible { window.orderOut(nil) }
            return
        }
        let moved = !window.frame.intersects(stack.frame)
        let wrongDisplay = targetDisplay != nil && window.screen.flatMap(GameScreen.displayID) != targetDisplay
        let position = window.isVisible ? order.position(of: window.windowNumber) : .unknown
        let lost = position == .behind || position == .missing
        if lost && state.active {
            orderNote = position == .behind ? " · Retried panel behind League" : " · Retried missing panel"
        }
        // Rejoin the Space on both sides of a transition, including closing
        // shop, releasing Tab and returning to lane after respawn.
        let attach = raise && preview == .off
        if window.isVisible && (attach || wrongDisplay || !window.isOnActiveSpace || position == .behind) {
            window.orderOut(nil)
        }
        if window.frame != stack.frame { window.setFrame(stack.frame, display: false) }
        // Keep previews at the usual level. Only raise over the full-screen shield
        // during a foreground game. The panels never take focus or mouse events.
        let shield = Int(CGShieldingWindowLevel())
        let overGame = preview == .off && tab.gameFrontmost
        let level = overGame ? GamePanel.foregroundLevel.rawValue : shield
        let levelChanged = window.level.rawValue != level
        if levelChanged { window.level = NSWindow.Level(rawValue: level) }
        guard OverlayVisibility.needsFront(transition: raise || levelChanged || lost, moved: moved,
                                            ordered: window.isVisible, activeSpace: window.isOnActiveSpace,
                                            opaque: window.alphaValue >= 0.99,
                                            exposed: window.occlusionState.contains(.visible)) else { return }
        // Do not share an alpha transition between the two independent panels.
        // A delayed fade must not turn a visible, already-pinned HUD transparent.
        window.alphaValue = 1
        window.orderFrontRegardless()
        quickHUD.keepAboveCards()
        if attach || lost { window.contentView?.needsDisplay = true }
    }

    /// assigns only on change, so a 1 hz tick with identical data does not re-render the hud.
    private func set<V: Equatable>(_ key: ReferenceWritableKeyPath<OverlayState, V>, _ value: V) {
        guard state[keyPath: key] != value else { return }
        state[keyPath: key] = value
        if key == \OverlayState.active {
            if !state.active {
                for window in [panel, otherPanel] where window.isVisible { window.alphaValue = 0 }
            }
            AppLog.app.notice("Overlay \(self.state.active ? "visible" : "hidden (alpha 0)", privacy: .public)")
        }
    }

    private func resetEdges() {
        lastGoalState = nil
        state.temporaryPin = nil
        lastLaneEvent = nil
        lastNextID = nil; lastSpikeID = nil; lastJunglerKey = nil
        alertTasks.values.forEach { $0.cancel() }
        alertTasks = [:]; alertTimers = [:]
        collapseTask?.cancel(); collapseTask = nil
        set(\.active, false)
        collapse()
    }

    static func alertKey(_ j: JunglerStatus) -> String? {
        switch j.state {
        case .dead: "\(j.champion) dead"
        case .seen(let place, .justNow): "\(j.champion) \(place)"
        case .seen, .marked, .noReport: nil
        }
    }

    /// Update the layout, window order and content together, including while cards stay pinned.
    private func refreshActive() {
        guard shown, !frozen else { return }
        defer {
            let cards = state.visibleCards
            let populated = [(panel, state.rails.main), (otherPanel, state.rails.opposite)].filter { !$0.1.cards.isEmpty }
            let visible = populated.filter { window, _ in
                window.isVisible && window.isOnActiveSpace && !window.frame.isEmpty && window.alphaValue > 0 &&
                    (targetDisplay == nil || window.screen.flatMap(GameScreen.displayID) == targetDisplay)
            }
            let display = visible.first?.0.screen.flatMap { NSScreen.screens.firstIndex(of: $0) }
            let edges = visible.map { pair in
                switch pair.1.anchor {
                case .leftUpper: "Left"
                case .topCenter: "Center"
                case .rightUpper, .rightMiddle: "Right"
                }
            }
            var suffix = state.active ? display.map { " · Display " + String($0 + 1) } ?? "" : ""
            if state.active && !edges.isEmpty { suffix += " · " + edges.joined(separator: " + ") }
            if state.active && visible.count < populated.count { suffix += " · Panel unavailable" }
            if state.active {
                if let stack = populated.first?.1 { suffix += String(format: " · %.2f×", Double(stack.scale)) }
                suffix += orderNote
            }
            if state.active && visible.contains(where: { !$0.0.occlusionState.contains(.visible) }) {
                suffix += " · macOS reports a covered panel"
            }
            let custom = preview == .off ? controls.hitSurface : nil
            let placed = Set(visible.flatMap { $0.1.cards }).union(custom?.1 ?? [])
            var covered = Set(visible.filter { !$0.0.occlusionState.contains(.visible) }.flatMap { $0.1.cards })
            if let custom, !custom.0.occlusionState.contains(.visible) { covered.formUnion(custom.1) }
            let requested = Set(OverlayModule.allCases.filter {
                state.moment.includes($0, preset: state.preset, pins: state.momentPins, custom: state.choices)
            })
            let mounted = Set(populated.flatMap { $0.1.cards }).union(layoutDetached)
            let aram = preview != .off ? previewARAM : coordinator.snapshot?.isHowlingAbyss == true
            model.overlayDiagnostics.recordCards(CardDiagnostics(
                moment: state.moment, preview: preview != .off, aram: aram,
                jungleEnabled: coordinator.settings.showJunglerLine, requested: requested,
                available: state.availableCards, selected: Set(cards),
                mounted: layoutReady ? mounted : Set(cards), shown: layoutReady ? placed : [],
                covered: covered, detached: layoutDetached))
            model.overlayDiagnostics.record(.game, OverlayDiagnostics.game(
                moment: state.moment, preset: state.preset, cards: placed.isEmpty ? cards : cards.filter { placed.contains($0) }, active: state.active,
                onScreen: layoutReady && !placed.isEmpty, preview: preview != .off, tabEnabled: coordinator.settings.showWhileHoldingTab) + suffix)
        }
        let game = coordinator.snapshot
        let moment = preview != .off ? previewMoment : OverlayMoment.resolve(
            tab: tabHeld, dead: game?.localPlayerDead == true,
            time: game?.gameData?.gameTime ?? 0,
            starting: coordinator.settings.isPinned(.nextBuy) &&
                coordinator.suggestion?.reasons.contains("starting item") == true, shop: tab.shopOpen)
        let shop = preview == .off && tab.shopOpen
        let raise = OverlayVisibility.raisePanels(active: state.active, from: state.moment, to: moment,
                                                  shopChanged: shop != previousShop)
        previousShop = shop
        let settings = coordinator.settings
        set(\.moment, moment)
        set(\.preset, settings.overlayPreset)
        let aram = preview != .off ? previewARAM : game?.isHowlingAbyss == true
        set(\.order, aram ? settings.aramOrder : settings.riftOrder)
        let full = preview != .off ? !alertsDemo : moment != .alive
        let gold = (moment == .tab || moment == .dead) && full
        let pinned = settings.persistentCards
        if let card = state.temporaryPin, !settings.clickToPin || !state.available(card) { state.temporaryPin = nil }
        // Decide from the new choices, even when removing the final card.
        set(\.pinned, pinned)
        set(\.choices, settings.cardMoments)
        set(\.opacity, settings.panelOpacity)
        if full || !alertTimers.isEmpty || !state.visibleCards.isEmpty {
            collapseTask?.cancel(); collapseTask = nil
            var transaction = Transaction()
            transaction.disablesAnimations = raise
            withTransaction(transaction) {
                set(\.full, full)
                set(\.showGold, gold)
                set(\.alerts, alertTimers)
                applyLayout(raise: raise)
            }
            set(\.active, true)
        } else if state.active {
            set(\.active, false)
            collapseTask?.cancel()
            collapseTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled, let self, !self.state.active else { return }
                self.collapse()
            }
        }
    }

    /// empties the stack without animation (the panel is already invisible).
    private func collapse() {
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) {
            set(\.full, false); set(\.showGold, false); set(\.alerts, [:])
            set(\.pinned, [])
            set(\.rails, OverlayRails())
        }
    }

    /// shows one alert row for `seconds` (restarting its countdown if it is already up).
    private func alert(_ kind: OverlayAlert, seconds: Double) {
        alertToken += 1
        let token = alertToken
        alertTimers[kind] = AlertTimer(token: token, start: .now, duration: seconds)
        alertTasks[kind]?.cancel()
        alertTasks[kind] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self, self.alertTimers[kind]?.token == token else { return }
            self.alertTimers[kind] = nil
            self.alertTasks[kind] = nil
            self.refreshActive()
        }
        refreshActive()
    }

    /// `--overlay-preview alerts`: spike, then a jungler sighting 1.5 s later (stacking below), then a next buy,
    /// then quiet, on a loop.
    private func runAlertsDemo() {
        previewTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.alert(.spike, seconds: 4)
                try? await Task.sleep(for: .seconds(1.5))
                self?.alert(.jungler, seconds: 4)
                try? await Task.sleep(for: .seconds(1.5))
                self?.alert(.nextBuy, seconds: 4)
                try? await Task.sleep(for: .seconds(7))
            }
        }
    }

    private func show(reason: String) {
        guard !shown else { return }
        shown = true
        if preview == .off && tab.gameFrontmost { displayChanged() }
        AppLog.app.notice("Overlay shown (\(reason, privacy: .public))")
    }

    private func hide() {
        guard shown else { return }
        shown = false
        recheck?.cancel()
        targetDisplay = nil
        panel.orderOut(nil)
        otherPanel.orderOut(nil)
        AppLog.app.notice("Overlay hidden")
    }

    /// sized for a 900 pt tall screen; taller "more space" modes and big displays scale up, so the hud keeps the
    /// same share of the screen as league's own.
    /// Command-line screenshots use the primary screen. Settings previews respect the selected display.
    private func targetArea() -> GameScreen.Area? {
        let settings = coordinator.settings
        if preview == .persistent { return NSScreen.screens.first.map { GameScreen.area(of: $0) } }
        if preview == .timed, let id = UInt32(settings.gameDisplay),
           NSScreen.screens.contains(where: { GameScreen.displayID($0) == id }) {
            return GameScreen.area(of: id)
        }
        return GameScreen.current(preferred: settings.gameDisplay, companion: settings.companionDisplay)
    }

    static func screenFactor(_ area: GameScreen.Area?) -> CGFloat {
        guard let height = area?.frame.height else { return 1 }
        return min(max(height / 900, 1), 3)
    }

    static func alignment(_ corner: OverlayAnchor) -> Alignment {
        switch corner {
        case .rightUpper: .topTrailing
        case .rightMiddle: .topTrailing
        case .leftUpper: .topLeading
        case .topCenter: .top
        }
    }

    private func content(from p: OverlayPreview) -> OverlayContent {
        let dd = model.dataDragon
        let v = p.itemCatalog.version
        var content = OverlayContent(
            goal: p.goalProgress,
            suggestion: p.suggestion,
            nextIconURL: p.suggestion.map { dd.itemIconURL(id: $0.next.id, version: v) },
            thenIconURL: p.suggestion?.then.map { dd.itemIconURL(id: $0.id, version: v) },
            adShare: p.threat.adShare,
            spike: p.spikeAlert,
            jungler: p.jungler,
            goldLead: GoldLead(team: 1240, lane: 350, roles: [
                .init(role: .top, diff: -420, isMe: false), .init(role: .jungle, diff: 610, isMe: false),
                .init(role: .mid, diff: 350, isMe: true), .init(role: .adc, diff: 80, isMe: false),
                .init(role: .support, diff: 620, isMe: false)]))
        content.language = coordinator.uiLanguage
        if !previewARAM && coordinator.settings.coachEnabled {
            content.report = RoleAnalysis(p.snapshot,lead:content.goldLead,language:coordinator.uiLanguage)?.summary
        }
        content.insights = MatchInsights(p.snapshot, previewDeath: previewMoment == .dead)
        content.spells = p.spells
        if !previewARAM {
            content.pace = p.pace
            content.tip = p.tip
        }
        if !previewARAM {
            content.guide = LaneGuide(stance: "Play balanced", reason: "Check the wave before trading",
                                      wards: ["Bot river brush after a safe push", "Next · bot tri-brush"],
                                      notes: [], caution: false)
        }
        Self.applyDebugVariant(to: &content)
        if previewARAM { Self.applyAramPreview(to: &content) }
        else { content.timers = [.init(label: "Blue pickup", seconds: 32, pickup: true),
                                 .init(label: "Dragon", seconds: 148, pickup: false)] }
        if let suggestion = p.suggestion {
            let parts = ShoppingPlan.components(target: suggestion.next.id, catalog: p.itemCatalog,
                                                       inventory: p.snapshot.me?.items.map(\.itemID) ?? [])
            let now = ShoppingPlan.affordable(parts, gold: content.insights?.gold ?? 0)
            content.shopping = now.isEmpty ? parts.prefix(3).map { $0.name + " · " + String($0.cost) }
                : ["Buy now: " + now.map(\.name).joined(separator: " + ") + " = " + String(now.reduce(0) { $0 + $1.cost }) + "g"]
            content.source = "Sample · " + v
        }
        return content
    }

    /// hidden screenshot flag `--overlay-preview aram`: the howling abyss look (no goal or jungler line, sample augments).
    private static var aramDemo: Bool {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "--overlay-preview"), i + 1 < args.count else { return false }
        return args[i + 1] == "aram"
    }

    private static func applyAramPreview(to content: inout OverlayContent) {
        content.goal = nil
        content.jungler = nil
        content.goldLead = GoldLead(team: -860, lane: nil, roles: [])
        content.augments = [
            AramAugment(id: 1335, name: "Goldrend", tier: 3, performance: 82.8),
            AramAugment(id: 1315, name: "Swift and Safe", tier: 3, performance: 80.4),
            AramAugment(id: 1389, name: "Hand of Baron", tier: 4, performance: 84.5),
            AramAugment(id: 1402, name: "Stats on Stats on Stats!", tier: 4, performance: 83.5),
            AramAugment(id: 1061, name: "Ok Boomerang", tier: 4, performance: 81.8),
        ]
    }

    /// hidden screenshot flag `--overlay-variant <name>`: forces one hud state so every look can be checked.
    /// names: `dead` (jungler respawn), `ontrack`, `done`, `failed`, `pending`, `longtitle`.
    private static func applyDebugVariant(to content: inout OverlayContent) {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "--overlay-variant"), i + 1 < args.count else { return }
        func goal(_ preset: GoalPreset, _ target: Double, _ state: GoalState, _ label: String) -> GoalProgress {
            GoalProgress(goal: Goal(preset: preset, target: target), current: 0, state: state, label: label)
        }
        switch args[i + 1] {
        case "dead":
            if let j = content.jungler { content.jungler = JunglerStatus(champion: j.champion, state: .dead(seconds: 25)) }
        case "ontrack": content.goal = goal(.deathsBefore14, 2, .onTrack, "0 / 2 deaths")
        case "done": content.goal = goal(.csAt10, 70, .achieved, "74 / 70 CS")
        case "failed": content.goal = goal(.deathsBefore14, 2, .failed, "3 / 2 deaths")
        case "pending": content.goal = goal(.goldAt15, 5500, .pending, "3,120 / 5,500 gold")
        case "longtitle": content.goal = goal(.csPerMinAt20, 7, .onTrack, "5.2 / 7.0 CS/min")
        default: break
        }
    }
}

/// borderless, non-activating, click-through hud panel above the game.
private final class OverlayPanel: GamePanel {
    init(state: OverlayState, opposite: Bool) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 300, height: 400),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        configureGamePanel()
        let host = NSHostingView(rootView: OverlayView(state: state, opposite: opposite))
        host.sizingOptions = []
        host.safeAreaRegions = []
        // a plain container as the content view, the hosting view resized by autoresizing: as the content view
        // itself, nshostingview feeds its size back into the window's content-size limits during the constraint
        // pass, which can loop until appkit throws (seen in release builds when the overlay first appears).
        let container = NSView(frame: contentRect(forFrameRect: frame))
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        contentView = container
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

#if DEBUG
extension OverlayController {
    /// Exercise consecutive edits on one live HUD state. Separate static
    /// screenshots cannot catch stale lane pins after switching views.
    private func checkCardChanges(_ sample: OverlayPreview) throws {
        let hud = OverlayState()
        hud.content = content(from: sample)
        hud.content.spike = nil
        hud.content.jungler = JunglerStatus(champion: "Vi", state: .noReport)
        var settings = AppSettings()
        func check(_ moment: OverlayMoment, _ expected: Set<OverlayModule>) throws {
            hud.moment = moment
            hud.pinned = settings.persistentCards
            hud.choices = settings.cardMoments
            guard Set(hud.visibleCards) == expected else {
                print("Unexpected HUD selection", moment, hud.visibleCards)
                throw CocoaError(.fileReadCorruptFile)
            }
        }
        try check(.alive, [.nextBuy, .jungler])
        settings.select(.vision, for: .alive, enabled: true)
        try check(.alive, [.nextBuy, .jungler, .vision])
        settings.select(.nextBuy, for: .alive, enabled: false)
        try check(.alive, [.jungler, .vision])
        try check(.shop, [.shopping, .nextBuy])
        try check(.alive, [.jungler, .vision])
        settings.select(.nextBuy, for: .alive, enabled: true)
        try check(.alive, [.nextBuy, .jungler, .vision])
        settings.select(.vision, for: .alive, enabled: false)
        settings.select(.jungler, for: .alive, enabled: false)
        settings.select(.nextBuy, for: .alive, enabled: false)
        try check(.alive, [])
    }

    /// Render production views using bundled fixtures only. No live client or screen capture.
    func renderChecks(at directory: URL) async throws {
        guard model.isDemo, let sample = await PreviewData.overlay() else { throw CocoaError(.fileReadCorruptFile) }
        try checkCardChanges(sample)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for size in [CGSize(width:1440,height:900), CGSize(width:1920,height:1080),
                     CGSize(width:1512,height:982), CGSize(width:2560,height:1440), CGSize(width:3440,height:1440)] {
            for color in [ColorScheme.light,.dark] {
                let capture = HUDCapture(directory: directory, size: size, color: color)
                for moment in [OverlayMoment.alive,.shop,.dead,.tab] {
                    previewMoment = moment
                    let hud = OverlayState()
                    hud.content = content(from: sample)
                    hud.content.spike = nil
                    hud.content.pickupDuration = 240
                    hud.moment = moment
                    hud.full = moment != .alive
                    hud.active = true
                    hud.pinned = OverlayModule.recommended
                    // Compare the default HUD with an extra lane card across all views.
                    if color == .light {
                        var settings = AppSettings()
                        settings.select(.vision, for: .alive, enabled: true)
                        hud.pinned = settings.persistentCards
                        hud.choices = settings.cardMoments
                    }
                    if moment == .alive, color == .light {
                        hud.content.jungler = JunglerStatus(champion: sample.jungler?.champion ?? "Vi", state: .noReport)
                    }
                    hud.rails = OverlayRails(cards: hud.visibleCards,
                        placements: moment == .dead ? ["shopping": .main, "timers": .opposite] : [:],
                        anchor: .rightUpper, visible: CGRect(origin:.zero,size:size),
                        requestedScale: max(1,size.height/900), width: LeagueTheme.moduleWidth,
                        padding: OverlayLayout.shadowPadding, scoreboard: moment == .tab, timer: false,
                        heights: hud.cardHeights, reference: hud.layoutReference, readable: true)
                    let placed = Set(hud.rails.main.cards + hud.rails.opposite.cards)
                    guard !placed.isEmpty,
                          moment != .alive || (placed.contains(.jungler) && placed.contains(.nextBuy)
                                               && placed.contains(.vision) == (color == .light)),
                          moment != .shop || placed == [.shopping, .nextBuy] else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    try capture.write(moment == .alive ? "lane" : moment.rawValue) {
                        ZStack {
                            ForEach([false,true], id:\.self) { opposite in
                                let frame = (opposite ? hud.rails.opposite : hud.rails.main).frame
                                if !frame.isEmpty {
                                    OverlayView(state: hud, opposite: opposite)
                                        .frame(width:frame.width,height:frame.height)
                                        .position(x:frame.midX,y:size.height-frame.midY)
                                }
                            }
                        }.frame(width:size.width,height:size.height)
                    }
                }
                try capture.write("quick") {
                    HStack(spacing: 18) {
                        InGameSettings(model: model, initialPage: 2, action: { _ in })
                            .frame(width: 342, height: 426).background(LeagueTheme.navyDeep)
                        InGameSettings(model: model, action: { _ in })
                            .frame(width: 342, height: 426).background(LeagueTheme.navyDeep)
                    }.padding(18).frame(maxWidth: .infinity, alignment: .trailing)
                }
                try renderTFTChecks(capture)
            }
        }
    }
}

@MainActor
struct HUDCapture {
    let directory: URL
    let size: CGSize
    let color: ColorScheme

    func write<Content: View>(_ name: String, @ViewBuilder _ content: () -> Content) throws {
        let view = content().frame(width:size.width,height:size.height)
            .background(color == .dark ? Color(white:0.14) : Color(white:0.87))
            .environment(\.colorScheme,color)
        let image: CGImage?
        if name == "quick" {
            // AppKit controls need a real hosting view. Draw only our own offscreen view.
            let host = NSHostingView(rootView:view)
            let bounds = CGRect(origin:.zero,size:size)
            let window = NSWindow(contentRect:bounds,styleMask:.borderless,backing:.buffered,defer:false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named:color == .dark ? .darkAqua : .aqua)
            window.contentView = host
            host.frame = bounds
            host.layoutSubtreeIfNeeded()
            guard let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(size.width),
                    pixelsHigh:Int(size.height),bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,
                    isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0) else {
                throw CocoaError(.fileWriteUnknown)
            }
            bitmap.size = size
            host.cacheDisplay(in:bounds,to:bitmap)
            image = bitmap.cgImage
        } else {
            let renderer = ImageRenderer(content:view)
            renderer.scale = 1
            image = renderer.cgImage
        }
        guard let image, image.width == Int(size.width), image.height == Int(size.height),
              let data = NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let suffix = "\(Int(size.width))x\(Int(size.height))-" + (color == .dark ? "dark" : "light")
        try data.write(to: directory.appendingPathComponent(name + "-" + suffix + ".png"))
    }
}
#endif
