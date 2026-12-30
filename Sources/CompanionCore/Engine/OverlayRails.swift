import Foundation

/// A card can follow the preferred anchor, use the other edge, or let us balance the two.
public enum OverlayRail: String, Codable, CaseIterable, Sendable {
    case automatic, main, opposite
}

extension OverlayModule {
    public static func cards(forARAM aram: Bool, order: [Self]) -> [Self] {
        ordered(order).filter { aram ? $0 != .vision && $0 != .jungler && $0 != .goal && $0 != .timers && $0 != .pace : $0 != .augments }
    }

    /// Upper bounds including the inter-card gap at 1x. The comparison can add a second item-value row.
    fileprivate var height: CGFloat {
        switch self {
        case .coaching: 98
        case .pace: 116
        case .spells: 140
        case .insights: 118
        case .timers: 198
        case .vision: 266
        case .goal: 44
        case .jungler: 64
        case .nextBuy: 210
        case .shopping: 114
        case .augments: 156
        case .damage: 152
        case .defense: 172
        case .spike: 64
        case .gold: 122
        }
    }
}

/// Click-through window bounds in AppKit's bottom-left coordinate system.
/// Place only the visible cards. Neither empty rails nor hidden cards reserve space.
public struct OverlayRails: Equatable, Sendable {
    public struct Stack: Equatable, Sendable {
        public var cards: [OverlayModule] = []
        public var anchor: OverlayAnchor = .rightUpper
        public var frame: CGRect = .zero
        public var scale: CGFloat = 1
        fileprivate var height: CGFloat = 0

        fileprivate mutating func place(in screen: CGRect, scale: CGFloat, width: CGFloat, padding: CGFloat) {
            guard height > 0 else { return }
            let margin = min(16, 0.02 * screen.width, 0.06 * screen.height)
            // Keep space below the kill feed and above the portrait strip and minimap.
            let left = anchor == .leftUpper
            let centered = anchor == .topCenter
            // On dense layouts let right-side cards extend upward before shrinking
            // both edges. Keep the lower right clear for the minimap.
            let rightTop = max(0.14 * screen.height, min(0.28 * screen.height, 0.60 * screen.height - height * scale))
            let top = screen.maxY - (left || centered ? margin : rightTop)
            let bottom = screen.maxY - (left || centered ? 0.74 : 0.60) * screen.height
            self.scale = scale
            let pad = padding * scale
            let w = (width + 2 * padding) * scale
            let h = height * scale + 2 * pad
            let x = centered ? screen.midX - w / 2 : left ? screen.minX + margin - pad : screen.maxX - margin - w + pad
            let y = anchor == .rightMiddle ? max(bottom - pad, screen.midY - h / 2) : top - h + pad
            frame = CGRect(x: max(screen.minX, min(x, screen.maxX - w)),
                           y: max(screen.minY, min(y, screen.maxY - h)), width: w, height: h)
        }
    }

    public private(set) var main = Stack()
    public private(set) var opposite = Stack()

    public init() {}

    public init(cards: [OverlayModule], placements: [String: OverlayRail], anchor: OverlayAnchor,
                visible: CGRect, requestedScale: CGFloat, width: CGFloat, padding: CGFloat,
                scoreboard: Bool, timer: Bool, exactScale: CGFloat? = nil,
                heights: [OverlayModule: CGFloat] = [:]) {
        guard visible.width > 0, visible.height > 0, width > 0, padding >= 0 else { return }
        // Keep the automatic jungle line on the right, independent of the
        // main anchor. Explicit assignments in Arrange overlay still win.
        var placements = placements
        let autoJungle = cards.contains(.jungler) && (placements["jungler"] ?? .automatic) == .automatic
        if autoJungle { placements["jungler"] = anchor == .leftUpper ? .opposite : .main }
        main.anchor = (scoreboard || autoJungle) && anchor == .topCenter ? .rightUpper : anchor
        opposite.anchor = anchor == .leftUpper ? .rightUpper : .leftUpper
        let scale = min(max(requestedScale, 0.6), 4.8)
        // Use the rows that can actually render. Unmeasured cards retain
        // their maximum. No SwiftUI size feedback loop while cards animate.
        func height(_ card: OverlayModule) -> CGFloat {
            guard let value = heights[card], value.isFinite, value > 0 else { return card.height }
            return value
        }
        let budget = visible.height * (main.anchor == .leftUpper || main.anchor == .topCenter ? 0.70 : 0.30) / scale
        for card in cards {
            switch placements[card.rawValue] ?? .automatic {
            case .main: main.height += height(card)
            case .opposite: opposite.height += height(card)
            case .automatic: break
            }
        }
        // Reserve explicitly pinned cards first. Preserve the user's order on each edge.
        for card in cards {
            let placement = placements[card.rawValue] ?? .automatic
            let overflow = main.height + height(card) > budget && main.height > 0
            let useOther = placement == .opposite || (placement == .automatic && overflow)
            if useOther {
                opposite.cards.append(card)
                if placement == .automatic { opposite.height += height(card) }
            } else {
                main.cards.append(card)
                if placement == .automatic { main.height += height(card) }
            }
        }
        // A central stack can overlap a second edge on small displays.
        if main.anchor == .topCenter && !opposite.cards.isEmpty { main.anchor = .rightUpper }
        let margin = min(16, 0.02 * visible.width, 0.06 * visible.height)
        let half = visible.width / 2
        let gutter = max(half - 0.52 * visible.height, min(0.28 * visible.width, 160))
        let usable = scoreboard ? gutter : half
        let widthLimit = min(half / (width + 2 * padding), max(1, usable - margin) / (width + padding))
        let requested = min(scale, widthLimit)
        let tall = 0.74 * visible.height - margin
        let short = 0.46 * visible.height
        let mainRoom = main.anchor == .leftUpper || main.anchor == .topCenter ? tall : short
        let otherRoom = opposite.anchor == .leftUpper ? tall : short
        // Preserve the usual placement on quiet layouts. If crowded, move only
        // automatic cards, choosing the move which most improves the common fit.
        // Leave the preview timer out of these decisions to keep the same sides.
        var onMain = Set(main.cards)
        func pressure(_ a: CGFloat, _ b: CGFloat) -> CGFloat { max(a / mainRoom, b / otherRoom) }
        while main.anchor != .topCenter && pressure(main.height, opposite.height) * requested > 1 {
            var best = pressure(main.height, opposite.height)
            var move: OverlayModule?
            for card in cards where (placements[card.rawValue] ?? .automatic) == .automatic {
                let delta = onMain.contains(card) ? -height(card) : height(card)
                let score = pressure(main.height + delta, opposite.height - delta)
                if score < best { best = score; move = card }
            }
            guard let card = move else { break }
            let delta = onMain.contains(card) ? -height(card) : height(card)
            onMain.formSymmetricDifference([card])
            main.height += delta
            opposite.height -= delta
        }
        main.cards = cards.filter { onMain.contains($0) }
        opposite.cards = cards.filter { !onMain.contains($0) }
        if timer { main.height += 44 }
        let load = pressure(main.height, opposite.height)
        let shared = exactScale ?? (load > 0 ? min(requested, 1 / load) : requested)
        main.place(in: visible, scale: shared, width: width, padding: padding)
        opposite.place(in: visible, scale: shared, width: width, padding: padding)
    }
}
