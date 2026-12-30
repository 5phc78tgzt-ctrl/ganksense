import AppKit
import SwiftUI
import CompanionCore

@MainActor @Observable
final class TFTBook {
    var decks = [TFTDeck]()
    var selected: TFTDeck?
    var alternatives = [String:[String]]()
    var carriers = [String]()
    var cells = [String]()
    var filters = TFTPreferences()
    var page = 0
    var loading = false
    var message = ""
    var historyError = false
    var history: TFTArchive
    private var recorded: Int64?
    private var matchID: Int64?
    private var matchDeck: TFTDeck?
    private var matchCatalog: TFTCatalog?
    private let file: URL?
    private let provider: OPGGClient
    @ObservationIgnored private var request: Task<Void,Never>?

    init(directory: URL?) {
        file = directory?.appendingPathComponent("tft-meta-v1.json")
        provider = OPGGClient(cacheDir:directory ?? FileManager.default.temporaryDirectory,patch:"tft",timeout:15)
        history = TFTArchive(directory: directory == nil ? nil : Store.defaultDirectory)
    }

    func stop() {
        request?.cancel()
        request = nil
        loading = false
    }

    func reset() {
        stop()
        decks = []
        filters = TFTPreferences()
        select(nil)
        message = ""
    }

    func select(_ deck: TFTDeck?) {
        stop()
        selected = deck
        page = 0
        alternatives = [:]
        carriers = []
        cells = deck?.formation ?? []
    }

    func observe(_ state: TFTState, catalog: TFTCatalog?) {
        if let game = state.gameID, matchID != game, [.gameStart,.inProgress,.reconnect].contains(state.phase) {
            matchID = game
            matchDeck = selected
            matchCatalog = catalog
            page = 0
        }
        guard let result = state.lastResult, recorded != result.gameId else { return }
        recorded = result.gameId
        do {
            try history.record(result,deck:matchID == result.gameId ? matchDeck : nil,
                               catalog:matchID == result.gameId ? matchCatalog : nil)
        } catch { historyError = true }
    }

    func erase() {
        do { try history.clear(); historyError = false }
        catch { historyError = true }
    }

    func fetch(_ model: AppModel, refresh: Bool = false, details: TFTDeck? = nil, item: String? = nil) {
        let reference = model.tftReference
        guard model.coordinator.settings.useOPGG, !reference.locked, let catalog = reference.catalog else { return }
        guard catalog.itemNames != nil else {
            message = "Refresh Set data first to match OP.GG item IDs."
            return
        }
        stop()
        loading = true
        message = ""
        request = Task { [weak self,weak model] in
            guard let self, let model else { return }
            @MainActor func valid() -> Bool {
                !Task.isCancelled && model.coordinator.settings.useOPGG && !reference.locked &&
                reference.catalog == catalog && model.coordinator.tft.phase != .inProgress
            }
            defer { if !Task.isCancelled { self.loading = false; self.request = nil } }
            guard valid() else { return }
            if let item {
                let rows = await provider.tftCarriers(item,catalog:catalog)
                guard valid() else { return }
                carriers = Array((rows ?? []).prefix(8))
                if carriers.isEmpty { message = "No verified holders returned." }
            } else if let details {
                for member in details.core {
                    guard valid(), selected?.id == details.id else { return }
                    if alternatives[member.unit.id] != nil { continue }
                    let groups = await provider.tftAlternatives(member.unit.id,catalog:catalog)
                    guard valid(), selected?.id == details.id else { return }
                    let original = member.items.joined(separator:" + ")
                    alternatives[member.unit.id] = Array((groups ?? []).filter { $0 != original }.prefix(2))
                }
                if alternatives.values.allSatisfy(\.isEmpty) { message = "No verified alternative triples returned." }
            } else {
                let response = await provider.tftDecks(catalog,file:file,refresh:refresh)
                guard valid() else { return }
                guard let response else { message = "No matching decks returned. Check Set data and retry."; return }
                decks = response
                if let selected, !selected.isExample, !decks.contains(selected) { select(nil) }
            }
        }
    }
}

