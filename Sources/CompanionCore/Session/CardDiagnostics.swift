import Foundation

/// A snapshot contains only fixed module names and decisions, never player or game content.
package struct CardDiagnostics: Equatable, Sendable {
    package enum Reason: String, Sendable {
        case visible = "On screen"
        case custom = "Custom position"
        case covered = "macOS reports a covered panel"
        case panel = "Panel unavailable on this display"
        case space = "Not enough space at readable size"
        case limit = "Card limit reached · change order or pins"
        case missing = "Waiting for data or trigger"
        case unselected = "Off for this view"
        case disabled = "Jungle line disabled"
        case mode = "Unavailable in this mode"

        package var german: String {
            switch self {
            case .visible: "Eingeblendet"
            case .custom: "Eigene Position"
            case .covered: "Laut macOS verdeckt"
            case .panel: "Fenster auf diesem Bildschirm nicht verfügbar"
            case .space: "Zu wenig Platz bei lesbarer Größe"
            case .limit: "Kartenlimit erreicht · Reihenfolge oder Pins ändern"
            case .missing: "Wartet auf Daten oder Auslöser"
            case .unselected: "In dieser Ansicht ausgeschaltet"
            case .disabled: "Jungler-Anzeige ausgeschaltet"
            case .mode: "In diesem Modus nicht verfügbar"
            }
        }
    }

    package let moment: OverlayMoment
    package let preview: Bool
    package let aram: Bool
    package let reasons: [OverlayModule: Reason]

    package init(moment: OverlayMoment, preview: Bool, aram: Bool, jungleEnabled: Bool,
                 requested: Set<OverlayModule>, available: Set<OverlayModule>, selected: Set<OverlayModule>,
                 mounted: Set<OverlayModule>, shown: Set<OverlayModule>, covered: Set<OverlayModule>,
                 detached: Set<OverlayModule>) {
        self.moment = moment
        self.preview = preview
        self.aram = aram
        let supported = Set(OverlayModule.cards(forARAM: aram, order: []))
        func reason(_ card: OverlayModule) -> Reason {
            if selected.contains(card) {
                guard mounted.contains(card) else { return .space }
                guard shown.contains(card) else { return .panel }
                if covered.contains(card) { return .covered }
                return detached.contains(card) ? .custom : .visible
            }
            if !supported.contains(card) { return .mode }
            if card == .jungler && !jungleEnabled { return .disabled }
            if !requested.contains(card) { return .unselected }
            return available.contains(card) ? .limit : .missing
        }
        reasons = Dictionary(uniqueKeysWithValues: OverlayModule.allCases.map { ($0, reason($0)) })
    }

    package func title(german: Bool) -> String {
        let name: String = switch moment {
        case .tab: "Tab"
        case .shop: "Shop"
        case .dead: german ? "Tod" : "Death"
        case .start: "Start"
        case .alive: "Lane"
        }
        let prefix = preview ? (german ? "Vorschau · " : "Preview · ") : ""
        return prefix + (aram ? "ARAM · " : "") + name
    }
}
