import Foundation
import Observation

/// Keep the last decisions available after opening Settings takes focus away from League.
/// Call sites supply only fixed labels and card names, never gameplay or window contents.
@MainActor @Observable
public final class OverlayDiagnostics {
    public enum Surface: String, CaseIterable, Sendable {
        case game = "League overlay", draft = "Champion select", tft = "TFT pin", second = "Second display"
    }

    public struct Change: Identifiable {
        public let id: Int
        public let date: Date
        public let surface: Surface
        public let reason: String

        public var line: String {
            "\(date.formatted(date: .omitted, time: .standard)) · \(surface.rawValue) · \(reason)"
        }
    }

    // The controllers themselves run inside observation tracking. Don't subscribe them
    // to their own log or trigger another update when polling the same state.
    @ObservationIgnored private var latest: [Surface: String] = [:]
    @ObservationIgnored private var history = [Change]()
    @ObservationIgnored private var serial = 0
    public private(set) var changes = [Change]()
    public private(set) var current: [Surface: String] = [:]

    package struct CardEntry {
        package let snapshot: CardDiagnostics
        package let date: Date
    }

    @ObservationIgnored private var recent = [CardEntry]()
    package private(set) var cards = [CardEntry]()

    /// Keep one decision per moment, separately for previews and games. Releasing Tab
    /// or switching to Settings must not erase the last scoreboard layout.
    package func recordCards(_ frame: CardDiagnostics) {
        guard recent.first?.snapshot != frame else { return }
        recent.removeAll { $0.snapshot.moment == frame.moment && $0.snapshot.preview == frame.preview }
        recent.insert(CardEntry(snapshot: frame, date: Date()), at: 0)
        cards = recent
    }

    public init() {}

    public func record(_ surface: Surface, _ reason: String) {
        guard latest[surface] != reason else { return }
        latest[surface] = reason
        serial += 1
        history.insert(Change(id: serial, date: Date(), surface: surface, reason: reason), at: 0)
        if history.count > 30 { history.removeLast() }
        current = latest
        changes = history
    }

    public var report: String {
        let summary = Surface.allCases.compactMap { surface in
            current[surface].map { surface.rawValue + " · " + $0 }
        }
        let details = cards.map { entry in
            let rows = OverlayModule.allCases.compactMap { module in
                entry.snapshot.reasons[module].map { module.title + " · " + $0.rawValue }
            }
            return entry.snapshot.title(german: false) + " · " + rows.joined(separator: ", ")
        }
        return (summary + details + changes.map(\.line)).joined(separator: "\n")
    }

    public static func game(moment: OverlayMoment, preset: OverlayPreset, cards: [OverlayModule],
                            active: Bool, onScreen: Bool, preview: Bool, tabEnabled: Bool) -> String {
        guard active else {
            return tabEnabled ? "Waiting for Tab, death, a pinned card or an alert" :
                "Tab is disabled · Waiting for death, a pinned card or an alert"
        }
        let label: String = switch moment {
        case .dead: "Death"
        case .shop: "Shop shortcut"
        case .tab: "Tab"
        case .alive: "In lane"
        case .start: "Starting purchase"
        }
        guard !cards.isEmpty else { return "Hidden · No data for " + label.lowercased() + " cards" }
        guard onScreen else { return "Hidden · No visible panel on this display" }
        let visible = cards.map(\.title).joined(separator: ", ")
        return (preview ? "Preview" : "Shown") + " · " + label + " · " + preset.rawValue + " · " + visible
    }
}
