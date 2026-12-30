import SwiftUI
import CompanionCore

/// A scratch board, independent of the client. A move changes only the sketch shared by the two windows.
struct TFTFormation: View {
    @Bindable var reference: TFTReference
    @State private var selected: Int?

    var body: some View {
        let units = TFTPlan.names(reference.plan.board)
        return VStack(spacing: 8) {
            HStack {
                Text("Front · facing opponent").font(.headline)
                Spacer()
                Text("\(units.count) units · level \(reference.plan.level)")
                    .foregroundStyle(.secondary)
                Button("Reset layout") {
                    selected = nil
                    reference.formation = Array(0..<28)
                }
            }
            if units.isEmpty {
                ContentUnavailableView("Add units under Team", systemImage: "square.grid.3x3",
                    description: Text("Use the Board field or add units from Set data to sketch a formation."))
            } else {
                ForEach(0..<4, id: \.self) { row in
                    HStack(spacing: 5) {
                        ForEach(0..<7, id: \.self) { column in
                            tile(row * 7 + column, units)
                        }
                    }
                    .padding(row.isMultiple(of: 2) ? .trailing : .leading, 32)
                }
                HStack {
                    Text("Back").font(.headline)
                    Spacer()
                    Text(selected == nil ? "Select a unit, then a cell to move or swap." : "Choose a destination or click again to cancel.")
                }
                Text("The initial layout follows your Board list. Editing a name changes that slot. Moves affect this sketch only.")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
        }
        .padding(.vertical, 12)
        .onChange(of: reference.formation) { _, _ in selected = nil }
        .onChange(of: reference.plan.board) { _, _ in selected = nil }
    }

    private func tile(_ index: Int, _ units: [String]) -> some View {
        let entry = reference.formation[index]
        let label = entry < units.count ? units[entry] : ""
        let chosen = selected == index
        let color = label.isEmpty ? Color.secondary : Color.accentColor
        return Button {
            if let source = selected {
                selected = nil
                if source != index { reference.formation.swapAt(source, index) }
            } else if !label.isEmpty {
                selected = index
            }
        } label: {
            Text(verbatim: label.isEmpty ? "·" : label)
                .font(.callout.weight(.medium))
                .lineLimit(2)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44)
                .background(color.opacity(chosen ? 0.32 : 0.10), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(color.opacity(chosen ? 1 : 0.35), lineWidth: chosen ? 2 : 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(selected == nil && label.isEmpty)
        .accessibilityLabel("Row \(index / 7 + 1), column \(index % 7 + 1), \(label.isEmpty ? "empty" : label)")
        .help(label.isEmpty ? "Empty cell" : label)
    }
}
