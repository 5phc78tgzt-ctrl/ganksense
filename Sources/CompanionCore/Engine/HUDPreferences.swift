import Foundation

package enum UILanguage: String, Codable, CaseIterable, Sendable {
    case game, english, german
    package func resolve(_ client: String?) -> String {
        switch self {
        case .english: return "en"
        case .german: return "de"
        case .game:
            let code = client?.lowercased().replacingOccurrences(of:"-",with:"_").split(separator:"_").first
            return code == "de" ? "de" : "en"
        }
    }
}

package enum HUDModifier: String, Codable, CaseIterable, Sendable {
    case controlOption = "⌃⌥", commandShift = "⇧⌘", controlShift = "⌃⇧", commandOption = "⌥⌘", option = "⌥"
}

/// Origin fractions refer to the free travel of the complete card within the game window.
package struct HUDPlacement: Equatable, Codable, Sendable {
    package var x, y, scale: Double
    package init(x:Double, y:Double, scale:Double = 1) {
        self.x = x
        self.y = y
        self.scale = scale
    }

    /// AppKit screens use a lower-left origin. SwiftUI measures from the top left.
    package static func localMouse(_ point: CGPoint, in window: CGRect) -> CGPoint? {
        guard window.contains(point) else { return nil }
        return CGPoint(x: point.x - window.minX, y: window.maxY - point.y)
    }

    package static func quickPanel(in area: CGRect, railWidth: CGFloat) -> CGRect {
        let width = min(342, area.width)
        let height = min(426, max(1, area.height - 32))
        // Reserve both edges at the largest HUD scale. Keep the menu still
        // under the pointer when a checkbox adds or removes a stack.
        let inset = min((area.width - width) / 2, railWidth * 1.6 + 18)
        return CGRect(x: area.maxX - width - inset, y: area.midY - height / 2, width: width, height: height)
    }

    package var factor: Double { min(1.6,max(0.92,scale)) }

    package func origin(in area:CGRect, size:CGSize) -> CGPoint {
        CGPoint(x:area.minX + max(0,area.width-size.width)*min(1,max(0,x)),
                y:area.minY + max(0,area.height-size.height)*min(1,max(0,y)))
    }

    package mutating func move(to point:CGPoint, area:CGRect, size:CGSize) {
        func fraction(_ value:CGFloat, _ span:CGFloat) -> Double {
            guard span > 0 else { return 0 }
            if value <= 7 { return 0 }
            if span-value <= 7 { return 1 }
            return value/span
        }
        x = fraction(point.x-area.minX,area.width-size.width)
        y = fraction(point.y-area.minY,area.height-size.height)
    }
}

extension Settings {
    package func layoutKey(display:UInt32,area:CGRect,mode:String,moment:OverlayMoment) -> String {
        let space = "\(display)-\(Int(area.width))x\(Int(area.height))-\(mode)"
        return space + "-" + layoutProfile + "-" + (splitMoments ? moment.rawValue : "all")
    }

    package func modifier(for name:String) -> HUDModifier {
        markModifiers[name] ?? (name == "TFT page" ? .option : .controlOption)
    }

    /// Virtual codes for the 0–9 row on macOS (Events.h). Never bind a mark to an item slot.
    package static let numbers: Set<Int> = [29,18,19,20,21,23,22,26,28,25]
}
