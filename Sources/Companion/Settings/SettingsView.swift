import SwiftUI
import CompanionCore

enum SettingsTab: String, CaseIterable, Hashable {
    case general, overlay, goals, tilt, status

    var title: String {
        switch self {
        case .general: "General"
        case .status: "Status"
        case .overlay: "Overlay"
        case .goals: "Goals"
        case .tilt: "Tilt guard"
        }
    }

    /// debug: `--settings-preview <tab>` picks the tab the window opens on.
    static var fromArguments: SettingsTab {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "--settings-preview"), args.indices.contains(i + 1),
              let tab = SettingsTab(rawValue: args[i + 1].lowercased()) else { return .general }
        return tab
    }
}

/// Keep the tab picker in place and allow tall settings pages to scroll on laptop screens.
struct SettingsView: View {
    let model: AppModel
    var inGameHeight: CGFloat? = nil
    var arrangeInGame: (() -> Void)? = nil
    @State private var tab = SettingsTab.fromArguments
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            Picker("Settings section", selection: tabBinding) {
                ForEach(SettingsTab.allCases, id: \.self) { Text(LocalizedStringKey($0.title)).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: SettingsMetrics.tabPickerWidth)
            .padding(.vertical, SettingsMetrics.tabPickerGap)
            .frame(maxWidth: .infinity)

            Divider()

            // Keep each tab's scroll position when switching pages.
            ZStack(alignment: .top) {
                ForEach(SettingsTab.allCases, id: \.self) { page in
                    let selected = page == tab
                    ScrollView {
                        VStack(alignment: .leading, spacing: SettingsMetrics.sectionSpacing) { content(page) }
                            .padding(SettingsMetrics.pagePadding)
                            .frame(maxWidth: .infinity, alignment: .top)
                    }
                    .opacity(selected ? 1 : 0)
                    .allowsHitTesting(selected)
                    .accessibilityHidden(!selected)
                }
            }
            .frame(height: inGameHeight.map { max(100, $0 - 62) }
                   ?? min(660, max(360, (NSScreen.main?.visibleFrame.height ?? 800) - 145)))
        }
        .environment(\.locale,model.uiLocale)
        .onAppear {
            if inGameHeight != nil { tab = .overlay }
            else if !model.coordinator.settings.setupComplete { tab = .status }
        }
        .frame(width: SettingsMetrics.width)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(nsColor: .windowBackgroundColor))
        .containerBackground(Color(nsColor: .windowBackgroundColor), for: .window)
    }

    @ViewBuilder private func content(_ page: SettingsTab) -> some View {
        switch page {
        case .general: GeneralSettings(model: model)
        case .status: SetupStatusView(model: model)
        case .overlay: OverlaySettings(model: model, arrangeInGame: arrangeInGame)
        case .goals: GoalSettings(model: model)
        case .tilt: TiltSettingsView(model: model)
        }
    }

    /// cross-fades the pages with a short, critically damped spring; switches instantly with reduce motion.
    private var tabBinding: Binding<SettingsTab> {
        Binding(
            get: { tab },
            set: { new in
                if reduceMotion { tab = new } else { withAnimation(.snappy(duration: 0.18)) { tab = new } }
            }
        )
    }
}

extension AppModel {
    var onlineBuilds: Binding<Bool> {
        Binding(get: { self.coordinator.settings.useOPGG }, set: { enabled in
            var settings = self.coordinator.settings
            settings.useOPGG = enabled
            settings.setupComplete = true
            self.coordinator.updateSettings(settings)
        })
    }

    func setting<T>(_ keyPath: WritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(
            get: { self.coordinator.settings[keyPath: keyPath] },
            set: { value in
                var s = self.coordinator.settings
                s[keyPath: keyPath] = value
                self.coordinator.updateSettings(s)
            }
        )
    }
}


/// the one set of numbers every settings page is built from.
enum SettingsMetrics {
    static let width: CGFloat = 480
    /// around every page, equal on all four sides.
    static let pagePadding: CGFloat = 20
    /// between sections (and between a section and a button below it).
    static let sectionSpacing: CGFloat = 14
    /// between a section's header or footer and its box.
    static let labelGap: CGFloat = 6
    /// inset of row content inside a box; headers and footers use it too, so all text lines up.
    static let rowInset: CGFloat = 12
    /// height of every single-line row; text and controls are centred in it.
    static let row: CGFloat = 40
    /// fixed trailing column every control sits in.
    static let controlColumn: CGFloat = 210
    static let sliderWidth: CGFloat = 150
    static let valueWidth: CGFloat = 48
    static let corner: CGFloat = 10
    /// the segmented tab control: its width and the gap above and below it.
    static let tabPickerWidth: CGFloat = 416
    static let tabPickerGap: CGFloat = 16
}

