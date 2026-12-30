import SwiftUI
import CompanionCore

struct TFTBuilderView:View {
    let model:AppModel
    let catalog:TFTCatalog
    @Binding var query:TFTPreferences
    let choose:(TFTDeck)->Void
    @State private var term = ""
    @State private var tab = 0
    @State private var saveName = ""
    private var book:TFTBook { model.tftReference.book }
    private var units:[TFTCatalog.Unit] { catalog.units.filter { query.required.contains($0.id) } }
    private var saved:[String:TFTPreferences] { model.coordinator.settings.tftSaved }
    private var prefix:String { "\(catalog.sourceSet ?? 0)/" }
    private func persist(_ name:String,_ value:TFTPreferences?) {
        guard !model.tftReference.locked else { return }
        var settings = model.coordinator.settings
        settings.tftSaved[name] = value
        model.coordinator.updateSettings(settings)
        saveName = ""
    }

    var body:some View {
        VStack(alignment:.leading,spacing:9) {
            HStack {
                Picker("Plan",selection:$tab) {
                    Text("Champions").tag(0)
                    Text("Traits").tag(1)
                    Text("Items").tag(2)
                    Text("My plans").tag(3)
                }.pickerStyle(.segmented).labelsHidden()
                Button("Reset") { query = TFTPreferences(); term = "" }
            }
            if tab < 2 { TextField("Filter units or traits",text:$term).textFieldStyle(.roundedBorder) }
            ScrollView {
                if tab == 0 { roster }
                else if tab == 1 { traits }
                else if tab == 2 { equipment }
                else { library }
            }.frame(height:185)
            if !query.required.isEmpty || !query.traits.isEmpty {
                Text((units.map(\.name) + query.traits.sorted()).joined(separator:"  ·  ")).bold().lineLimit(2)
                let partners = query.partners(book.decks,catalog:catalog)
                if !partners.isEmpty {
                    GameLabel("Shared traits · " + partners.joined(separator:"   ")).font(.caption)
                }
                HStack {
                    Toggle("Fill team",isOn:$query.fill)
                    Stepper("\(query.slots) slots",value:$query.slots,in:1...10)
                    Spacer()
                    if let deck = query.example(catalog:catalog) {
                        Button("Use example") { choose(deck) }
                    } else { Text("Check team size and filters").foregroundStyle(.orange) }
                }
            }
            HStack {
                filter("Tempo",$query.tempo,["Reroll","Fast 8","Fast 9"])
                filter("Damage",$query.damage,["AD","AP","Mixed"])
                filter("Cost",$query.budget,["Budget","Legendary"])
                filter("Difficulty",$query.difficulty,["Simple","Advanced"])
            }.controlSize(.small)
        }
    }

    private func filter(_ title:LocalizedStringKey,_ value:Binding<String>,_ choices:[String]) -> some View {
        Picker(title,selection:value) {
            Text("All").tag("")
            ForEach(choices,id:\.self) { Text(LocalizedStringKey($0)).tag($0) }
        }
    }
    private var roster:some View {
        LazyVGrid(columns:[GridItem(.adaptive(minimum:135))],spacing:6) {
            ForEach(catalog.units.filter {
                term.isEmpty || ([$0.name]+$0.traits).joined(separator:" ").localizedCaseInsensitiveContains(term)
            }) { u in
                let selected = query.required.contains(u.id)
                let banned = query.excluded.contains(u.id)
                HStack {
                    Button {
                        if selected { query.required.remove(u.id) }
                        else { query.excluded.remove(u.id); query.required.insert(u.id) }
                    } label: {
                        HStack(spacing:4) {
                            TFTPortrait(unit:u,size:27)
                            VStack(alignment:.leading) {
                                Text(u.name).lineLimit(1).strikethrough(banned)
                                Text("\(u.cost)g").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }.buttonStyle(.plain)
                    Spacer(minLength:0)
                    Button {
                        if banned { query.excluded.remove(u.id) }
                        else { query.required.remove(u.id); query.excluded.insert(u.id) }
                    } label: { Image(systemName:banned ? "minus.circle.fill" : "minus.circle") }
                    .buttonStyle(.plain).help("Exclude")
                }.padding(5).background((selected ? Color.teal : banned ? Color.orange : Color.secondary)
                    .opacity(selected || banned ? 0.26:0.07),in:RoundedRectangle(cornerRadius:7))
            }
        }
    }

    private var traits:some View {
        LazyVGrid(columns:[GridItem(.adaptive(minimum:168))]) {
            ForEach(catalog.traits.filter { term.isEmpty || $0.localizedCaseInsensitiveContains(term) },id:\.self) { trait in
                let count = units.filter { $0.traits.contains(trait) }.count
                let levels = catalog.traitLevels[trait] ?? []
                let picked = query.traits.contains(trait)
                Button {
                    if picked { query.traits.remove(trait) } else { query.traits.insert(trait) }
                } label: {
                    HStack {
                        TFTBadgeImage(key:"trait:" + trait)
                        VStack(alignment:.leading) {
                            Text(catalog.progress(trait,count)).bold()
                            Text(levels.map { String($0) }.joined(separator:" / ")).font(.caption)
                        }
                        Spacer()
                        if picked { Image(systemName:"checkmark.circle.fill") }
                    }.padding(6).background((picked ? Color.teal : Color.secondary).opacity(picked ? 0.28:0.08),in:RoundedRectangle(cornerRadius:8))
                }.buttonStyle(.plain)
            }
        }
    }
    private var equipment:some View {
        VStack(alignment:.leading) {
            if units.isEmpty { Text("Choose champions first") }
            ForEach(units) { u in
                let gear = TFTPreferences.items(u,catalog:catalog,role:query.roles[u.id])
                HStack {
                    TFTPortrait(unit:u)
                    Text(u.name).bold()
                    Picker("Role",selection:Binding(get:{query.roles[u.id] ?? ""},set:{
                        query.roles[u.id] = $0.isEmpty ? nil : $0
                    })) {
                        Text("Automatic").tag("")
                        Text("Carry").tag("Carry")
                        Text("Tank").tag("Tank")
                        Text("Support").tag("Support")
                    }.frame(width:145)
                    Text(query.roles[u.id] ?? u.role ?? "—").font(.caption)
                    Spacer()
                    TFTStrip(names:gear.prefix(3).map(\.name),size:24)
                }
                ForEach(Array(gear.prefix(5).enumerated()),id:\.offset) { i,item in
                    HStack {
                        Text(i < 3 ? "★" : "↔")
                        TFTItemIcon(name:item.name,size:18)
                        Text(item.name)
                        Text("·")
                        TFTStrip(names:item.ingredients)
                        Text(item.ingredients.joined(separator:" + "))
                    }.font(.caption)
                }
                Divider()
            }
        }
    }
    private var library:some View {
        VStack(alignment:.leading) {
            HStack {
                TextField("Plan name",text:$saveName)
                Button("Save") { persist(prefix + String(saveName.prefix(64)), query) }
                    .disabled(saveName.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
            ForEach(saved.keys.filter { $0.hasPrefix(prefix) }.sorted(),id:\.self) { key in
                HStack {
                    Button(String(key.dropFirst(prefix.count))) { if let value = saved[key] { query = value; tab = 0 } }
                    Spacer()
                    Button("Delete",role:.destructive) { persist(key,nil) }
                }
            }
        }
    }
}
