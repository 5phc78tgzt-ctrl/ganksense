import AppKit
import CompanionCore
import SwiftUI

/// The pin lives only for this launch. It never goes to a provider or to League history.
@MainActor @Observable
final class TFTReference {
    var pin = ""
    var enabled = false
    var rightEdge = true
    func clear() {
        enabled = false
        pin = ""
    }
}

@MainActor
final class TFTController {
    private let model: AppModel
    private let panel = TFTPinPanel()
    private var window: NSWindow?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var active = false
    private var positionTask: Task<Void, Never>?

    init(model: AppModel) {
        self.model = model
    }

    func start() {
        guard !active else { return }
        active = true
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

    private func observe(_ center: NotificationCenter, _ name: Notification.Name) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        observers.append((center, token))
    }

    func stop() {
        active = false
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
        guard active, let app = NSWorkspace.shared.frontmostApplication, !app.isTerminated,
              model.coordinator.tft.showReference(frontmostID: app.bundleIdentifier,
                                                   enabled: reference.enabled, hasPin: !reference.pin.isEmpty)
        else {
            positionTask?.cancel()
            positionTask = nil
            panel.orderOut(nil)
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
        guard let area = GameScreen.gameArea(processID: app.processIdentifier)?.visible else {
            panel.orderOut(nil)
            return
        }
        let size = NSSize(width: 254, height: 156)
        let x = reference.rightEdge ? area.maxX - size.width - 18 : area.minX + 18
        let frame = NSRect(x: x, y: area.midY - size.height / 2, width: size.width, height: size.height)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    func show() {
        let window = self.window ?? {
            let model = self.model
            let view = GeometryReader { proxy in
                ScrollView {
                    TFTWorkspace(model: model)
                        .frame(maxWidth: .infinity, minHeight: max(700, proxy.size.height))
                }
            }
            let w = NSWindow(contentViewController: NSHostingController(rootView: view))
            w.title = "Teamfight Tactics"
            w.styleMask = [.closable, .titled, .resizable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.contentMinSize = NSSize(width: 620, height: 460)
            let height = min(780, (NSScreen.main?.visibleFrame.height ?? 840) - 60)
            w.setContentSize(NSSize(width: 700, height: max(460, height)))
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
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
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
            Label("TFT   •   PINNED", systemImage: "pin.fill")
                .font(.caption.bold()).tracking(1).foregroundStyle(Color.mint)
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

private struct TFTWorkspace: View {
    let model: AppModel
    private var state: TFTState { model.coordinator.tft }

    var body: some View {
        @Bindable var reference = model.tftReference
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Label(state.active ? "TFT session detected" : "TFT reference", systemImage: "square.grid.3x3")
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
                    Text("Pin a recipe or a note below, then turn on the overlay. Pins last until you quit.")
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
                TFTLibraryView(currentPin: reference.pin) { text in
                    reference.pin = TFTReferenceNote.pinText(text) ?? ""
                    if reference.pin.isEmpty { reference.enabled = false }
                }.tabItem { Label("Library", systemImage: "books.vertical") }
                TFTResultView(result: state.lastResult)
                    .tabItem { Label("Last finish", systemImage: "flag.checkered") }
            }
        }
        .padding(.vertical, 12)
        .frame(minWidth: 610, minHeight: 680)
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
        .help("TFT recipes, personal pins and the last confirmed finish")
    }
}