/// a grouped section (settings and the death review): optional header above, rows in a rounded system-fill box, optional footnote below.
struct SettingsSection<Content: View>: View {
    var header: String?
    var footer: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsMetrics.labelGap) {
            if let header {
                Text(LocalizedStringKey(header))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, SettingsMetrics.rowInset)
            }
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(.horizontal, SettingsMetrics.rowInset)
                .background(.quinary, in: RoundedRectangle(cornerRadius: SettingsMetrics.corner, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: SettingsMetrics.corner, style: .continuous)
                        .strokeBorder(.separator, lineWidth: 0.5)
                }
            if let footer {
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, SettingsMetrics.rowInset)
            }
        }
    }
}

struct RowDivider: View {
    var body: some View { Divider() }
}

/// one setting: title (and an optional caption hint directly under it) on the left, its control right-aligned in
/// the fixed trailing column, both vertically centred in the row.
struct SettingRow<Control: View>: View {
    @Environment(\.locale) private var locale
    let title: String
    var hint: String?
    @ViewBuilder var control: Control

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(LocalizedStringKey(title))
                Spacer(minLength: 4)
                control.environment(\.settingTitle, locale.gameLabel(title))
                    .accessibilityLabel(Text(LocalizedStringKey(title)))
            }
            if let hint {
                Text(LocalizedStringKey(hint)).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .font(.body)
        .padding(.vertical, hint == nil ? 0 : 8)
        .frame(minHeight: SettingsMetrics.row)
    }
}

private extension EnvironmentValues {
    @Entry var settingTitle: String = "Setting"
}

private struct SettingSwitch: View {
    @Environment(\.settingTitle) private var title
    @Binding var isOn: Bool

    var body: some View {
        Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch).controlSize(.small)
    }
}

/// a numeric value with its stepper, right-aligned: "2 deaths ▲▼".
private struct ValueStepper: View {
    @Environment(\.settingTitle) private var title
    let text: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 8) {
            Text(text)
                .monospacedDigit()
                .contentTransition(reduceMotion ? .identity : .numericText(value: value))
                .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: value)
            Stepper(title, value: $value, in: range, step: step).labelsHidden()
        }
    }
}

/// slider with its value, same widths on every page.
private struct SliderControl: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double

    var body: some View {
        HStack(spacing: 8) {
            Slider(value: $value, in: range, step: step)
                .controlSize(.small)
                .frame(width: SettingsMetrics.sliderWidth)
            Text("\(Int((value * 100).rounded()))%")
                .monospacedDigit()
                .frame(width: SettingsMetrics.valueWidth, alignment: .trailing)
        }
    }
}


private struct GeneralSettings: View {
    let model: AppModel
    @State private var loginEnabled = LoginItem.isEnabled
    @State private var loginFailed = false
    @State private var confirmDelete = false
    @State private var deleting = false
    @State private var deletionStatus: String?
    @State private var copiedUpdate = false

    var body: some View {
        SettingsSection(header:"Language") {
            Picker("Language",selection:model.setting(\.languageMode)) {
                Text("Game client").tag(UILanguage.game)
                Text("Deutsch").tag(UILanguage.german)
                Text("English").tag(UILanguage.english)
            }.pickerStyle(.segmented)
            if let locale = model.coordinator.settings.lastGameLocale {
                Text(verbatim:"League · " + locale).font(.caption)
            } else { Text("Waiting for game language · English fallback").font(.caption) }
            Toggle("Use client language for items",isOn:model.setting(\.clientItems))
            Toggle("Load icons automatically",isOn:model.setting(\.artEnabled))
            Toggle("Update TFT catalog and comps automatically",isOn:model.setting(\.autoTFT))
        }
        SettingsSection(header: "Builds",
                        footer: "OP.GG receives champion, role, mode and matchup queries. See Privacy for details. Built-in builds work offline.") {
            SettingRow(title: "Use OP.GG builds", hint: "Matchup runes, items, spells, counters and tips") {
                SettingSwitch(isOn: model.onlineBuilds)
            }
            RowDivider()
            SettingRow(title: "Flash key", hint: "Apply keeps spells you changed in champ select.") {
                Picker("Flash key", selection: model.setting(\.flashSlot)) {
                    Text("Keep").tag(FlashSlot.keep)
                    Text("D").tag(FlashSlot.d)
                    Text("F").tag(FlashSlot.f)
                }.pickerStyle(.segmented).labelsHidden().frame(width: 150)
            }
        }
        SettingsSection(header: "Startup") {
            SettingRow(title: "Open at login",
                       hint: loginFailed ? "macOS didn't allow this. Check System Settings › General › Login Items." : nil) {
                SettingSwitch(isOn: Binding(
                    get: { loginEnabled },
                    set: { want in
                        let now = LoginItem.set(want)
                        loginEnabled = now
                        loginFailed = now != want
                        model.setting(\.launchAtLogin).wrappedValue = now
                    }
                ))
            }
        }
        SettingsSection(header: "Queue") {
            SettingRow(title: "Accept matches automatically",
                       hint: "Accepts the ready check as soon as it opens. You can still decline in the client.") {
                SettingSwitch(isOn: model.setting(\.autoAccept))
            }
            RowDivider()
            SettingRow(title: "Notify when a match is found",
                       hint: "Only when the League client isn't in front.") {
                SettingSwitch(isOn: model.setting(\.notifyMatchFound))
            }
        }
        privacy
        SettingsSection {
            SettingRow(title: "Check for updates",
                       hint: model.availableUpdate.map { "\(Self.version) · \($0) is available" }
                           ?? "Version \(Self.version)") {
                HStack(spacing: 8) {
                    if model.availableUpdate != nil {
                        Button(copiedUpdate ? "Copied" : "Copy command") {
                            model.copyUpdateCommand()
                            copiedUpdate = true
                        }
                        .help("Paste it into Terminal: \(UpdateCheck.command)")
                    }
                    SettingSwitch(isOn: model.setting(\.checkForUpdates))
                }
            }
        }
        .environment(\.locale,model.uiLocale)
        .onAppear { loginEnabled = LoginItem.isEnabled }
    }

