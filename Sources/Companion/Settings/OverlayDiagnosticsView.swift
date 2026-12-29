import AppKit
import SwiftUI
import CompanionCore

struct OverlayDiagnosticsView: View {
    let model: AppModel
    @State private var copied = false
    private var diagnostics: OverlayDiagnostics { model.overlayDiagnostics }
    private var canPreview: Bool {
        let c = model.coordinator
        return c.phase != .inGame && c.phase != .client(.champSelect)
    }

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
            HStack {
                Button(copied ? "Copied" : "Copy overlay activity") {
                    NSPasteboard.general.clearContents()
                    copied = NSPasteboard.general.setString(diagnostics.report, forType: .string)
                }
                .disabled(diagnostics.changes.isEmpty)
                .onChange(of: diagnostics.changes.first?.id) { copied = false }
                Spacer()
            }.padding(.vertical, 7)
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
                    Group {
                        Button("Death") { model.previewLayout?(false, .dead) }
                        Button("Tab") { model.previewLayout?(false, .tab) }
                        Button("ARAM") { model.previewLayout?(true, .tab) }
                    }
                    .disabled(!canPreview || model.previewLayout == nil)
                    Button(model.champSelectPreview ? "End draft" : "Draft") {
                        if model.champSelectPreview { model.endBannerDemo() } else { model.startBannerDemo() }
                    }
                    .disabled(!canPreview && !model.champSelectPreview)
                }
                .controlSize(.small)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 9)
        }
    }
}
