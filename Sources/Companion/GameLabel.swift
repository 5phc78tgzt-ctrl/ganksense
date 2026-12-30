import SwiftUI

/// AppKit labels and generated HUD lines use the same explicit language as SwiftUI.
/// Leave game names and unrecognised provider text intact.
extension Locale {
    private static let germanCatalog = Bundle.main.path(forResource: "de", ofType: "lproj").flatMap(Bundle.init(path:))

    func gameLabel(_ text: String) -> String {
        guard language.languageCode?.identifier == "de", let catalog = Self.germanCatalog else { return text }
        func translated(_ key: String) -> String {
            catalog.localizedString(forKey: key, value: key, table: nil)
        }
        let line = translated(text)
        if line != text { return line }
        if text.hasPrefix("Buy now: ") { return translated("Buy now: ") + text.dropFirst(9) }
        return text.components(separatedBy: " · ").map { part -> String in
            let localized = translated(part)
            if localized != part { return localized }
            if part.hasSuffix("s ago"), let seconds = Int(part.dropLast(5)) { return "vor \(seconds) s" }
            if part.hasSuffix("g left"), let gold = Int(part.dropLast(6)) { return "noch \(gold)g" }
            if part.hasSuffix(" dead") { return String(part.dropLast(5)) + " tot" }
            if part.hasPrefix("back in ~") { return "zurück in ca. " + part.dropFirst(9) }
            if part.hasPrefix("Save "), part.hasSuffix("g for a Control Ward after core buys"),
               let value = Int(part.dropFirst(5).prefix(while: \.isNumber)) {
                return "\(value)g nach den Kernitems für ein Kontrollauge sparen"
            }
            if part.hasPrefix("Buy a pink on recall with "), let amount = part.split(separator:" ").first(where: {
                $0.hasSuffix("g") && Int($0.dropLast()) != nil
            }) { return "Beim Rückruf \(amount) für ein Kontrollauge einplanen" }
            if part.hasPrefix("Reroll for "), let split = part.range(of:" at level ") {
                return "Auf Stufe \(part[split.upperBound...]) nach \(part[..<split.lowerBound].dropFirst(11)) suchen"
            }
            if part.hasSuffix(" board slots") { return String(part.dropLast(12)) + " Plätze" }
            if part.hasPrefix("Peel for ") { return "Schutz für " + part.dropFirst(9) }
            if part.hasPrefix("Survive burst from ") { return "Schutz vor dem Schaden von " + part.dropFirst(19) }
            if part.hasPrefix("Pressure "), let split = part.range(of:" only if "), part.hasSuffix(" can follow") {
                return "Druck auf \(part[..<split.lowerBound].dropFirst(9)), wenn \(part[split.upperBound...].dropLast(11)) folgen kann"
            }
            return part
        }.joined(separator: " · ")
    }
}

struct GameLabel: View {
    let value: String
    init(_ value: String) { self.value = value }
    @Environment(\.locale) private var locale
    var body: some View { Text(verbatim: locale.gameLabel(value)) }
}
