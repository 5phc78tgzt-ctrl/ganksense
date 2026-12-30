import SwiftUI
import CoreGraphics
import CompanionCore

struct OverlayDiagnosticsView: View {
    let model: AppModel
    private var diagnostics: OverlayDiagnostics { model.overlayDiagnostics }
    private var canPreview: Bool { model.canPreviewOverlays }

    var body: some View {
        SettingsSection(header: "Overlay activity",
                        footer: "Opening Settings can hide the game overlay. Recent changes show what happened before you switched apps. Only the last 30 changes are kept until quit.") {
            ForEach(OverlayDiagnostics.Surface.allCases, id: \.self) { surface in
                VStack(alignment: .leading, spacing: 3) {
                    Text(surface.rawValue).fontWeight(.medium)
                    Text(diagnostics.current[surface] ?? "Waiting for the first check")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 7)
                RowDivider()
            }
            LabeledContent("Last scoreboard key") {
                if let time = model.lastTab { Text(time, style: .time) }
                else { Text("No press detected") }
            }.padding(.vertical, 8)
            RowDivider()
            LabeledContent("Last shopping view request") {
                if let last = model.lastShop {
                    HStack {
                        Text(LocalizedStringKey(last.source.rawValue))
                        Text(last.date, style: .time)
                    }
                } else { Text("None yet") }
            }.padding(.vertical, 8)
            if model.coordinator.settings.showShopOverlay && !CGPreflightListenEventAccess() {
                Text("If the key is missed, try holding it briefly or check Input Monitoring in macOS Privacy & Security. You can also use Shop now in the HUD menu.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 8)
            }
            RowDivider()
            if !diagnostics.cards.isEmpty {
                DisclosureGroup(model.coordinator.uiLanguage == "de" ? "Karten nach Ansicht" : "Cards by view") {
                    ForEach(diagnostics.cards, id: \.date) { entry in
                        CardDecisionList(entry: entry, german: model.coordinator.uiLanguage == "de")
                    }
                }.padding(.vertical, 9)
                RowDivider()
            }
            DisclosureGroup("Recent changes") {
                ForEach(diagnostics.changes) { change in
                    Text(change.line)
                        .font(.caption).monospacedDigit().textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 3)
                }
            }.padding(.vertical, 9)
            RowDivider()
            VStack(alignment: .leading, spacing: 6) {
                Text(canPreview ? "Preview with sample data" : "Previews available outside a draft or game")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Death") { model.previewLayout?(false, .dead) }
                    Button("Shop") { model.previewLayout?(false, .shop) }
                    Button("Tab") { model.previewLayout?(false, .tab) }
                    Button("ARAM") { model.previewLayout?(true, .tab) }
                    Button(model.champSelectPreview ? "End draft" : "Draft") {
                        if model.champSelectPreview { model.endBannerDemo() } else { model.startBannerDemo() }
                    }
                    Button("TFT pin") { model.previewTFTPin?() }
                }
                .controlSize(.small)
                .disabled(!canPreview)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 9)
        }
    }
}

private struct CardDecisionList: View {
    let entry: OverlayDiagnostics.CardEntry
    let german: Bool

    var body: some View {
        DisclosureGroup {
            ForEach(OverlayModule.allCases, id: \.self) { card in
                if let reason = entry.snapshot.reasons[card] {
                    LabeledContent {
                        Text(verbatim: german ? reason.german : reason.rawValue)
                            .fixedSize(horizontal: false, vertical: true)
                    } label: {
                        Text(LocalizedStringKey(card.title))
                    }.font(.caption).padding(.vertical, 2)
                }
            }
        } label: {
            HStack {
                Text(entry.snapshot.title(german: german))
                Text(entry.date, style: .time).foregroundStyle(.secondary)
            }
        }.padding(.vertical, 4)
    }
}