    private var privacy: some View {
        SettingsSection(header: "Privacy") {
            Text("Your Mac stores settings, notes and game history, including goals, scores, rank, minute-by-minute CS, estimated gold and vision, lane differences, deaths and locations, teams, spells and game events. TFT finishes include your placement, board, items and selected comp. These stay on this Mac. Downloads include Riot data, optional OP.GG builds and TFT comps, optional public TFT set data from CommunityDragon and the optional ganksense.app release check.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            RowDivider()
            SettingRow(title: "Privacy policy") {
                Link(destination: Self.privacyURL) {
                    HStack(spacing: 4) {
                        Text("Privacy on GitHub")
                        Image(systemName: "arrow.up.right").imageScale(.small)
                    }
                }
            }
            RowDivider()
            SettingRow(title: "Data folder") {
                Button("Show in Finder") {
                    let dir = model.dataFolder
                    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    NSWorkspace.shared.activateFileViewerSelecting([dir])
                }
            }
            RowDivider()
            SettingRow(title: "Game history",
                       hint: deletionStatus ?? "Settings are kept.") {
                Button("Delete game history and caches…", role: .destructive) { confirmDelete = true }
                    .disabled(deleting)
            }
        }
        .alert("Delete game history and caches?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                deleting = true
                deletionStatus = "Deleting…"
                Task {
                    let success = await model.deleteAllData()
                    deletionStatus = success ? "Deleted." : "Couldn’t delete all history and caches. Try again."
                    deleting = false
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes your game history (every recorded game, including notes, scores, deaths, goals, teams, events and TFT results) and downloaded caches (item and champion data, build suggestions and public TFT set data). Your settings are kept. This cannot be undone.")
        }
    }

    private static let privacyURL = URL(string: "https://github.com/5phc78tgzt-ctrl/ganksense#privacy") ?? URL(filePath: "/")
    private static var version: String {
        AppModel.appVersion ?? "dev"
    }
}

private struct DisplayPicker: View {
    let model: AppModel
    @State private var screens = NSScreen.screens

    var body: some View {
        let selection = model.coordinator.settings.companionDisplay
        Picker("Companion window", selection: model.setting(\.companionDisplay)) {
            Text("Off").tag("")
            Text("Automatic").tag("auto")
            ForEach(screens, id: \.companionID) { screen in
                if let id = screen.companionID { Text(screen.localizedName).tag(id) }
            }
            if !selection.isEmpty, selection != "auto", !screens.contains(where: { $0.companionID == selection }) {
                Text("Disconnected").tag(selection)
            }
        }
        .labelsHidden()
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            screens = NSScreen.screens
        }
    }
}

private struct GameDisplayPicker: View {
    let model: AppModel
    @State private var screens = NSScreen.screens

    var body: some View {
        let selection = model.coordinator.settings.gameDisplay
        Picker("Game display", selection: model.setting(\.gameDisplay)) {
            Text("Automatic").tag("")
            ForEach(Array(screens.indices), id: \.self) { i in
                if let id = GameScreen.displayID(screens[i]) {
                    Text("\(i + 1) · \(screens[i].localizedName)").tag(String(id))
                }
            }
            if !selection.isEmpty, !screens.contains(where: { GameScreen.displayID($0) == UInt32(selection) }) {
                Text("Disconnected · Automatic").tag(selection)
            }
        }
        .labelsHidden()
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            screens = NSScreen.screens
        }
    }
}

