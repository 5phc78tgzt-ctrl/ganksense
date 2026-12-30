/// The live feed has no shop-window flag. Merge fresh foreground key-down
/// notifications with the polling fallback. Both clocks use system uptime.
package struct ShopShortcut {
    package enum Key { case shop, enter, escape }

    private var pWasDown = true
    private var enterWasDown = true
    private var chatEnds: Double?
    private var dead: Bool?
    private var deadline: Double?
    private var lastInput = -Double.infinity
    package var open: Bool { deadline != nil }

    package init() {}

    package mutating func updateDeath(_ value: Bool) {
        if let dead, dead != value { chatEnds = nil; deadline = nil }
        dead = value
    }

    package mutating func show(now: Double) {
        lastInput = now
        // The quick panel can close before the user releases the P in ⌥⌘P.
        pWasDown = true
        chatEnds = nil
        deadline = now + 20
    }

    private mutating func expire(_ now: Double) {
        if let deadline, now >= deadline { self.deadline = nil }
        if let chatEnds, now >= chatEnds { self.chatEnds = nil }
    }

    /// The timer can see a press before AppKit delivers its notification.
    /// Ignore older notifications, and disarm the next held-key sample if
    /// the notification won the race. Never retain characters or key codes.
    package mutating func press(_ key: Key, modified: Bool, timestamp: Double) {
        guard timestamp > lastInput else { return }
        apply(key, modified: modified, now: timestamp)
    }

    private mutating func apply(_ key: Key, modified: Bool, now: Double) {
        lastInput = now
        expire(now)
        switch key {
        case .escape:
            chatEnds = nil
            deadline = nil
        case .enter:
            enterWasDown = true
            if !open { chatEnds = chatEnds == nil ? now + 12 : nil }
        case .shop:
            pWasDown = true
            if !modified && chatEnds == nil { deadline = open ? nil : now + 20 }
        }
    }

    package mutating func sample(p: Bool, escape: Bool, enter: Bool, modified: Bool, now: Double) {
        defer { pWasDown = p; enterWasDown = enter }
        expire(now)
        if escape {
            apply(.escape, modified: modified, now: now)
        } else if enter && !enterWasDown {
            apply(.enter, modified: modified, now: now)
        } else if p && !pWasDown && !enter {
            apply(.shop, modified: modified, now: now)
        }
    }
}
