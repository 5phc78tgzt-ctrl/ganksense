import SwiftUI
import AppKit
import CompanionCore

struct PopoverView: View {
    let model: AppModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openSettings) private var openSettings

    private var coordinator: Coordinator { model.coordinator }

    var body: some View {
        GlassEffectContainer(spacing: 10) {
            VStack(alignment: .leading, spacing: 10) {
                header
                if !coordinator.waitingForPlayer, coordinator.phase == .inGame || coordinator.currentMode != nil {
                    Text(coordinator.buildStatus).font(.caption).foregroundStyle(.secondary)
                }
                ForEach(StorageIssue.allCases.filter { coordinator.storageIssues.contains($0) }, id: \.self) { issue in
                    Label(issue.rawValue, systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let version = model.availableUpdate, coordinator.phase != .inGame {
                    GlassSection { UpdateRow(model: model, version: version) }
                }
                section
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
                TFTMenuButton(model: model)
            }
        }
        .padding(12)
        .frame(width: 300)
        // menu bar windows never become key; without this every control draws in the dimmed inactive style.
        .environment(\.controlActiveState, .key)
        .environment(\.locale,model.uiLocale)
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.22, dampingFraction: 1.0),
                   value: coordinator.phase)
    }

    private var header: some View {
        HStack(alignment: .capCenter, spacing: 8) {
            Text(AppInfo.name)
                .font(.headline)
                .capCentered(style: .headline)
            Spacer(minLength: 8)
            StatusPill(text: coordinator.tft.active ? "TFT" : Self.statusText(model.inChampSelect ? .client(.champSelect) : coordinator.phase, demo: model.isDemo),
                       live: coordinator.phase == .inGame)
            Button { model.openCompanion?() } label: {
                Image(systemName: "display").font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.secondaryText).frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help("Companion window")
            .accessibilityLabel("Companion window")
            Button { model.openHistory?() } label: {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.secondaryText)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Game history")
            .accessibilityLabel("Game history")
            Button(action: showSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.secondaryText)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Settings")
            .accessibilityLabel("Settings")
        }
        // ⌘, and ⌘q while the popover is open.
        .background {
            Group {
                Button("", action: showSettings).keyboardShortcut(",", modifiers: .command)
                Button("") { NSApp.terminate(nil) }.keyboardShortcut("q", modifiers: .command)
            }
            .opacity(0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .popoverRow()
        .padding(.horizontal, 4)
    }

    @ViewBuilder private var section: some View {
        if let phase = coordinator.tft.phase {
            GlassSection {
                Text(phase == .inProgress ? "TFT in progress" : "TFT · " + Self.statusText(.client(phase), demo: false))
                if let rank = coordinator.tft.lastResult?.placement {
                    Text("Last confirmed finish   #\(rank)").foregroundStyle(.secondary)
                }
            }
        } else {
            leagueSection
        }
    }

    @ViewBuilder private var leagueSection: some View {
        switch coordinator.phase {
        case .asleep:
            AsleepSection(model: model).id("asleep")
        case .client, .postGame:
            ClientSection(model: model).id("client")
        case .inGame:
            InGameSection(model: model).id("inGame")
        }
    }

    private func showSettings() {
        if let open = model.openSettings {
            open()
        } else {
            NSApp.activate()
            openSettings()
        }
    }

    static func statusText(_ phase: AppPhase, demo: Bool) -> String {
        let base: String = switch phase {
        case .asleep: "League closed"
        case .inGame: "In game"
        case .postGame: "Game finished"
        case .client(let p):
            switch p {
            case .lobby, .none, .unknown: "In client"
            case .matchmaking: "In queue"
            case .readyCheck: "Match found"
            case .champSelect: "Champ select"
            case .gameStart, .inProgress: "Loading game"
            case .reconnect: "Reconnecting"
            case .waitingForStats, .preEndOfGame, .endOfGame: "Game finished"
            }
        }
        return demo ? "Demo · \(base)" : base
    }
}

