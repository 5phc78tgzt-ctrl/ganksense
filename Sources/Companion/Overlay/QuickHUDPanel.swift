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
        let frame = HUDPlacement.quickPanel(in: area, railWidth: LeagueTheme.moduleWidth + 2 * OverlayLayout.shadowPadding)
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

    @State private var section: Int
    @State private var confirm = false

    init(model: AppModel, initialPage: Int = 0, action: @escaping (QuickHUDShortcut.Command) -> Void) {
        self.model = model
        self.action = action
        _section = State(initialValue: initialPage)
    }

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
                        model.overlayChoicesChanged?(card)
                    } label: {
                        Label(LocalizedStringKey(card.title), systemImage: model.coordinator.settings.isPinned(card) ? "pin.fill" : "pin")
                    }.help(card.title)
                }
            }
            Toggle("Show shopping tips", isOn: model.setting(\.showShopOverlay))
            let shopEnabled = model.coordinator.settings.overlayEnabled && model.coordinator.settings.showShopOverlay
            HStack {
                Button("Restore HUD") { action(.restore) }
                Button("Shop now") { action(.shop) }.disabled(!shopEnabled)
            }
            if shopEnabled {
                HStack {
                    Button("Set gold button…") { model.learnShopButton?() }
                    if model.coordinator.settings.shopButton != nil {
                        Button("Forget position") { model.setting(\.shopButton).wrappedValue = nil }
                    }
                }
                Text("Then click the gold counter at the bottom of League within 8 seconds.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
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
                InGameCardChoices(model: model)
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

/// On a narrow nonactivating panel give each card a full-width click target.
/// Read the same settings and live decisions as the desktop matrix.
private struct InGameCardChoices: View {
    let model: AppModel
    @State private var view = OverlayMoment.alive

    private var current: CardDiagnostics? {
        guard let frame = model.overlayDiagnostics.cards.first?.snapshot, !frame.preview,
              frame.moment == view || (view == .alive && frame.moment == .start) else { return nil }
        return frame
    }

    var body: some View {
        let settings = model.coordinator.settings
        let live = current
        Picker("View", selection: $view) {
            Text("Lane").tag(OverlayMoment.alive)
            Text("Shop").tag(OverlayMoment.shop)
            Text("Death").tag(OverlayMoment.dead)
            Text("Tab").tag(OverlayMoment.tab)
        }.pickerStyle(.segmented).labelsHidden()
        if !settings.overlayEnabled {
            Toggle("Show overlay", isOn: model.setting(\.overlayEnabled))
        } else if view == .shop && !settings.showShopOverlay {
            Toggle("Show shopping tips", isOn: model.setting(\.showShopOverlay))
        } else if view == .tab && !settings.showWhileHoldingTab {
            Toggle("Show while holding Tab", isOn: model.setting(\.showWhileHoldingTab))
        }
        ForEach(OverlayModule.allCases, id: \.self) { card in
            let enabled = settings.isSelected(card, for: view)
            Button {
                var update = model.coordinator.settings
                update.select(card, for: view, enabled: !update.isSelected(card, for: view))
                model.coordinator.updateSettings(update)
                if view == .alive { model.overlayChoicesChanged?(card) }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: enabled ? "checkmark.square.fill" : "square")
                        .foregroundStyle(enabled ? LeagueTheme.teal : LeagueTheme.muted)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(LocalizedStringKey(card.title))
                        if enabled, settings.overlayEnabled, let reason = live?.reasons[card] {
                            Text(verbatim: model.coordinator.uiLanguage == "de" ? reason.german : reason.rawValue)
                                .font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(enabled ? Text("On") : Text("Off"))
        }
        Text("Each view has its own cards. Lane shows all selected cards with data that fit at a readable size.")
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