private struct OverlaySettings: View {
    private func duration(_ title: String, _ path: WritableKeyPath<AppSettings, Int>, maximum: Int) -> some View {
        SettingRow(title: title) {
            Stepper("\(model.coordinator.settings[keyPath: path])s", value: model.setting(path), in: 5...maximum, step: 5)
                .monospacedDigit().fixedSize()
        }
    }

    @State private var arranging = false
    @State private var confirmReset = false
    let model: AppModel
    var arrangeInGame: (() -> Void)? = nil

    var body: some View {
        SettingsSection(header: "HUD") {
            SettingRow(title: "Show overlay in game",
                       hint: "When off, the second display can still switch views on Tab.") {
                SettingSwitch(isOn: model.setting(\.overlayEnabled))
            }
            RowDivider()
            SettingRow(title: "Game display",
                       hint: "Automatic follows League. If a full-screen game hides its window, choose the monitor where you play.") {
                GameDisplayPicker(model: model)
            }
        }
        SettingsSection(header: "Shortcuts") {
            Toggle("Show movable gear",isOn:model.setting(\.showGear))
            Toggle("Role and matchup hints",isOn:model.setting(\.coachEnabled))
            SettingRow(title: "In-game quick settings",
                       hint: "During a live League game, press all three keys to open or close settings.") {
                SettingSwitch(isOn: model.setting(\.quickHUD))
            }
            RowDivider()
            HUDKeysEditor(model: model)
            RowDivider()
            let shortcut = model.coordinator.settings.hudMenuShortcut
            SettingRow(title: "Settings shortcut", hint: shortcut.instruction) {
                Picker("Settings shortcut", selection: model.setting(\.hudMenuShortcut)) {
                    ForEach(HUDMenuShortcut.allCases, id: \.self) { key in
                        Text(key.label).tag(key)
                    }
                }
                .labelsHidden()
                .frame(width: 108)
            }
            if model.coordinator.settings.quickHUD && model.unavailableHUDShortcut == shortcut {
                Text("macOS could not register this shortcut during play. Key polling is active. Try a different shortcut.")
                    .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            RowDivider()
            SettingRow(title: "Restore game HUD",
                       hint: "Enable the HUD and Tab, and add the two suggested pins. Keeps your displays and extra cards.") {
                Button("Restore HUD") {
                    var settings = model.coordinator.settings
                    settings.restoreGameHUD()
                    model.coordinator.updateSettings(settings)
                    if model.canPreviewOverlays { model.previewLayout?(false, .tab) }
                }
            }
            RowDivider()
            SettingRow(title: "Reset overlay",
                       hint: "Restore all Overlay defaults, including both maps, pins, displays, size, shortcuts, timers and draft banner. Keeps goals and history.") {
                Button(confirmReset ? "Cancel" : "Reset overlay…") { confirmReset.toggle() }
            }
            if confirmReset {
                Button("Reset all overlay settings", role: .destructive) {
                    confirmReset = false
                    var settings = model.coordinator.settings
                    settings.resetOverlay()
                    model.clearOverlayPin?()
                    model.coordinator.updateSettings(settings)
                }
                .buttonStyle(.bordered)
            }
        }
        SettingsSection(header: "Cards") {
            MomentGrid(model: model)
            RowDivider()
            SettingRow(title: "Skill priority", hint: "When you have an unspent point through level 11, show a matching OP.GG draft priority if available.") {
                SettingSwitch(isOn: model.setting(\.skillReminder))
            }
            RowDivider()
            SettingRow(title: "Show enemy jungler line",
                       hint: "Turning this on pins the jungler in lane. Without a sighting the card stays neutral. Choose other views under Cards by moment.") {
                SettingSwitch(isOn: model.setting(\.jungleLineEnabled))
            }
            RowDivider()
            if model.coordinator.settings.showJunglerLine {
                SettingRow(title: "Highlight lane events", hint: "A gold edge for a fresh takedown involving your lane partner or a river objective on your side. Uses assigned roles and the kill feed.") {
                    SettingSwitch(isOn: model.setting(\.highlightLaneEvents))
                }
                RowDivider()
            }
            SettingRow(title: "Click cards to pin",
                       hint: "Hold the scoreboard key and click one HUD card to keep it visible this game. Click again to unpin. League still receives clicks. On Tab, click Red or Blue to start a pickup timer.") {
                SettingSwitch(isOn: model.setting(\.clickToPin))
            }
            RowDivider()
            SettingRow(title: "Lane shortcuts",
                       hint: "See the key list above. Markers stay in GankSense.") {
                SettingSwitch(isOn: model.setting(\.laneShortcuts))
            }
            RowDivider()
            SettingRow(title: "Ward advice for every role",
                       hint: "Support gets ward priorities automatically. Advice uses match events and role. Check the map before moving.") {
                SettingSwitch(isOn: model.setting(\.wardAllRoles))
            }
            RowDivider()
            SettingRow(title: "Show shopping tips",
                       hint: "Match the shop key to League. Press it to toggle the cards for up to 20 seconds. Escape hides them. For mouse clicks, set the gold button in the in-game HUD menu.") {
                SettingSwitch(isOn: model.setting(\.showShopOverlay))
            }
            if model.coordinator.settings.shopButton != nil {
                Button("Forget gold button position") { model.setting(\.shopButton).wrappedValue = nil }
            }
            RowDivider()
            SettingRow(title: "Show while holding Tab",
                       hint: "Hold Tab in League to show the HUD and team lists in the companion window. Release to return. Nothing is recorded.") {
                SettingSwitch(isOn: model.setting(\.showWhileHoldingTab))
            }
            RowDivider()
            SettingRow(title: "Show item value",
                       hint: "Compare equipped item values on Tab and while dead.") {
                SettingSwitch(isOn: model.setting(\.showGoldLead))
            }
        }
        SettingsSection(header: "Second display") {
            SettingRow(title: "Companion window", hint: "Show draft, live stats or your TFT planner on another screen. In League, hold Tab for both teams and release for the overview. Works with the HUD off when Show while holding Tab is on.") {
                DisplayPicker(model: model)
            }
        }
        SettingsSection(header: "Buffs and objectives") {
            SettingRow(title: "Dragon and Baron estimates", hint: "From public kill events. Check League’s minimap for the exact spawn.") {
                SettingSwitch(isOn: model.setting(\.showObjectiveTimers))
            }
            RowDivider()
            SettingRow(title: "Buff shortcuts", hint: "Register buff keys only in a foreground game.") {
                SettingSwitch(isOn: model.setting(\.buffShortcuts))
            }
            RowDivider()
            duration("Shared pickup", \.pickupSeconds, maximum: 300)
            duration("Buff held", \.heldSeconds, maximum: 300)
            duration("Camp respawn", \.campSeconds, maximum: 600)
        }
        SettingsSection(header: "Display") {
            SettingRow(title: "Minimap on left") { SettingSwitch(isOn: model.setting(\.minimapLeft)) }
            SettingRow(title: "League HUD scale") {
                SliderControl(value: model.setting(\.leagueHUDSize), range: 0.7...1.3, step: 0.05)
            }
            SettingRow(title: "Card background") {
                SliderControl(value: model.setting(\.panelOpacity), range: 0.6...1, step: 0.05)
            }
            RowDivider()
            SettingRow(title: "Content") {
                Picker("Content", selection: model.setting(\.overlayPreset)) {
                    ForEach(OverlayPreset.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue.capitalized)).tag($0) }
                }.labelsHidden()
            }
            RowDivider()
            SettingRow(title: "Card layout", hint: "Pin cards to show without Tab. Choose order and edges for each map.") {
                if let arrangeInGame {
                    Button("Arrange overlay", action: arrangeInGame)
                } else {
                    Button("Arrange overlay") { arranging = true }
                        .sheet(isPresented: $arranging) { CardOrder(model: model) }
                }
            }
            RowDivider()
            SettingRow(title: "Main position") {
                Picker("Main position", selection: model.setting(\.overlayCorner)) {
                    ForEach(OverlayAnchor.allCases, id: \.self) { anchor in
                        Text(LocalizedStringKey(Self.title(anchor))).tag(anchor)
                    }
                }
                .labelsHidden()
                .fixedSize()
            }
            RowDivider()
            SettingRow(title: "Size") {
                SliderControl(value: model.setting(\.overlayScale), range: 0.92...1.3, step: 0.02)
            }
            RowDivider()
            SettingRow(title: "Champ select banner",
                       hint: "Automatic uses a slim bar when the full banner would cover the League client, like on a laptop screen.") {
                Picker("Champ select banner", selection: model.setting(\.bannerStyle)) {
                    Text("Automatic").tag(BannerStyle.auto)
                    Text("Full").tag(BannerStyle.full)
                    Text("Slim").tag(BannerStyle.slim)
                }
                .labelsHidden()
                .fixedSize()
            }
        }
        HStack {
            Spacer()
            Button(model.champSelectPreview ? "Hide banner preview" : "Show banner preview") {
                if model.champSelectPreview { model.endBannerDemo() } else { model.startBannerDemo() }
            }
            .buttonStyle(.bordered)
            .disabled(!model.canPreviewOverlays)
            .help("The champ select banner with sample data, above the League client or where it would be")
            if let end = model.overlayPreviewEndsAt {
                TimelineView(.periodic(from: .now, by: 0.25)) { context in
                    Button("Showing… \(max(1, Int(end.timeIntervalSince(context.date).rounded(.up))))s") {}
                        .buttonStyle(.bordered)
                        .disabled(true)
                }
            } else {
                Button("Show overlay preview") { model.showOverlayPreview?() }
                    .buttonStyle(.bordered)
                    .disabled(model.showOverlayPreview == nil || !model.canPreviewOverlays)
            }
        }
    }

    static func title(_ anchor: OverlayAnchor) -> String {
        switch anchor {
        case .rightUpper: "Right, upper"
        case .rightMiddle: "Right, middle"
        case .leftUpper: "Left, upper"
        case .topCenter: "Top, centre"
        }
    }
}

