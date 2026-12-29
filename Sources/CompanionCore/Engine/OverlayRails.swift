import Foundation

/// A card can follow the preferred anchor, use the other edge, or let us balance the two.
public enum OverlayRail: String, Codable, CaseIterable, Sendable {
    case automatic, main, opposite
}

extension OverlayModule {
    public static func cards(forARAM aram: Bool, order: [Self]) -> [Self] {
        ordered(order).filter { aram ? $0 != .vision && $0 != .jungler && $0 != .goal : $0 != .augments }
    }

    /// Upper bounds including the inter-card gap at 1x. The comparison can add a second item-value row.
    fileprivate var height: CGFloat {
        switch self {
        case .vision: 224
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

        fileprivate mutating func place(in screen: CGRect, requested: CGFloat, width: CGFloat,
                                        padding: CGFloat, scoreboard: Bool, exactScale: CGFloat?) {
            guard height > 0 else { return }
            let margin = min(16, 0.02 * screen.width, 0.06 * screen.height)
            // Keep space below the kill feed and above the portrait strip and minimap.
            let left = anchor == .leftUpper
            let centered = anchor == .topCenter
            let top = screen.maxY - (left || centered ? margin : 0.28 * screen.height)
            let bottom = screen.maxY - (left || centered ? 0.74 : 0.58) * screen.height
            let half = screen.width / 2
            let outside = half - 0.52 * screen.height
            // A narrow window may have no usable scoreboard gutter. Keep the two edges separate.
            let usable = scoreboard ? max(outside, min(0.28 * screen.width, 160)) : half
            let fitWidth = min(half / (width + 2 * padding),
                               max(1, (centered ? half : usable) - margin) / (width + padding))
            let fitHeight = (top - bottom) / height
            scale = exactScale ?? min(requested, fitWidth, fitHeight)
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
                scoreboard: Bool, timer: Bool, exactScale: CGFloat? = nil) {
        guard visible.width > 0, visible.height > 0, width > 0, padding >= 0 else { return }
        // Move the top-centre stack out of the scoreboard while Tab is held.
        main.anchor = scoreboard && anchor == .topCenter ? .rightUpper : anchor
        opposite.anchor = anchor == .leftUpper ? .rightUpper : .leftUpper
        let scale = min(max(requestedScale, 0.6), 4.8)
        let budget = visible.height * (main.anchor == .leftUpper || main.anchor == .topCenter ? 0.70 : 0.30) / scale
        for card in cards {
            switch placements[card.rawValue] ?? .automatic {
            case .main: main.height += card.height
            case .opposite: opposite.height += card.height
            case .automatic: break
            }
        }
        // Reserve explicitly pinned cards first. Preserve the user's order on each edge.
        for card in cards {
            let placement = placements[card.rawValue] ?? .automatic
            let overflow = main.height + card.height > budget && main.height > 0
            let useOther = placement == .opposite || (placement == .automatic && overflow)
            if useOther {
                opposite.cards.append(card)
                if placement == .automatic { opposite.height += card.height }
            } else {
                main.cards.append(card)
                if placement == .automatic { main.height += card.height }
            }
        }
        // The countdown must not change the previewed card positions.
        if timer { main.height += 44 }
        // A central stack can overlap a second edge on small displays.
        if main.anchor == .topCenter && !opposite.cards.isEmpty { main.anchor = .rightUpper }
        main.place(in: visible, requested: scale, width: width, padding: padding,
                   scoreboard: scoreboard, exactScale: exactScale)
        opposite.place(in: visible, requested: scale, width: width, padding: padding,
                       scoreboard: scoreboard, exactScale: exactScale)
    }
}
