import SwiftUI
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
