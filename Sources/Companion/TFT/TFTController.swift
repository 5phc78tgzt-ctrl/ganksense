import AppKit
import CompanionCore
import SwiftUI

/// Shared by the regular window, the optional second display and the overlay. Only the public set tables are cached.
@MainActor @Observable
final class TFTReference {
    let book: TFTBook
    var locked = false
    var preferencesLoaded = false
    var standalone = TFTState()
    var standaloneVerified = false
    @ObservationIgnored private var lastRefresh = Date.distantPast
    @ObservationIgnored private var lastDecks = Date.distantPast
    @ObservationIgnored private var lastArt = Date.distantPast
    @ObservationIgnored private var requestedPatch = ""
    // Run after settings load or when opening TFT. Network opt-outs are independent.
    func prepare(_ model:AppModel, force:Bool = false) {
        guard preferencesLoaded, !model.isDemo, !locked else { return }
        let s = model.coordinator.settings
        let patch = model.coordinator.itemCatalog?.version ?? ""
        let changed = !patch.isEmpty && patch != requestedPatch
        if let catalog, s.artEnabled, !artwork.loading, (!artwork.attempted || -lastArt.timeIntervalSinceNow > 1800) {
            artwork.load(catalog)
            lastArt = .now
        }
        guard s.autoTFT else { return }
        let due = -lastRefresh.timeIntervalSinceNow > (refreshFailed ? 120 : 21600)
        if (force || changed || due), !refreshing {
            requestedPatch = patch
            lastRefresh = .now
            refresh()
        }
        if s.useOPGG, !book.loading, book.selected == nil, catalog?.itemNames != nil,
           force || changed || -lastDecks.timeIntervalSinceNow > (book.decks.isEmpty ? 90 : 3600) {
            let refreshMeta = changed || !book.decks.isEmpty || force
            lastDecks = .now
            book.fetch(model,refresh:refreshMeta)
        }
    }
    var hasPin: Bool { book.selected != nil || (!pin.isEmpty && pinSource != .plan) }
    var plan = TFTPlan()
    let artwork = TFTArtwork()
    // Slot numbers follow the entries in the Board field. Replacing a name keeps its location.
    var formation = Array(0..<28)

    private(set) var pin = ""
    enum PinSource { case library, plan, catalog }
    private(set) var pinSource = PinSource.library
    private var data: TFTCatalogCache
    var catalog: TFTCatalog? { data.catalog }
    var refreshed: Date? { data.fetched }
    var cached: Bool { data.restored }
    var cacheFailed: Bool { data.saveFailed }

    init(cacheDirectory: URL? = nil) {
        book = TFTBook(directory: cacheDirectory)
        data = TFTCatalogCache(directory: cacheDirectory)
    }

    func forgetDownloads() {
        stop()
        if pinSource != .library { clear() }
        book.reset()
        data.reset()
        refreshFailed = false
    }

    private(set) var refreshing = false
    private(set) var refreshFailed = false
    private(set) var daily = false
    @ObservationIgnored private var request: Task<Void, Never>?
    @ObservationIgnored private var timer: Task<Void, Never>?

    /// One public static catalog request. No board, player or opponent information is sent.
    func refresh() {
        guard !refreshing, !locked else { return }
        refreshing = true
        refreshFailed = false
        request = Task { [weak self] in
            let result = try? await TFTCatalog.fetch()
            guard let self, !Task.isCancelled else { return }
            guard !self.locked else { self.refreshing = false; self.request = nil; return }
            let previous = self.catalog
            self.refreshFailed = !self.data.update(result)
            if self.catalog != previous {
                self.book.reset()
                self.lastDecks = .distantPast
                self.artwork.clear()
                if self.pinSource != .library { self.clear() }
            }
            self.refreshing = false
            self.request = nil
        }
    }