private struct GoalSettings: View {
    let model: AppModel

    var body: some View {
        SettingsSection(header: "Targets",
                        footer: "One target and minute per goal, used in every game. Choose the goal for your next game from the menu bar icon.") {
            ForEach(Array(GoalPreset.allCases.enumerated()), id: \.element) { index, preset in
                if index > 0 { RowDivider() }
                SettingRow(title: model.coordinator.settings.title(for: preset)) {
                    ValueStepper(text: GoalTargetText.text(model.coordinator.settings.target(for: preset), preset),
                                 value: target(preset), range: GoalPicker.range(preset), step: GoalPicker.step(preset))
                }
                if let minutes = model.coordinator.settings.minutes(for: preset) {
                    RowDivider()
                    SettingRow(title: preset == .deathsBefore14 ? "Counted until" : "Checked at") {
                        ValueStepper(text: "\(minutes):00", value: minutesBinding(preset),
                                     range: GoalPicker.minutesRange, step: 1)
                    }
                }
            }
        }

        Button("Reset targets") {
            var s = model.coordinator.settings
            s.resetTargets()
            model.coordinator.updateSettings(s)
        }
        .buttonStyle(.bordered)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .disabled(model.coordinator.settings.goalTargets.isEmpty && model.coordinator.settings.goalMinutes.isEmpty)
    }

