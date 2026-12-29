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
        let width = min(300, area.width)
        let height = min(320, max(1, area.height - 32))
        let frame = CGRect(x: max(area.minX, area.maxX - width - 18), y: area.midY - height / 2, width: width, height: height)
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

struct InGameSettings: View {
    let model: AppModel
    let action: (QuickHUDShortcut.Command) -> Void

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Game HUD").font(.headline)
                Spacer()
                Button("Close  \(model.coordinator.settings.hudMenuShortcut.label)") { action(.menu) }
            }
            Toggle("Show overlay", isOn: model.setting(\.overlayEnabled)).toggleStyle(.switch)
            Picker("Preset", selection: model.setting(\.overlayPreset)) {
                ForEach(OverlayPreset.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue.capitalized)).tag($0) }
            }
            Slider(value: model.setting(\.overlayScale), in: 0.92...1.3, step: 0.02) { Text("Size") }
            HStack {
                ForEach([OverlayModule.nextBuy,.jungler,.goal], id: \.self) { card in
                    Button {
                        var settings = model.coordinator.settings
                        settings.togglePin(card)
                        model.coordinator.updateSettings(settings)
                    } label: {
                        Label(LocalizedStringKey(card.title), systemImage: model.coordinator.settings.persistentCards.contains(card) ? "pin.fill" : "pin")
                    }.help(card.title)
                }
            }
            HStack {
                Button("Restore HUD") { action(.restore) }
                Button("Shop now") { action(.shop) }
            }
            Text("⌥⌘1 Restore · 2 HUD · 3 Tab · 4 Shop").font(.caption)
        }
        .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.colorScheme, .dark).tint(LeagueTheme.teal)
    }
}