struct TFTPortrait: View {
    let unit: TFTCatalog.Unit
    var size: CGFloat = 32
    @Environment(\.tftArtwork) private var artwork
    var body: some View {
        let color: Color = [.secondary,.green,.blue,.purple,.orange][max(0,min(4,unit.cost-1))]
        ZStack {
            if let image = artwork?.images[unit.id] {
                Image(nsImage:image).resizable().scaledToFill()
            } else {
                color.opacity(0.14)
                Text(String(unit.name.prefix(2))).font(.caption.bold())
            }
        }
        .frame(width:size,height:size).clipShape(RoundedRectangle(cornerRadius:6))
        .overlay(RoundedRectangle(cornerRadius:6).stroke(color,lineWidth:1.5))
        .help(unit.name).accessibilityLabel(unit.name)
    }
}

struct TFTDeckRow: View {
    let deck: TFTDeck
    var body: some View {
        HStack(spacing:12) {
            Text(deck.tier).font(.title2.bold()).frame(minWidth:32).foregroundStyle(.teal)
            VStack(alignment:.leading,spacing:4) {
                Text(deck.name).font(.headline)
                if deck.isExample {
                    Text("Local example · no placement data").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Avg. \(deck.average, specifier:"%.2f")  ·  \(deck.sample) games  ·  \(deck.patch)").font(.callout)
                    if deck.small { Label("Small sample",systemImage:"exclamationmark.triangle").font(.caption).foregroundStyle(.orange) }
                }
            }
            Spacer()
            ForEach(deck.core.prefix(4)) { member in
                VStack(spacing:2) {
                    TFTPortrait(unit:member.unit)
                    Text(String(repeating:"★",count:member.stars)).font(.caption2).foregroundStyle(.orange)
                    TFTStrip(names:member.items,size:15)
                }
            }
        }.padding(12).background(.quaternary.opacity(0.5),in:RoundedRectangle(cornerRadius:12))
    }
}