    private func minutesBinding(_ preset: GoalPreset) -> Binding<Double> {
        Binding(
            get: { Double(model.coordinator.settings.minutes(for: preset) ?? 0) },
            set: { value in
                var s = model.coordinator.settings
                s.setMinutes(Int(value.rounded()), for: preset)
                model.coordinator.updateSettings(s)
            }
        )
    }

    private func target(_ preset: GoalPreset) -> Binding<Double> {
        Binding(
            get: { model.coordinator.settings.target(for: preset) },
            set: { value in
                var s = model.coordinator.settings
                s.setTarget(value, for: preset)
                model.coordinator.updateSettings(s)
            }
        )
    }
}

private struct TiltSettingsView: View {
    let model: AppModel

    var body: some View {
        let tilt = model.coordinator.settings.tilt
        SettingsSection(header: "Break reminders",
                        footer: "One calm notification and a card in the menu. It never blocks queueing.") {
            SettingRow(title: "Nudge me to take breaks") {
                SettingSwitch(isOn: model.setting(\.tilt.enabled))
            }
            RowDivider()
            SettingRow(title: "After a loss streak of") {
                ValueStepper(text: "\(tilt.lossStreak) games", value: intBinding(\.tilt.lossStreak),
                             range: 2...6, step: 1)
            }
            .disabled(!tilt.enabled)
            RowDivider()
            SettingRow(title: "After playing for") {
                ValueStepper(text: String(format: "%.1f hours", tilt.sessionHours),
                             value: model.setting(\.tilt.sessionHours), range: 1...5, step: 0.5)
            }
            .disabled(!tilt.enabled)
        }
    }

    private func intBinding(_ keyPath: WritableKeyPath<AppSettings, Int>) -> Binding<Double> {
        Binding(
            get: { Double(model.coordinator.settings[keyPath: keyPath]) },
            set: { value in
                var s = model.coordinator.settings
                s[keyPath: keyPath] = Int(value.rounded())
                model.coordinator.updateSettings(s)
            }
        )
    }
}

struct CardOrder: View {
    let model: AppModel
    var onDone: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var aram = false
    @State private var moment = OverlayMoment.tab

    private var order: Binding<[OverlayModule]> {
        aram ? model.setting(\.aramOrder) : model.setting(\.riftOrder)
    }

    private var placements: Binding<[String: OverlayRail]> {
        aram ? model.setting(\.aramRails) : model.setting(\.riftRails)
    }

    private var cards: [OverlayModule] {
        OverlayModule.cards(forARAM: aram, order: order.wrappedValue)
    }