    func setDaily(_ enabled: Bool) {
        timer?.cancel()
        timer = nil
        daily = enabled
        guard enabled else { return }
        refresh()
        timer = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(86_400)) } catch { return }
                guard let self else { return }
                self.refresh()
            }
        }
    }

    func stop() {
        book.stop()
        setDaily(false)
        artwork.clear()
        request?.cancel()
        request = nil
        refreshing = false
    }

    func setPin(_ text: String, source: PinSource = .library) {
        guard let value = TFTReferenceNote.pinText(text) else { return }
        book.select(nil)
        pin = value
        pinSource = source
    }

    func resetPlan() {
        plan = TFTPlan()
        formation = Array(0..<28)
        if pinSource == .plan { clear() }
    }

    var enabled = false
    var rightEdge = true
    func clear() {
        enabled = false
        book.select(nil)
        pin = ""
        pinSource = .library
    }
}

@MainActor
final class TFTController {
    private let model: AppModel
    private let panel = TFTPinPanel()
    private var window: NSWindow?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var active = false
    private var previewTask: Task<Void, Never>?
    private var previewPanel: TFTPinPanel?
    private var maintenance:Task<Void,Never>?
    private var lastLobby = false
    private var standalonePID:pid_t?
    private func readStandalone() async {
        let ref = model.tftReference
        guard !model.isDemo, model.coordinator.settings.autoTFT, !model.coordinator.tft.active,
              let app = NSWorkspace.shared.runningApplications.first(where:{
                  !$0.isTerminated && LeagueProcess.identify(bundleID:$0.bundleIdentifier,
                                executable:$0.executableURL?.lastPathComponent) == .tft
              }) else {
            if ref.standalone.active { ref.standalone = TFTState() }
            if ref.standaloneVerified { ref.standaloneVerified = false }
            standalonePID = nil
            return
        }
        let pid = app.processIdentifier
        let previous = standalonePID == pid ? ref.standalone : TFTState()
        standalonePID = pid
        let state = await LCUCredentials.standaloneState(pid:pid,previous:previous)
        guard active, !Task.isCancelled, !app.isTerminated, model.coordinator.settings.autoTFT,
              !model.coordinator.tft.active else { return }
        if ref.standaloneVerified != (state != nil) { ref.standaloneVerified = state != nil }
        let value = state ?? TFTState()
        if ref.standalone != value { ref.standalone = value }
    }
    private var pagingTask: Task<Void,Never>?
    private var positionTask: Task<Void, Never>?

    init(model: AppModel) {
        self.model = model
    }

