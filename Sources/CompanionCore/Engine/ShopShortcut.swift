/// Riot's live feed does not expose a shop window flag. Track fresh presses
/// of the default shortcut, with a bounded lifetime for mouse dismissals.
package struct ShopShortcut {
    private var pWasDown = true
    private var enterWasDown = true
    private var chatEnds: Double?
    private var dead: Bool?

    package mutating func updateDeath(_ value: Bool) {
        if let dead, dead != value { chatEnds = nil; deadline = nil }
        dead = value
    }
    private var deadline: Double?
    package var open: Bool { deadline != nil }

    package init() {}

    package mutating func show(now: Double) {
        chatEnds = nil
        deadline = now + 20
    }

    package mutating func sample(p: Bool, escape: Bool, enter: Bool, modified: Bool, now: Double) {
        defer { pWasDown = p; enterWasDown = enter }
        if let deadline, now >= deadline { self.deadline = nil }
        if let chatEnds, now >= chatEnds { self.chatEnds = nil }
        if escape {
            chatEnds = nil
            deadline = nil
        } else if enter && !enterWasDown && !open {
            chatEnds = chatEnds == nil ? now + 12 : nil
        } else if p && !pWasDown && !enter && !modified && chatEnds == nil {
            deadline = open ? nil : now + 20
        }
    }
}