    private func placement(for card: OverlayModule) -> Binding<OverlayRail> {
        Binding(get: { placements.wrappedValue[card.rawValue] ?? .automatic }, set: { rail in
            var values = placements.wrappedValue
            values[card.rawValue] = rail == .automatic ? nil : rail
            placements.wrappedValue = values
        })
    }

    private func move(_ card: OverlayModule, to index: Int) {
        var result = cards
        guard let from = result.firstIndex(of: card), result.indices.contains(index), index != from else { return }
        result.remove(at: from)
        result.insert(card, at: index)
        order.wrappedValue = result
    }

    private func preview() {
        guard model.canPreviewOverlays else { return }
        model.previewLayout?(aram, moment)
    }

    private func reset() {
        var settings = model.coordinator.settings
        if aram {
            settings.aramOrder = []
            settings.aramRails = [:]
        } else {
            settings.riftOrder = []
            settings.riftRails = [:]
        }
        model.coordinator.updateSettings(settings)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Arrange overlay").font(.headline)
            Picker("Map", selection: $aram) {
                Text("Rift").tag(false)
                Text("ARAM").tag(true)
            }.pickerStyle(.segmented)
            Text("Pin a card to keep it visible without Tab on supported maps. Drag to reorder. Automatic keeps each card on one side. Next item and Jungler default to the right.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(spacing: 5) {
                    ForEach(Array(cards.enumerated()), id: \.element) { index, card in
                        cardRow(card, index: index)
                    }
                }
            }.frame(height: 310)
            Divider()
            HStack {
                Picker("Preview", selection: $moment) {
                    Text("Tab").tag(OverlayMoment.tab)
                    Text("While dead").tag(OverlayMoment.dead)
                    Text("Shop").tag(OverlayMoment.shop)
                }.pickerStyle(.segmented)
                Button("Show for 5s", action: preview)
                    .disabled(model.previewLayout == nil || !model.canPreviewOverlays)
            }
            Text("Cards appear when the selected preset and game data allow them.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Suggested pins") {
                    var settings = model.coordinator.settings
                    settings.persistentCards = OverlayModule.recommended
                    settings.showJunglerLine = true
                    model.coordinator.updateSettings(settings)
                }
                Button("Reset this map", action: reset)
                Spacer()
                Button("Done") {
                    if let onDone { onDone() } else { dismiss() }
                }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
        .onChange(of: aram) { if model.overlayPreviewEndsAt != nil { preview() } }
        .onChange(of: moment) { if model.overlayPreviewEndsAt != nil { preview() } }
    }

    private func cardRow(_ card: OverlayModule, index: Int) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal").foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Button {
                var settings = model.coordinator.settings
                settings.togglePin(card)
                model.coordinator.updateSettings(settings)
                model.overlayChoicesChanged?(card)
            } label: {
                Image(systemName: model.coordinator.settings.isPinned(card) ? "pin.fill" : "pin")
            }
            .help("Toggle visibility without Tab")
            .accessibilityLabel("Keep \(card.title) visible")
            Text(LocalizedStringKey(card.title)).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            Picker("Position of \(card.title)", selection: placement(for: card)) {
                Text(card.automaticRail(anchor: model.coordinator.settings.overlayCorner) == .main
                     ? "Auto · Main" : "Auto · Other").tag(OverlayRail.automatic)
                Text("Main").tag(OverlayRail.main)
                Text("Opposite").tag(OverlayRail.opposite)
            }
            .labelsHidden().frame(width: 116)
            Button { move(card, to: index - 1) } label: { Image(systemName: "chevron.up") }
                .accessibilityLabel("Move \(card.title) up")
                .disabled(index == 0)
            Button { move(card, to: index + 1) } label: { Image(systemName: "chevron.down") }
                .accessibilityLabel("Move \(card.title) down")
                .disabled(index == cards.count - 1)
        }
        .controlSize(.small)
        .padding(7)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
        .draggable(card.rawValue)
        .dropDestination(for: String.self) { items, _ in
            guard let id = items.first, let item = OverlayModule(rawValue: id),
                  cards.contains(item), item != card else { return false }
            move(item, to: index)
            return true
        }
    }
}

struct HUDKeysEditor: View {
    let model:AppModel
    @State private var test = ""
    private var settings: AppSettings { model.coordinator.settings }