struct TFTCompsView: View {
    let model: AppModel
    @State private var tier = ""
    @State private var search = ""
    @State private var favorites = false
    @State private var expanded = false
    private func favoriteKey(_ deck:TFTDeck) -> String {
        String(model.tftReference.catalog?.sourceSet ?? 0) + "/" + deck.id
    }
    private func choose(_ deck:TFTDeck) {
        let ref = model.tftReference
        guard !ref.locked else { return }
        book.select(deck)
        ref.enabled = true
        if !deck.isExample, model.coordinator.settings.useOPGG { book.fetch(model,details:deck) }
    }
    private var exact:[TFTDeck] {
        guard let c = model.tftReference.catalog else { return [] }
        return book.filters.matches(book.decks,catalog:c)
    }
    private var choices:[TFTDeck] {
        if !exact.isEmpty { return exact }
        guard let c = model.tftReference.catalog else { return [] }
        return book.filters.matches(book.decks,catalog:c,alternatives:true)
    }
    private var book: TFTBook { model.tftReference.book }
    private var filtered: [TFTDeck] {
        choices.filter { deck in
            (tier.isEmpty || deck.tier == tier) && (!favorites || model.coordinator.settings.tftFavorites.contains(favoriteKey(deck))) &&
            (search.isEmpty || ([deck.name] + deck.traits + deck.units.map(\.name)).joined(separator:" ").localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            if let deck = book.selected {
                if !model.tftReference.locked {
                    HStack {
                        Button("All comps") { book.select(nil); model.tftReference.enabled = false }
                        Button("Item alternatives") { book.fetch(model,details:deck) }
                            .disabled(!model.coordinator.settings.useOPGG || book.loading)
                        Spacer()
                    }
                }
                ScrollView { TFTDetail(book:book,deck:deck,editable:!model.tftReference.locked) }
            } else if model.tftReference.locked {
                ContentUnavailableView("No saved comp",systemImage:"square.grid.3x3",description:Text("Select a comp before the match."))
            } else {
                if let catalog = model.tftReference.catalog {
                    @Bindable var planner = book
                    DisclosureGroup("Build by champions and traits",isExpanded:$expanded) {
                        TFTBuilderView(model:model,catalog:catalog,query:$planner.filters,choose:choose)
                    }
                }
                HStack {
                    TextField("Comp, trait or unit",text:$search).textFieldStyle(.roundedBorder)
                    Picker("Tier",selection:$tier) {
                        Text("All").tag("")
                        ForEach(Set(book.decks.map(\.tier)).sorted(),id:\.self) { Text($0).tag($0) }
                    }.frame(width:110)
                    Toggle("Favorites",isOn:$favorites)
                }
                if model.coordinator.settings.useOPGG {
                    HStack {
                        if let first = book.decks.first { Text(first.patch + " · " + first.date).font(.caption) }
                        if model.tftReference.refreshing { ProgressView().controlSize(.small) }
                        Button("Refresh") { book.fetch(model,refresh:true) }
                        Text("OP.GG · public decks · cached for 24 hours").font(.caption)
                    }.disabled(book.loading)
                } else { Text("Enable Use OP.GG builds in Settings to fetch public comps.") }
                if exact.isEmpty && !book.decks.isEmpty {
                    GameLabel(choices.isEmpty ? "No matches" : "Partial matches · some selections are missing").foregroundStyle(.orange)
                }
                if book.decks.isEmpty && !book.loading {
                    ContentUnavailableView("Choose a pre-game plan",systemImage:"square.grid.3x3",
                        description:Text("The catalog and comps load automatically when enabled. You can also build a local example."))
                }
                ScrollView {
                    LazyVStack {
                        ForEach(filtered) { deck in
                            HStack {
                                Button {
                                    var s = model.coordinator.settings
                                    let key = favoriteKey(deck)
                                    if !s.tftFavorites.insert(key).inserted { s.tftFavorites.remove(key) }
                                    model.coordinator.updateSettings(s)
                                } label: { Image(systemName:model.coordinator.settings.tftFavorites.contains(favoriteKey(deck)) ? "star.fill":"star") }
                                .accessibilityLabel("Favorite " + deck.name)
                                Button { choose(deck) } label: { TFTDeckRow(deck:deck) }.buttonStyle(.plain)
                            }
                        }
                    }
                }.frame(minHeight:220)
            }
            if book.loading { ProgressView().controlSize(.small) }
            if !book.message.isEmpty { GameLabel(book.message).font(.callout).foregroundStyle(.secondary) }
        }.padding(14).frame(minHeight:480)
    }
}

struct TFTDetail: View {
    let book: TFTBook
    let deck: TFTDeck
    let editable: Bool
    @State private var source: Int?
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            TFTDeckRow(deck:deck)
            Text([deck.isExample ? "Local" : "OP.GG",deck.patch,deck.rank,deck.date].filter { !$0.isEmpty }.joined(separator:" · ")).font(.caption)
            LazyVGrid(columns:[GridItem(.adaptive(minimum:148),alignment:.leading)],alignment:.leading) {
                ForEach(deck.traits,id:\.self) { trait in
                    HStack(spacing:4) {
                        TFTBadgeImage(key:"trait:" + trait.split(separator:" ").dropLast().joined(separator:" "))
                        Text(trait).font(.callout)
                    }
                }
            }
            GameLabel(deck.plan).font(.headline)
            GameLabel("Carousel · " + deck.carousel.joined(separator:"  ·  "))
            Divider()
            HStack(alignment:.top,spacing:20) {
                VStack(alignment:.leading,spacing:6) {
                    Text("Endboard by cost").font(.headline)
                    ForEach(deck.shopping) { member in
                        HStack {
                            TFTPortrait(unit:member.unit,size:24)
                            Text("\(member.unit.cost)g  " + member.title).fontWeight(member.core ? .bold:.regular)
                            if member.core { Image(systemName:"scope").foregroundStyle(.teal) }
                        }
                    }
                }
                VStack(alignment:.leading,spacing:6) {
                    Text("Core items").font(.headline)
                    ForEach(deck.core) { member in
                        Text(member.name).bold()
                        ForEach(Array(member.recipes.enumerated()),id:\.offset) { i, line in
                            HStack {
                                TFTItemIcon(name:member.items[i],size:23)
                                Text(line).font(.callout)
                                if line.contains(" · ") {
                                    TFTStrip(names:(line.components(separatedBy:" · ").last ?? "").components(separatedBy:" + "),size:16)
                                }
                            }
                        }
                        ForEach(Array((book.alternatives[member.unit.id] ?? []).enumerated()),id:\.offset) { _, line in
                            HStack {
                                TFTStrip(names:line.components(separatedBy:" + "))
                                GameLabel("Or · " + line).font(.callout).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            let backup = deck.alternatives(in:book.decks)
            if !backup.isEmpty { Text("Plan B · " + backup.joined(separator:" / ")).font(.headline) }
            GameLabel(editable ? "Example formation · select two cells to swap" : "Formation · front to back").font(.headline)
            TFTCompGrid(deck:deck,cells:book.cells,source:source,compact:false) { index in
                guard editable else { return }
                if let source { book.cells.swapAt(source,index); self.source = nil }
                else { source = index }
            }.disabled(!editable)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}

struct TFTCompGrid: View {
    let deck:TFTDeck
    let cells: [String]
    let source: Int?
    let compact: Bool
    let move: (Int) -> Void
    var body: some View {
        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:3),count:7),spacing:3) {
            ForEach(cells.indices,id:\.self) { i in
                let label = cells[i]
                let matches = deck.units.filter { $0.name == label }
                let index = cells.prefix(i).filter { $0 == label }.count
                VStack(spacing:1) {
                    if matches.indices.contains(index) {
                        let member = matches[index]
                        TFTPortrait(unit:member.unit,size:compact ? 20:29)
                        if !compact { Text(member.name).font(.caption).lineLimit(1) }
                        TFTStrip(names:member.items,size:compact ? 8:14)
                    } else { Text("·") }
                }.frame(maxWidth:.infinity,minHeight:compact ? 35:65)
                    .background(Color.teal.opacity(source == i ? 0.6 : label.isEmpty ? 0.06 : 0.22),in:RoundedRectangle(cornerRadius:5))
                    .contentShape(Rectangle()).onTapGesture { move(i) }.help(label)
            }
        }
    }
}

struct TFTCompactDeck: View {
    let deck: TFTDeck
    let book: TFTBook
    var body: some View {
        VStack(alignment:.leading,spacing:7) {
            HStack {
                Text(deck.name).font(.headline).lineLimit(1)
                Spacer()
                ForEach(deck.core.prefix(3)) { TFTPortrait(unit:$0.unit,size:22) }
            }
            if book.page > 0 {
                Divider()
                GameLabel(["","Board","Items","Plan","Formation"][book.page]).font(.caption.bold()).foregroundStyle(.mint)
                switch book.page {
                case 1:
                    ForEach(deck.shopping) { member in
                        HStack(spacing:4) {
                            TFTPortrait(unit:member.unit,size:18)
                            Text("\(member.unit.cost)g · " + member.title).fontWeight(member.core ? .bold:.regular)
                            Spacer()
                            TFTStrip(names:member.items,size:14)
                        }
                    }
                case 2:
                    ForEach(deck.core) { member in
                        HStack {
                            TFTPortrait(unit:member.unit,size:21)
                            Text(member.name).bold()
                            Spacer()
                            TFTStrip(names:member.items,size:20)
                        }
                        Text(member.items.joined(separator:" · ")).fixedSize(horizontal:false,vertical:true)
                    }
                case 3:
                    GameLabel(deck.plan)
                    TFTStrip(names:deck.carousel.prefix(9).map { $0.components(separatedBy:" ×").first ?? "" })
                    Text(deck.carousel.joined(separator:" · ")).fixedSize(horizontal:false,vertical:true)
                    Text(deck.traits.joined(separator:" · ")).foregroundStyle(.mint)
                default:
                    TFTCompGrid(deck:deck,cells:book.cells,source:nil,compact:true) { _ in }
                }
            }
        }
        .font(.system(size:12)).foregroundStyle(.white).padding(12)
        .frame(width:260,alignment:.leading)
        .background(Color(red:0.045,green:0.096,blue:0.14).opacity(0.95),in:RoundedRectangle(cornerRadius:12))
        .overlay(RoundedRectangle(cornerRadius:12).stroke(Color.mint.opacity(0.5)))
        .allowsHitTesting(false)
    }
}

struct TFTResultsView: View {
    let book: TFTBook
    var catalog:TFTCatalog?
    @State private var confirm = false
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text("Your finishes").font(.title2.bold())
                Spacer()
                Button("Delete results",role:.destructive) { confirm = true }
                    .confirmationDialog("Delete all saved TFT results?",isPresented:$confirm) {
                        Button("Delete",role:.destructive) { book.erase() }
                    }
            }
            if book.historyError { Text("Couldn’t update the local results file.").foregroundStyle(.orange) }
            if book.history.matches.isEmpty {
                ContentUnavailableView("No saved finishes",systemImage:"flag.checkered",
                    description:Text("Results require a confirmed game ID and local placement from the League client."))
            }
            List {
                ForEach(book.history.summary) { row in
                    Text("\(row.name) · \(row.count) games · Avg. \(row.average,specifier:"%.2f") · Top 4 \(row.top4,format:.percent)")
                        .font(.headline)
                }
                ForEach(book.history.matches) { row in
                    DisclosureGroup {
                        if row.board.isEmpty { Text("Final board unavailable") }
                        ForEach(Array(row.board.enumerated()),id:\.offset) { _, piece in
                            let parts = piece.components(separatedBy:" · ")
                            HStack {
                                if catalog?.sourceSet == row.set, let unit = catalog?.units.first(where: { $0.name == parts.first }) {
                                    TFTPortrait(unit:unit,size:21)
                                    TFTStrip(names:parts.dropFirst().filter { !$0.hasPrefix("★") })
                                }
                                Text(piece)
                            }
                        }
                        if !row.missing.isEmpty { Text("Missing from plan · " + row.missing.joined(separator:", ")).bold() }
                    } label: {
                        Text("#\(row.place) · \(row.name ?? "No comp") · \(row.patch ?? "Patch unknown") · \(row.date.formatted())")
                    }
                }
            }.frame(minHeight:340)
        }.padding(16)
    }
}

