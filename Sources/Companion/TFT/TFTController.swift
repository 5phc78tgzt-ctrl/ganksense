import AppKit
import CompanionCore
import SwiftUI

/// Shared by the regular window, the optional second display and the overlay. Only the public set tables are cached.
@MainActor @Observable
final class TFTReference {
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
        data = TFTCatalogCache(directory: cacheDirectory)
    }

    func forgetDownloads() {
        stop()
        if pinSource != .library { clear() }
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
        guard !refreshing else { return }
        refreshing = true
        refreshFailed = false
        request = Task { [weak self] in
            let result = try? await TFTCatalog.fetch()
            guard let self, !Task.isCancelled else { return }
            let previous = self.catalog
            self.refreshFailed = !self.data.update(result)
            if self.catalog != previous {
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
        setDaily(false)
        artwork.clear()
        request?.cancel()
        request = nil
        refreshing = false
    }

    func setPin(_ text: String, source: PinSource = .library) {
        guard let value = TFTReferenceNote.pinText(text) else { return }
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
    private var positionTask: Task<Void, Never>?

    init(model: AppModel) {
        self.model = model
    }

    func start() {
        guard !active else { return }
        active = true
        model.previewTFTPin = { [weak self] in self?.showSample() }
        let host = NSHostingView(rootView: TFTPinCard(reference: model.tftReference))
        host.sizingOptions = []
        host.safeAreaRegions = []
        // Keep the host out of the window's content-size constraint feedback loop.
        let container = NSView(frame: panel.contentRect(forFrameRect: panel.frame))
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        panel.contentView = container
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
        let size = NSSize(width: 254, height: 156)
        let x = model.tftReference.rightEdge ? area.maxX - size.width - 18 : area.minX + 18
        return NSRect(x: x, y: area.midY - size.height / 2, width: size.width, height: size.height)
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        observers.append((center, token))
    }

    func stop() {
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

    private func track() {
        guard active else { return }
        withObservationTracking {
            _ = model.coordinator.tft
            _ = model.coordinator.phase
            _ = model.tftReference.enabled
            _ = model.tftReference.pin
            _ = model.tftReference.rightEdge
        } onChange: { [weak self] in
            Task { @MainActor in self?.track() }
        }
        refresh()
    }

    private func refresh() {
        let reference = model.tftReference
        if previewPanel != nil {
            if model.canPreviewOverlays { return }
            endSample()
        }
        guard active, let app = NSWorkspace.shared.frontmostApplication, !app.isTerminated,
              model.coordinator.tft.showReference(frontmostID: app.bundleIdentifier,
                                                   enabled: reference.enabled, hasPin: !reference.pin.isEmpty)
        else {
            positionTask?.cancel()
            positionTask = nil
            panel.orderOut(nil)
            let reason = reference.pin.isEmpty ? "Choose a note or plan to pin" :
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
        model.overlayDiagnostics.record(.tft, "Shown in a foreground TFT game")
    }

    func show() {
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
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}

private final class TFTPinPanel: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 254, height: 156),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        ignoresMouseEvents = true
        hasShadow = false
        isOpaque = false
        backgroundColor = .clear
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private struct TFTPinCard: View {
    let reference: TFTReference

    var body: some View {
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
    private var state: TFTState { model.coordinator.tft }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                content.frame(maxWidth: .infinity, minHeight: max(752, proxy.size.height))
            }
        }
    }

    @ViewBuilder private var content: some View {
        @Bindable var reference = model.tftReference
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Label(state.active ? "TFT session detected" : "Teamfight Tactics", systemImage: "square.grid.3x3")
                        .font(.headline)
                    Toggle("Show pin in TFT", isOn: $reference.enabled)
                        .toggleStyle(.switch).disabled(reference.pin.isEmpty)
                    Picker("Screen edge", selection: $reference.rightEdge) {
                        Text("Left").tag(false)
                        Text("Right").tag(true)
                    }
                    .pickerStyle(.segmented).frame(maxWidth: 250)
                    .disabled(reference.pin.isEmpty)
                }
                Spacer()
                if reference.pin.isEmpty {
                    Text("Pin a plan line, recipe or note, then turn on the overlay. Pins are snapshots and last until you quit.")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(width: 254, alignment: .leading)
                } else {
                    TFTPinCard(reference: reference)
                    Button { reference.clear() } label: { Image(systemName: "xmark.circle") }
                        .buttonStyle(.plain).help("Remove pin").accessibilityLabel("Remove pin")
                }
            }
            .padding(.horizontal, 16)
            TabView {
                TFTPlannerView(reference: reference)
                    .tabItem { Label("Planner", systemImage: "list.bullet.rectangle") }
                TFTCatalogView(reference: reference)
                    .tabItem { Label("Set data", systemImage: "square.stack.3d.up") }
                TFTLibraryView(currentPin: reference.pin) { text in
                    reference.setPin(text)
                }.tabItem { Label("Library", systemImage: "books.vertical") }
                TFTResultView(result: state.lastResult)
                    .tabItem { Label("Last finish", systemImage: "flag.checkered") }
            }
            .environment(\.tftArtwork, reference.artwork)
        }
        .padding(.vertical, 12)
        .frame(minWidth: 590, minHeight: 680)
    }
}

private struct TFTResultView: View {
    let result: TFTResult?
    var body: some View {
        if let result, let rank = result.placement {
            VStack(alignment: .leading, spacing: 10) {
                Text("Placement #\(rank)").font(.title2.bold())
                Text("Last confirmed finish in this client session. No TFT history is saved.")
                    .foregroundStyle(.secondary)
                let pieces = result.localPlayer.boardPieces ?? []
                if pieces.isEmpty { Text("Final board unavailable") }
                List(Array(pieces.enumerated()), id: \.offset) { _, piece in
                    HStack {
                        Text(piece.name ?? "Unknown unit").fontWeight(.medium)
                        if let level = piece.level, (1...4).contains(level) {
                            Text(String(repeating: "★", count: level)).foregroundStyle(.orange)
                        }
                        Spacer()
                        Text(piece.items?.compactMap(\.name).joined(separator: " · ") ?? "")
                            .foregroundStyle(.secondary)
                    }.padding(.vertical, 5)
                }
            }.padding()
        } else {
            ContentUnavailableView("No confirmed finish", systemImage: "flag.checkered",
                description: Text("Play a TFT game with the League client open. Results appear when the client supplies a matching game ID and placement."))
        }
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