    var body: some View {
        DisclosureGroup("Shortcut list and test") {
            Text("Mark keys are optional. Avoid any binding used by League. Use the gear if a key is unavailable.")
                .font(.callout).fixedSize(horizontal:false,vertical:true)
            ForEach(HUDKeys.all.indices,id:\.self) { i in
                let key = HUDKeys.all[i]
                HStack {
                    Text(LocalizedStringKey(key.name))
                    Spacer()
                    if i >= 2 {
                        Picker("Modifiers", selection:Binding(get:{settings.modifier(for:key.name)},set:{ value in
                            var s = settings
                            s.markModifiers[key.name] = value
                            model.coordinator.updateSettings(s)
                        })) {
                            ForEach(HUDModifier.allCases,id:\.self) { Text(verbatim:$0.rawValue).tag($0) }
                        }.labelsHidden().frame(width:74)
                    }
                    Picker("Key",selection:Binding(get:{settings.shortcutKeys[key.name] ?? key.code},set:{ value in
                        var s = settings
                        s.shortcutKeys[key.name] = value
                        model.coordinator.updateSettings(s)
                    })) {
                        ForEach(HUDKeys.keys.indices,id:\.self) { j in
                            let item = HUDKeys.keys[j]
                            if i < 2 || !AppSettings.numbers.contains(item.code) { Text(verbatim:item.name).tag(item.code) }
                        }
                    }.labelsHidden().frame(width:86)
                }
            }
            let codes = HUDKeys.all.map { HUDKeys.label($0,settings) } + [settings.hudMenuShortcut.label]
            if Set(codes).count < codes.count {
                Text("Some shortcuts overlap. Assign a different key to each action.").foregroundStyle(.orange)
            }
            if !model.unregisteredKeys.isEmpty {
                GameLabel("Unavailable · " + model.unregisteredKeys.joined(separator:", ")).foregroundStyle(.orange)
            }
            ShortcutTest(settings:settings)
            if !model.lastControl.isEmpty { GameLabel("Last action · " + model.lastControl).font(.caption) }
        }.padding(.vertical,8)
    }
}

/// A focused local test surface. Never retain characters or send a command to League.
private struct ShortcutTest: NSViewRepresentable {
    let settings:AppSettings
    func makeNSView(context:Context) -> Field { Field(labelWithString:"") }
    func updateNSView(_ view:Field,context:Context) {
        view.settings = settings
        if view.stringValue.isEmpty { view.stringValue = "Click to test a shortcut" }
        view.textColor = .controlAccentColor
    }
    final class Field:NSTextField {
        var settings = AppSettings()
        override var acceptsFirstResponder:Bool { true }
        override func mouseDown(with event:NSEvent) {
            window?.makeFirstResponder(self)
            stringValue = "…"
        }
        override func keyDown(with event:NSEvent) {
            let mods = event.modifierFlags.intersection([.option,.control,.command,.shift])
            let flags = CGEventFlags(rawValue:UInt64(mods.rawValue))
            let menu = settings.hudMenuShortcut
            if event.keyCode == (menu == .commandOptionComma ? 43 : 5),
               menu.matches(command:mods.contains(.command),option:mods.contains(.option),
                            control:mods.contains(.control),shift:mods.contains(.shift)) {
                stringValue = "✓ " + menu.label
            } else if let key = HUDKeys.all.first(where:{ key in
                Int(event.keyCode) == (settings.shortcutKeys[key.name] ?? key.code) &&
                (["Scoreboard","Shop"].contains(key.name) ? mods.isEmpty : settings.modifier(for:key.name).flags == flags)
            }) { stringValue = "✓ " + key.name + " " + HUDKeys.label(key,settings) }
            else { stringValue = "—" }
        }
    }
}

struct MomentGrid: View {
    let model: AppModel
    let moments: [OverlayMoment] = [.alive,.shop,.dead,.tab]
    let labels = ["Lane","Shop","Death","Tab"]

    private func selection(_ card: OverlayModule, _ moment: OverlayMoment) -> Binding<Bool> {
        Binding(get: {
            model.coordinator.settings.isSelected(card, for: moment)
        }, set: { enabled in
            var s = model.coordinator.settings
            s.select(card, for: moment, enabled: enabled)
            model.coordinator.updateSettings(s)
            if moment == .alive { model.overlayChoicesChanged?(card) }
        })
    }

    var body: some View {
        DisclosureGroup("Cards by moment") {
            Text("Each view has its own cards. Lane shows all selected cards with data that fit at a readable size.")
                .font(.caption).fixedSize(horizontal: false, vertical: true)
            Grid(horizontalSpacing: 8, verticalSpacing: 6) {
                GridRow {
                    Text("Card").gridColumnAlignment(.leading)
                    ForEach(labels,id:\.self) { Text(LocalizedStringKey($0)) }
                }.font(.caption)
                ForEach(OverlayModule.allCases, id:\.self) { card in
                    GridRow {
                        Text(LocalizedStringKey(card.title)).font(.callout)
                        ForEach(moments.indices,id:\.self) { i in
                            Toggle(model.uiLocale.gameLabel(card.title) + " · " + model.uiLocale.gameLabel(labels[i]), isOn: selection(card,moments[i]))
                                .labelsHidden().toggleStyle(.checkbox)
                        }
                    }
                }
            }
        }.padding(.vertical,8)
    }
}