struct TFTPracticeTiles: View {
    @Bindable var reference: TFTReference
    @State private var stars = 1
    @State private var search = ""
    var body: some View {
        VStack(alignment:.leading) {
            Text("Practice board").bold()
            Text(reference.plan.board.isEmpty ? "No units selected" : reference.plan.board)
            HStack {
                Stepper("\(stars) ★",value:$stars,in:1...3)
                Button("Undo") {
                    reference.plan.board = TFTPlan.names(reference.plan.board).dropLast().joined(separator:", ")
                }.disabled(reference.plan.board.isEmpty)
            }
            TextField("Filter units",text:$search)
            let units = (reference.catalog?.units ?? []).filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
            ScrollView {
                LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:3)) {
                    ForEach(units) { unit in
                        Button {
                            let name = unit.name + (stars == 1 ? "" : "*\(stars)")
                            if let text = TFTPlan.appending(name,to:reference.plan.board) { reference.plan.board = text }
                        } label: {
                            VStack {
                                TFTPortrait(unit:unit)
                                Text(unit.name).font(.caption).lineLimit(1)
                            }
                        }.buttonStyle(.plain)
                    }
                }
            }.frame(height:158)
        }
    }
}

#if DEBUG
@MainActor
func renderTFTChecks(_ capture: HUDCapture) throws {
    let json = """
    {"metadata":{"patch":"19.2","lobbyRank":"Fixture"},"data":[
        {"id":"example","name":{"en_US":"Example · K/DA"},"stat":{"opTier":"S","label":{"compsCount":800,"avgPlacement":4.3}},
        "units":[{"key":"DA_19_Ahri","tier":2,"items":["Spear of Shojin","Blue Buff"],"isCore":true},
        {"key":"DA_Jax19","tier":3,"items":["Bramble Vest"],"isCore":true},
        {"key":"DA_AkaliKDA19","tier":2,"items":[],"isCore":false}]}]}
    """
    guard let catalog = TFTCatalog.bundled, let deck = try TFTDeck.decode(json,catalog:catalog).first else {
        throw CocoaError(.fileReadCorruptFile)
    }
    let book = TFTBook(directory:nil)
    book.select(deck)
    book.page = 2
    try capture.write("comp-list") {
        VStack(alignment:.leading) {
            Text("Comps").font(.title.bold())
            TFTDeckRow(deck:deck)
        }.padding().frame(width:740).background(.background)
    }
    try capture.write("comp-detail") {
        TFTDetail(book:book,deck:deck,editable:true).padding(20).frame(width:820).background(.background)
    }
    try capture.write("tft-overlay") {
        TFTCompactDeck(deck:deck,book:book).frame(width:capture.size.width - 320,alignment:.trailing)
    }
}
#endif
