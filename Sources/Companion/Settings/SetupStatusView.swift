import SwiftUI
import AppKit
import UserNotifications
import CompanionCore

struct SetupStatusView: View {
    let model: AppModel
    @State private var notifications = "Checking"
    @State private var windowFound = false
    @State private var lastAnswer: Date?
    @State private var failed = false
    @State private var copied = false

    private var coordinator: Coordinator { model.coordinator }

    var body: some View {
        if !coordinator.settings.setupComplete {
            SettingsSection(header: "Get started") {
                SettingRow(title: "1. Overlay position") {
                    Picker("Position", selection: model.setting(\.overlayCorner)) {
                        Text("Upper right").tag(OverlayAnchor.rightUpper)
                        Text("Middle right").tag(OverlayAnchor.rightMiddle)
                        Text("Upper left").tag(OverlayAnchor.leftUpper)
                        Text("Top centre").tag(OverlayAnchor.topCenter)
                    }.labelsHidden().fixedSize()
                }
                SettingRow(title: "2. One goal") {
                    Picker("Goal", selection: Binding<GoalPreset?>(
                        get: { coordinator.settings.goal?.preset },
                        set: { choice in
                            coordinator.setGoal(choice.map { Goal(preset: $0, target: coordinator.settings.target(for: $0),
                                                                  minutes: coordinator.settings.minutes(for: $0)) })
                        }
                    )) {
                        Text("No goal").tag(GoalPreset?.none)
                        ForEach(GoalPreset.allCases, id: \.self) { Text($0.title).tag(GoalPreset?.some($0)) }
                    }.labelsHidden()
                }
                SettingRow(title: "3. Build source", hint: "OP.GG receives your champion, role and game mode. See Privacy for details.") {
                    HStack {
                        Button("Built-in") { finish(useOnline: false) }
                        Button("Use OP.GG") { finish(useOnline: true) }
                    }
                }
            }
        }
        SettingsSection(header: "Connection status") {
            SettingRow(title: "League client") { Text(coordinator.clientStatus.rawValue) }
            RowDivider()
            SettingRow(title: "Live game") {
                Text(coordinator.liveStatus == .connected && coordinator.snapshot == nil
                     ? "Unsupported · " + SetupStatus.displayMode(coordinator.currentMode)
                     : coordinator.liveStatus.rawValue)
            }
            RowDivider()
            SettingRow(title: "Overlay", hint: windowFound ? "Game window found" : "Game window not found") {
                Button("Show for 5 s") { model.showOverlayPreview?() }
                    .disabled(model.showOverlayPreview == nil || !model.canPreviewOverlays)
            }
            RowDivider()
            SettingRow(title: "OP.GG") {
                if !coordinator.settings.useOPGG { Text("Off") }
                else if failed { Text("Request failed · " + coordinator.buildStatus) }
                else if let lastAnswer { Text("Last reply \(lastAnswer, style: .relative) ago") }
                else { Text("No requests yet") }
            }
            RowDivider()
            SettingRow(title: "Notifications", hint: notifications) {
                Button("System Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
        }
        HStack {
            Button("Refresh") { Task { await refresh() } }
            Spacer()
            Button(copied ? "Copied" : "Copy diagnostics") {
                let text = SetupStatus.diagnostics(version: AppModel.appVersion ?? "dev",
                    os: ProcessInfo.processInfo.operatingSystemVersionString, client: coordinator.clientStatus,
                    live: coordinator.liveStatus, mode: coordinator.currentMode,
                    online: coordinator.settings.useOPGG, failed: failed, windowFound: windowFound)
                NSPasteboard.general.clearContents()
                copied = NSPasteboard.general.setString(text, forType: .string)
            }
        }
        .task { await refresh() }
    }

    private func finish(useOnline: Bool) {
        var settings = coordinator.settings
        settings.useOPGG = useOnline
        settings.setupComplete = true
        coordinator.updateSettings(settings)
    }

    private func refresh() async {
        copied = false
        windowFound = GameScreen.gameWindowBounds() != nil
        lastAnswer = await ProviderActivity.shared.lastAnswer
        failed = await ProviderActivity.shared.failed
        guard Bundle.main.bundleIdentifier != nil else { notifications = "Unavailable"; return }
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        switch status {
        case .authorized, .provisional: notifications = "Allowed"
        case .denied: notifications = "Off"
        default: notifications = "Not requested"
        }
    }
}
