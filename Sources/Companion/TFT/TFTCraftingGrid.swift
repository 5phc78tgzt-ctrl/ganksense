import SwiftUI
import CompanionCore

/// Each cell has the same result as its transpose. Both show the same selection.
struct TFTCraftingGrid: View {
    @Binding var selectedID: TFTRecipe.ID?
    @FocusState private var focusedCell: Cell?

    private struct Cell: Hashable {
        let row: Int
        let column: Int
    }

    private let components = TFTComponent.standard

    init(selectedID: Binding<TFTRecipe.ID?>) {
        _selectedID = selectedID
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                Image(systemName: "plus")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
                ForEach(components, id: \.self) { component in
                    heading(component)
                }
            }
            VStack(spacing: 4) {
                ForEach(components.indices, id: \.self) { row in
                    HStack(spacing: 4) {
                        heading(components[row])
                        ForEach(components.indices, id: \.self) { column in
                            if let recipe = TFTRecipeBook.recipe(components[row], components[column]) {
                                cell(recipe, row: row, column: column)
                            }
                        }
                    }
                }
            }
            .onMoveCommand(perform: move)
            Divider().padding(.vertical, 2)
            HStack(spacing: 8) {
                ForEach(TFTRecipeBook.special) { recipe in
                    Button { selectedID = recipe.id } label: {
                        VStack(spacing: 3) {
                            TFTItemIcon(name: recipe.name, size: 20)
                            Text(recipe.name).fontWeight(.medium)
                            Text(recipe.ingredients).font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(tile(recipe))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(recipe.pinText)
                    .accessibilityAddTraits(recipe.id == selectedID ? .isSelected : [])
                }
            }
            Text("Set-specific emblems are excluded. Recipes may change after this patch.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 2)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private func heading(_ component: TFTComponent) -> some View {
        VStack(spacing: 1) {
            TFTItemIcon(name: component.name, size: 19)
            Text(component.rawValue).font(.system(size: 10, weight: .semibold))
        }
            .frame(maxWidth: .infinity)
            .help(component.name)
            .accessibilityHidden(true)
    }

    private func cell(_ recipe: TFTRecipe, row: Int, column: Int) -> some View {
        Button { selectedID = recipe.id } label: {
            VStack(spacing: 1) {
                TFTItemIcon(name: recipe.name, size: 20)
                Text(recipe.cell).font(.system(size: 10, weight: .medium))
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
                .frame(maxWidth: .infinity, minHeight: 36, maxHeight: 40)
                .background(tile(recipe))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focused($focusedCell, equals: Cell(row: row, column: column))
        .help(recipe.pinText)
        .accessibilityLabel("\(components[row].name) plus \(components[column].name) makes \(recipe.name)")
        .accessibilityAddTraits(recipe.id == selectedID ? .isSelected : [])
    }

    private func tile(_ recipe: TFTRecipe) -> some View {
        let selected = recipe.id == selectedID
        let color = selected ? Color.accentColor : Color.primary
        let shape = RoundedRectangle(cornerRadius: 6)
        return shape.fill(color.opacity(selected ? 0.18 : 0.055))
            .overlay(shape.strokeBorder(color.opacity(selected ? 1 : 0.12), lineWidth: selected ? 2 : 1))
    }

    /// Keep focus and the full recipe preview in sync while navigating with arrow keys.
    private func move(_ direction: MoveCommandDirection) {
        guard let cell = focusedCell else { return }
        var row = cell.row
        var column = cell.column
        switch direction {
        case .left: column -= 1
        case .right: column += 1
        case .up: row -= 1
        case .down: row += 1
        @unknown default: return
        }
        guard components.indices.contains(row), components.indices.contains(column) else { return }
        focusedCell = Cell(row: row, column: column)
        selectedID = TFTRecipeBook.recipe(components[row], components[column])?.id
    }
}
