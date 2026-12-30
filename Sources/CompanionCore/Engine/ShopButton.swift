import Foundation

/// One user-selected point on the fixed gold button. Never guess where a
/// moving merchant is. Store only this local offset, not a series of clicks.
package struct ShopButton: Codable, Equatable, Sendable {
    private let size: CGSize
    private let offset: CGPoint
    private let aram: Bool

    package init?(point: CGPoint, in area: CGRect, aram: Bool) {
        guard area.contains(point), point.y <= area.minY + area.height / 4 else { return nil }
        size = area.size
        offset = CGPoint(x: point.x - area.minX, y: point.y - area.minY)
        self.aram = aram
    }

    package func matches(_ point: CGPoint, in area: CGRect, aram: Bool) -> Bool {
        guard self.aram == aram, size == area.size, area.contains(point) else { return false }
        // Click tolerance in AppKit points, independent of the Retina backing scale.
        return abs(point.x - area.minX - offset.x) <= 24 && abs(point.y - area.minY - offset.y) <= 9
    }
}
