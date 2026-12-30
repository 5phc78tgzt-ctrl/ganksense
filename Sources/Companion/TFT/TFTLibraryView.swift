import SwiftUI
import CompanionCore

/// An offline reference. Selecting, searching and editing never change the overlay.
struct TFTLibraryView: View {
    private enum Page: String, CaseIterable {
        case recipes = "Recipes", grid = "Grid", note = "My note"
    }

    private let currentPin: String
    private let onPin: (String) -> Void
    @State private var page: Page = .recipes
    @State private var query = ""
    @State private var selectedID: TFTRecipe.ID?
    @State private var note = ""
    @FocusState private var searchFocused: Bool

    init(currentPin: String = "", onPin: @escaping (String) -> Void) {
        self.currentPin = currentPin
        self.onPin = onPin
    }

    private var selected: TFTRecipe? { TFTRecipeBook.all.first { $0.id == selectedID } }
    private var pinText: String? {
        page == .note ? TFTReferenceNote.pinText(note) : selected?.pinText
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            Group {
                switch page {
                case .recipes: recipeList
                case .grid: ScrollView { TFTCraftingGrid(selectedID: $selectedID) }
                case .note: personalNote
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            footer
        }
        .frame(minWidth: 570, minHeight: 520)
        .background(Color(nsColor: .windowBackgroundColor))
        .onChange(of: page) { _, value in
            // Returning from the grid should reveal the selected recipe even after an earlier search.
            if value == .recipes, let selected, !TFTRecipeBook.search(query).contains(selected) {
                query = ""
            }
        }
        .background {
            Button("Find recipe") {
                page = .recipes
                searchFocused = true
            }
            .keyboardShortcut("f", modifiers: .command)
            .opacity(0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Label("TFT reference", systemImage: "books.vertical")
                    .font(.headline)
                Text(TFTRecipeBook.snapshot)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help("Offline snapshot. Later patches may change recipes.")
            }
            Spacer()
            Picker("Reference", selection: $page) {
                ForEach(Page.allCases, id: \.self) { tab in Text(tab.rawValue).tag(tab) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 252)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private var recipeList: some View {
        let results = TFTRecipeBook.search(query)
        return VStack(spacing: 10) {
            HStack(spacing: 10) {
                TextField("Search items or components, like Bow + Tear", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .focused($searchFocused)
                    .accessibilityLabel("Find an item or component pair")
                    .onSubmit { selectedID = results.first?.id }
                if !query.isEmpty {
                    Button { query = ""; searchFocused = true } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                    .help("Clear search")
                }
                Text("\(results.count) of \(TFTRecipeBook.all.count)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)

            if results.isEmpty {
                ContentUnavailableView("No matching recipe", systemImage: "magnifyingglass",
                    description: Text("Try an item name or two standard components. Set-specific emblems are excluded."))
            } else {
                List(results, selection: $selectedID) { recipe in
                    HStack(spacing: 12) {
                        TFTItemIcon(name: recipe.name, size: 28)
                        Text(recipe.name).fontWeight(.medium)
                        Spacer()
                        TFTItemIcon(name: recipe.first.name, size: 19)
                        Image(systemName: "plus").font(.caption2).accessibilityHidden(true)
                        TFTItemIcon(name: recipe.second.name, size: 19)
                        Text(recipe.ingredients).foregroundStyle(.secondary).frame(width: 106, alignment: .leading)
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                    .accessibilityElement(children: .combine)
                    .tag(recipe.id)
                }
                .listStyle(.inset)
            }
        }
        .onChange(of: query) { _, term in
            let matches = TFTRecipeBook.search(term)
            if matches.count == 1 { selectedID = matches.first?.id }
            else if !matches.contains(where: { $0.id == selectedID }) { selectedID = nil }
        }
    }

    private var personalNote: some View {
        let compact = TFTReferenceNote.compact(note)
        let limit = TFTReferenceNote.limit
        return VStack(alignment: .leading, spacing: 14) {
            Text("Team or trait reminder").font(.title3.weight(.semibold))
            Text("Write a short reference for the overlay. You choose the text and when to pin it.")
                .foregroundStyle(.secondary)
            TextField("Enter a comp, trait thresholds or your own reminder", text: $note, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(4...4)
                .accessibilityLabel("Personal TFT reference")
            HStack {
                if compact.count > limit {
                    Text("The note exceeds the \(limit)-character limit.")
                        .foregroundStyle(.red)
                }
                Spacer()
                Text("\(compact.count) / \(limit)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .font(.callout)
            if !compact.isEmpty {
                GroupBox("Overlay text") {
                    Text(verbatim: compact)
                        .lineLimit(4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(20)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if page != .note, let selected {
                TFTItemIcon(name: selected.name, size: 38)
            }
            VStack(alignment: .leading, spacing: 4) {
                if page == .note {
                    Text("Personal reference").fontWeight(.semibold)
                    Text("Pinning replaces the previous reference.")
                        .foregroundStyle(.secondary)
                } else if let selected {
                    Text(selected.name).fontWeight(.semibold)
                    Text("\(selected.first.name) + \(selected.second.name)")
                        .foregroundStyle(.secondary)
                } else {
                    Text("Choose a recipe").fontWeight(.semibold)
                    Text("Standard items and Tactician items only.")
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(2)
            Spacer()
            if let pinText, pinText == currentPin {
                Label("Pinned", systemImage: "checkmark")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Button {
                guard let text = pinText else { return }
                onPin(text)
            } label: {
                Label(page == .note ? "Pin note" : "Pin recipe", systemImage: "pin.fill")
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.return, modifiers: .command)
            .help("Replace the overlay reference (⌘ Return)")
            .disabled(pinText == nil)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }
}