    func start() {
        guard !active else { return }
        active = true
        maintenance = Task { [weak self] in
            await self?.model.coordinator.waitForSettings()
            guard !Task.isCancelled else { return }
            self?.model.tftReference.preferencesLoaded = true
            while !Task.isCancelled {
                guard let self, self.active else { return }
                await self.readStandalone()
                if self.model.coordinator.phase != .inGame {
                    self.model.tftReference.prepare(self.model)
                }
                do { try await Task.sleep(for:.seconds(5)) } catch { return }
            }
        }
        model.previewTFTPin = { [weak self] in self?.showSample() }
        let host = NSHostingView(rootView: TFTGamePin(model:model))
        host.sizingOptions = []
        host.safeAreaRegions = []
        // Keep the host out of the window's content-size constraint feedback loop.
        let container = NSView(frame: panel.contentRect(forFrameRect: panel.frame))
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        panel.contentView = container
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.didLaunchApplicationNotification)
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.didActivateApplicationNotification)
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.didTerminateApplicationNotification)
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.activeSpaceDidChangeNotification)
        observe(.default, NSApplication.didChangeScreenParametersNotification)
        track()
    }

    private func showSample() {
        guard active, model.canPreviewOverlays,
              let area = NSScreen.main?.visibleFrame else { return }
        endSample()
        let example = TFTReference()
        example.setPin("Preview · Infinity Edge\nB.F. Sword + Sparring Gloves")
        let sample = TFTPinPanel()
        sample.contentView = NSHostingView(rootView: TFTPinCard(reference: example))
        sample.setFrame(pinFrame(area), display: true)
        sample.orderFrontRegardless()
        previewPanel = sample
        model.overlayDiagnostics.record(.tft, "Preview · Sample recipe")
        previewTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
            self?.endSample()
            self?.refresh()
        }
    }

    private func endSample() {
        previewTask?.cancel()
        previewTask = nil
        previewPanel?.orderOut(nil)
        previewPanel = nil
    }

    private func pinFrame(_ area: NSRect) -> NSRect {
        let book = model.tftReference.book
        let comp = book.selected != nil && previewPanel == nil
        let size = comp ? NSSize(width:260,height:book.page == 0 ? 56 : min(410,area.height * 0.58))
                        : NSSize(width:254,height:156)
        let offset = comp ? min(160,area.width * 0.11) : 18
        let x = model.tftReference.rightEdge ? area.maxX - size.width - offset : area.minX + offset
        return NSRect(x: x, y: area.midY - size.height / 2, width: size.width, height: size.height)
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        observers.append((center, token))
    }

    func stop() {
        maintenance?.cancel()
        maintenance = nil
        stopPaging()
        active = false
        model.previewTFTPin = nil
        endSample()
        model.tftReference.stop()
        positionTask?.cancel()
        positionTask = nil
        panel.orderOut(nil)
        for (center, token) in observers { center.removeObserver(token) }
        observers.removeAll()
    }

    private func stopPaging() {
        pagingTask?.cancel()
        pagingTask = nil
    }

    private func watchPages() {
        guard model.tftReference.book.selected != nil else { stopPaging(); return }
        guard pagingTask == nil else { return }
        pagingTask = Task { [weak self] in
            var previous = false
            while !Task.isCancelled {
                do { try await Task.sleep(for:.milliseconds(45)) } catch { return }
                guard let self, self.panel.isVisible, let app = NSWorkspace.shared.frontmostApplication,
                      self.model.tftSession.showReference(frontmostID:app.bundleIdentifier,
                                                             enabled:self.model.tftReference.enabled,hasPin:true)
                else { self?.pagingTask = nil; return }
                let code = self.model.coordinator.settings.shortcutKeys["TFT page"] ?? 17
                let mods = CGEventSource.flagsState(.combinedSessionState)
                let down = mods.intersection([.maskCommand,.maskAlternate,.maskControl,.maskShift]) == self.model.coordinator.settings.modifier(for:"TFT page").flags
                    && (CGEventSource.keyState(.combinedSessionState,key:CGKeyCode(code))
                        || CGEventSource.keyState(.hidSystemState,key:CGKeyCode(code)))
                if down && !previous {
                    let book = self.model.tftReference.book
                    book.page = (book.page + 1) % 5
                    self.refresh()
                }
                previous = down
            }
        }
    }

    private func track() {
        guard active else { return }
        withObservationTracking {
            _ = model.coordinator.tft
            _ = model.tftReference.standalone
            _ = model.tftReference.preferencesLoaded
            _ = model.tftReference.standaloneVerified
            _ = model.tftReference.refreshing
            _ = model.coordinator.settings.autoTFT
            _ = model.coordinator.settings.artEnabled
            _ = model.coordinator.phase
            _ = model.tftReference.enabled
            _ = model.tftReference.book.selected
            _ = model.coordinator.settings.useOPGG
            _ = model.tftReference.pin
            _ = model.tftReference.rightEdge
        } onChange: { [weak self] in
            Task { @MainActor in self?.track() }
        }
        refresh()
    }

    private func refresh() {
        let reference = model.tftReference
        let state = model.tftSession
        let standalone = NSWorkspace.shared.runningApplications.contains {
            LeagueProcess.identify(bundleID:$0.bundleIdentifier,executable:$0.executableURL?.lastPathComponent) == .tft
        }
        let locked = [.gameStart,.inProgress,.reconnect].contains(state.phase) || (standalone && !reference.standaloneVerified && !model.coordinator.tft.active)
        if reference.locked != locked {
            reference.locked = locked
            if locked { reference.book.stop() }
        }
        if !model.coordinator.settings.useOPGG { reference.book.stop() }
        if !model.coordinator.settings.artEnabled, reference.artwork.attempted || reference.artwork.loading { reference.artwork.clear() }
        reference.book.observe(state,catalog:reference.catalog)
        let lobby = state.phase == .lobby
        if lobby && !lastLobby && !model.isDemo && reference.preferencesLoaded && model.coordinator.settings.autoTFT {
            reference.prepare(model)
            if model.coordinator.settings.companionDisplay.isEmpty && window?.isVisible != true { show(activate:false) }
        }
        lastLobby = lobby && reference.preferencesLoaded
        if !reference.refreshing, !locked, reference.refreshed != nil, !model.isDemo {
            reference.prepare(model)
        }
        if previewPanel != nil {
            if model.canPreviewOverlays { return }
            endSample()
        }
        guard active, let app = NSWorkspace.shared.frontmostApplication, !app.isTerminated,
              model.tftSession.showReference(frontmostID: app.bundleIdentifier,
                                                   enabled: reference.enabled, hasPin: reference.hasPin)
        else {
            stopPaging()
            positionTask?.cancel()
            positionTask = nil
            panel.orderOut(nil)
            let reason = !reference.hasPin ? "Choose a comp, recipe or note to pin" :
                (!reference.enabled ? "Show pin in TFT is off" : "Waiting for a foreground TFT game")
            model.overlayDiagnostics.record(.tft, reason)
            return
        }
        // While a pin is armed in the foreground game, follow moves and delayed window creation.
        if positionTask == nil {
            positionTask = Task { [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                    guard let self else { return }
                    self.refresh()
                }
            }
        }
        let settings = model.coordinator.settings
        guard let display = GameScreen.gameDisplay(preferred: settings.gameDisplay, companion: settings.companionDisplay,
                                                    processID: app.processIdentifier, requireWindow: true) else {
            panel.orderOut(nil)
            model.overlayDiagnostics.record(.tft, "Hidden · TFT window unavailable")
            return
        }
        let frame = pinFrame(GameScreen.area(of: display).visible)
        // A visible panel can be behind a full-screen game. While the
        // foreground guard holds, refresh the pin on the existing one-second
        // position check, including after a display or Space change.
        if panel.isVisible && (!panel.isOnActiveSpace || !panel.frame.intersects(frame)) {
            panel.orderOut(nil)
        }
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        let level = min(Int(CGShieldingWindowLevel()) + 1, Int(CGWindowLevelForKey(.maximumWindow)))
        if panel.level.rawValue != level { panel.level = NSWindow.Level(rawValue: level) }
        panel.orderFrontRegardless()
        watchPages()
        model.overlayDiagnostics.record(.tft, "Shown in a foreground TFT game")
    }

    func show(activate: Bool = true) {
        model.tftReference.prepare(model)
        let window = self.window ?? {
            let model = self.model
            let view = TFTWorkspace(model: model)
            let w = NSWindow(contentViewController: NSHostingController(rootView: view))
            w.title = "Teamfight Tactics"
            w.styleMask = [.closable, .titled, .resizable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.contentMinSize = NSSize(width: 620, height: 460)
            let height = min(780, (NSScreen.main?.visibleFrame.height ?? 840) - 60)
            let width = min(860, (NSScreen.main?.visibleFrame.width ?? 920) - 48)
            w.setContentSize(NSSize(width: max(620, width), height: max(460, height)))
            w.center()
            self.window = w
            return w
        }()
        if activate {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
        } else { window.orderFrontRegardless() }
    }
}

