import AppKit
import SwiftUI
import CompanionCore

/// Only the settings panel accepts clicks. Like the game HUD it never activates
/// GankSense or asks League to relinquish its full-screen Space.
@MainActor
final class QuickHUDPanel {
    typealias Command = QuickHUDShortcut.Command
    private let model: AppModel
    private let action: (Command) -> Void
    private var window: NSPanel?
    var isOpen: Bool { window != nil }

    init(model: AppModel, action: @escaping (Command) -> Void) {
        self.model = model
        self.action = action
    }

    func open(in area: CGRect) {
        guard window == nil else { return }
        let panel = InGameSettingsPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                        backing: .buffered, defer: true)
        panel.title = "GankSense in-game settings"
        panel.configureGamePanel(interactive: true)
        panel.backgroundColor = NSColor(LeagueTheme.navyDeep)
        panel.isMovable = false
        let host = NSHostingView(rootView: InGameSettings(model: model, action: action))
        host.sizingOptions = []
        host.safeAreaRegions = []
        panel.contentView = host
        window = panel
        place(in: area)
    }

    func place(in area: CGRect) {
        guard let window else { return }
        let width = min(SettingsMetrics.width, area.width)
        let height = min(730, max(1, area.height - 32))
        let frame = CGRect(x: area.midX - width / 2, y: area.midY - height / 2, width: width, height: height)
        if window.frame != frame { window.setFrame(frame, display: true) }
        // A full-screen game can cover a panel while AppKit still reports it as visible.
        keepAboveCards()
    }

    func keepAboveCards() { window?.orderFrontRegardless() }

    func close() {
        guard let panel = window else { return }
        window = nil
        if let sheet = panel.attachedSheet { panel.endSheet(sheet, returnCode: .cancel) }
        panel.orderOut(nil)
        panel.contentView = nil
    }
}

private final class InGameSettingsPanel: GamePanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private struct InGameSettings: View {
    let model: AppModel
    let action: (QuickHUDShortcut.Command) -> Void
    @State private var cards = false

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                HStack {
                    Text("GANKSENSE").leagueLabel(color: LeagueTheme.gold, size: 13)
                    Text("In-game settings").font(.headline)
                    Spacer()
                    Button("Close  \(model.coordinator.settings.hudMenuShortcut.label)") { action(.menu) }
                }
                HStack(spacing: 6) {
                    Button("Restore HUD") { action(.restore) }
                    Button("Cards") { cards.toggle() }
                    Button("Shop now") { action(.shop) }
                        .disabled(!model.coordinator.settings.overlayEnabled || !model.coordinator.settings.showShopOverlay)
                    Spacer()
                    Text(model.coordinator.settings.overlayEnabled ? "HUD on" : "HUD off")
                        .foregroundStyle(LeagueTheme.gold)
                }
                if let game = model.coordinator.snapshot, game.isSummonersRift || game.isPracticeTool,
                   model.coordinator.settings.showJunglerLine, model.coordinator.jungleIndicator?.isDead != true {
                    HStack {
                        Text("Enemy jungler last seen").font(.callout)
                        Spacer()
                        ForEach([LaneMark.top, .mid, .bot], id: \.self) { mark in
                            Button(mark.rawValue) {
                                model.coordinator.markLane(mark)
                                action(.menu)
                            }
                        }
                    }
                }
                Text("⌥⌘1 Restore   ·   ⌥⌘2 Toggle HUD   ·   ⌥⌘3 Toggle Tab   ·   ⌥⌘4 Shop")
                    .font(.caption).foregroundStyle(LeagueTheme.text)
            }
            .padding(12)
            .foregroundStyle(LeagueTheme.text)
            .background(LeagueTheme.navyDeep)
            Divider()
            GeometryReader { proxy in
                if cards {
                    ScrollView {
                        CardOrder(model: model, onDone: { cards = false })
                    }.frame(maxWidth: .infinity)
                } else {
                    SettingsView(model: model, inGameHeight: proxy.size.height,
                                 arrangeInGame: { cards = true })
                }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .environment(\.colorScheme, .dark)
        .overlay(Rectangle().strokeBorder(LeagueTheme.bronze, lineWidth: 1).allowsHitTesting(false))
    }
}
