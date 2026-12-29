import Foundation

/// Window and screen rectangles here all use Core Graphics coordinates.
package struct GameDisplay {
    package struct Screen {
        package let id: UInt32
        package let bounds: CGRect
        package init(id: UInt32, bounds: CGRect) { self.id = id; self.bounds = bounds }
    }

    package struct Window {
        package let pid: Int32
        package let owner: String
        package let bounds: CGRect
        package let index: Int?
        package init(pid: Int32, owner: String, bounds: CGRect, index: Int? = nil) {
            self.index = index
            self.pid = pid
            self.owner = owner
            self.bounds = bounds
        }
    }

    /// WindowServer lists visible windows from front to back. Keep only the game
    /// position and this process's window positions for the current layout pass.
    package struct Order {
        package enum Position { case unknown, missing, behind, above }

        package var game: Int?
        package var bounds: CGRect?
        package var own: [Int: Int] = [:]
        package init() {}

        package func position(of number: Int) -> Position {
            guard let game else { return .unknown }
            guard let index = own[number] else { return .missing }
            return index < game ? .above : .behind
        }
    }

    private var last: (pid: Int32, screen: UInt32)?

    package init() {}

    /// Prefer the game process even if the launcher shares its window owner name.
    /// Full-screen windows may lack an owner name or occupy a nonstandard layer.
    package static func window(_ windows: [Window], processes: Set<Int32>, screens: [Screen]) -> Window? {
        var best: Window?
        var bestArea: CGFloat = 0
        for window in windows where window.bounds.width >= 320 && window.bounds.height >= 240 {
            if processes.isEmpty {
                guard ["leagueoflegends", "league of legends"].contains(window.owner.lowercased()) else { continue }
            } else if !processes.contains(window.pid) {
                continue
            }
            let area = screens.reduce(CGFloat.zero) { $0 + overlap($1.bounds, window.bounds) }
            if area > bestArea {
                best = window
                bestArea = area
            }
        }
        return best
    }

    private static func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let r = a.intersection(b)
        return r.isEmpty || r.isNull ? 0 : r.width * r.height
    }

    /// Retain the last confirmed display only for the same running game. Never use
    /// GankSense's key window as evidence of where League is playing.
    package mutating func target(screens: [Screen], window: Window?, processes: Set<Int32>,
                                 preferred: String, companion: String, pointer: UInt32?) -> UInt32? {
        let ids = screens.map(\.id)
        if let remembered = last, !processes.contains(remembered.pid) || !ids.contains(remembered.screen) {
            last = nil
        }
        var detected: UInt32?
        if let window, processes.isEmpty || processes.contains(window.pid) {
            var bestArea: CGFloat = 0
            for screen in screens {
                let area = Self.overlap(screen.bounds, window.bounds)
                if area > bestArea {
                    bestArea = area
                    detected = screen.id
                }
            }
            if let detected { last = (window.pid, detected) }
        }
        if let manual = UInt32(preferred), ids.contains(manual) { return manual }
        if let reliable = detected ?? last?.screen { return reliable }
        if ids.count == 1 { return ids.first }
        let remaining = ids.filter { $0 != UInt32(companion) }
        if remaining.count == 1 { return remaining.first }
        if let pointer, remaining.contains(pointer) { return pointer }
        return nil
    }
}

extension GameDisplay {
    package static func playArea(window: CGRect, screen: CGRect, primaryHeight: CGFloat) -> CGRect? {
        let area = CGRect(x: window.minX, y: primaryHeight - window.maxY,
                          width: window.width, height: window.height).intersection(screen)
        guard area.width >= 320, area.height >= 240 else { return nil }
        return area
    }
}