private final class TFTPinPanel: GamePanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 254, height: 156),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        configureGamePanel()
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private struct TFTGamePin: View {
    let model: AppModel
    var body: some View {
        TFTPinCard(reference:model.tftReference).environment(\.locale,model.uiLocale)
    }
}

private struct TFTPinCard: View {
    let reference: TFTReference

    var body: some View {
        if let deck = reference.book.selected {
            TFTCompactDeck(deck:deck,book:reference.book).environment(\.tftArtwork,reference.artwork)
        } else {
            note
        }
    }

    private var note: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                if let item = TFTItemArt.item(in: reference.pin, catalog: reference.catalog) {
                    TFTItemIcon(name: item, size: 22).environment(\.tftArtwork, reference.artwork)
                }
                Label(reference.pinSource != .library ? "TFT   •   SNAPSHOT" : "TFT   •   PINNED", systemImage: "pin.fill")
                    .font(.caption.bold()).tracking(1).foregroundStyle(Color.mint)
            }
            Text(verbatim: reference.pin)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(6)
                .minimumScaleFactor(0.82)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(width: 254, alignment: .leading)
        .background(Color(red: 0.045, green: 0.096, blue: 0.14).opacity(0.95),
                    in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.mint.opacity(0.45)))
    }
}

struct TFTWorkspace: View {
    let model: AppModel
    private var state: TFTState { model.tftSession }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                content.frame(maxWidth: .infinity, minHeight: max(660, proxy.size.height))
                    .environment(\.locale,model.uiLocale)
            }
        }
    }

    @ViewBuilder private var content: some View {
        @Bindable var reference = model.tftReference
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Teamfight Tactics",systemImage:"square.grid.3x3").font(.headline)
                Spacer()
                Toggle("Show pin in TFT",isOn:$reference.enabled).disabled(!reference.hasPin)
                Picker("Edge",selection:$reference.rightEdge) {
                    Text("Left").tag(false)
                    Text("Right").tag(true)
                }.pickerStyle(.segmented).frame(width:175)
                Button("Clear") { reference.clear() }.disabled(!reference.hasPin || reference.locked)
            }.padding(.horizontal,16)
            if let deck = reference.book.selected {
                let key = model.coordinator.settings.shortcutKeys["TFT page"] ?? 17
                let name = HUDKeys.keys.first { $0.code == key }?.name ?? "?"
                HStack {
                    Text(verbatim:deck.name + " · " + model.coordinator.settings.modifier(for:"TFT page").rawValue + name)
                    Text("Board → Items → Plan → Formation → Collapse")
                }
                    .font(.callout)
            } else if reference.hasPin { Text(reference.pin).lineLimit(2) }
            TabView {
                TFTCompsView(model:model).tabItem { Text("Comps") }
                VStack {
                    if !reference.locked, model.coordinator.settings.useOPGG, let catalog = reference.catalog, catalog.itemNames != nil {
                        Menu("Find OP.GG item holders") {
                            ForEach(catalog.items) { item in
                                Button(item.name) { reference.book.fetch(model,item:item.id) }
                            }
                        }
                        Text(reference.book.carriers.joined(separator:" · ")).font(.callout)
                    }
                    TFTLibraryView(currentPin:reference.pin) { text in reference.setPin(text) }
                }.tabItem { Text("Items") }
                TFTCatalogView(reference:reference).disabled(reference.locked).tabItem { Text("Set data") }
                TFTResultsView(book:reference.book,catalog:reference.catalog).tabItem { Text("Results") }
                Group {
                    if reference.locked {
                        ContentUnavailableView("Practice is paused",systemImage:"pause.circle",
                            description:Text("Practice is available before a match or after closing an unconfirmed TFT client."))
                    } else { TFTPlannerView(reference:reference) }
                }.tabItem { Text("Practice") }
            }
            .environment(\.tftArtwork, reference.artwork)
        }
        .padding(.vertical, 12)
        .frame(minWidth: 590, minHeight: 640)
    }
}

struct TFTMenuButton: View {
    let model: AppModel
    var body: some View {
        Button { model.openTFT?() } label: {
            HStack(spacing: 9) {
                Image(systemName: "square.grid.3x3")
                Text("Teamfight Tactics").fontWeight(.medium)
                Spacer()
                if model.tftReference.enabled { Image(systemName: "pin.fill") }
                Image(systemName: "chevron.right").font(.caption)
            }
            .padding(.horizontal, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popoverRow()
        .help("TFT planner, set data, recipes, pins and the last confirmed finish")
    }
}
