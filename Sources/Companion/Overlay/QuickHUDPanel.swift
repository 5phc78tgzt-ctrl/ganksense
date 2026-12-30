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
        let host = FirstClickHost(rootView: InGameSettings(model: model, action: action))
        host.sizingOptions = []
        host.safeAreaRegions = []
        panel.contentView = host
        window = panel
        place(in: area)
    }

    func place(in area: CGRect) {
        guard let window else { return }
        let width = min(342, area.width)
        let height = min(426, max(1, area.height - 32))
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
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

struct InGameSettings: View {
    let model: AppModel
    let action: (QuickHUDShortcut.Command) -> Void

    @State private var section = 0
    @State private var confirm = false
    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Game HUD").font(.headline)
                Spacer()
                Button { action(.menu) } label: { HStack { Text("Close"); Text(verbatim:model.coordinator.settings.hudMenuShortcut.label) } }
            }
            Picker("Page",selection:$section) {
                Text("HUD").tag(0)
                Text("Marks").tag(1)
                Text("Cards").tag(2)
                Text("Keys").tag(3)
            }.pickerStyle(.segmented).labelsHidden()
            ScrollView {
            VStack(spacing:10) {
            if section == 0 {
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
            Button("Edit layout") { model.editingHUD = true }
            Toggle("Icons",isOn:model.setting(\.artEnabled))
            Toggle("Role and matchup hints",isOn:model.setting(\.coachEnabled))
            Slider(value:model.setting(\.panelOpacity),in:0.6...1) { Text("Opacity") }
            if confirm {
                Button("Reset all overlay settings",role:.destructive) {
                    var s = model.coordinator.settings
                    s.resetOverlay()
                    model.clearOverlayPin?()
                    model.coordinator.updateSettings(s)
                    confirm = false
                }
                Button("Cancel") { confirm = false }
            } else { Button("Reset overlay…") { confirm = true } }
            } else if section == 1 {
                MarkerPad(model:model)
            } else if section == 2 {
                MomentGrid(model:model)
                Button("Edit layout") { model.editingHUD = true }
            } else {
                Toggle("Lane shortcuts",isOn:model.setting(\.laneShortcuts))
                Toggle("Buff shortcuts",isOn:model.setting(\.buffShortcuts))
                let settings = model.coordinator.settings
                Text("HUD · \(settings.hudMenuShortcut.label)").font(.headline)
                Text("⌥⌘R · HUD   ⌥⌘U · On/off   ⌥⌘T · Tab   ⌥⌘P · Shop").font(.caption)
                if !settings.laneShortcuts || !settings.buffShortcuts {
                    Button("Enable all mark shortcuts") {
                        var changed = settings
                        changed.laneShortcuts = true
                        changed.buffShortcuts = true
                        model.coordinator.updateSettings(changed)
                    }
                }
                ForEach(HUDKeys.all.indices,id:\.self) { i in
                    let key = HUDKeys.all[i]
                    let disabled = HUDKeys.buffs.contains(where: { $0.name == key.name }) && !settings.buffShortcuts
                        || HUDKeys.lane.contains(where: { $0.name == key.name }) && !settings.laneShortcuts
                    HStack {
                        Text(LocalizedStringKey(key.name))
                        Spacer()
                        if disabled { Text("Off").foregroundStyle(.secondary) }
                        Text(verbatim:HUDKeys.label(key,settings)).monospaced()
                    }.font(.callout)
                }
                HUDKeysEditor(model:model)
            }
            }.frame(maxWidth:.infinity)
            }
        }
        .padding(12).frame(maxWidth:.infinity,maxHeight:.infinity)
        .environment(\.locale,model.uiLocale)
        .environment(\.colorScheme, .dark).tint(LeagueTheme.teal)
    }
}
