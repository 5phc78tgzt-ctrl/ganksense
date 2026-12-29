/// Riot's live feed does not expose a shop window flag. Track fresh presses
/// of the default shortcut, with a bounded lifetime for mouse dismissals.
package struct ShopShortcut {
    private var pWasDown = true
    private var enterWasDown = true
    private var chatting = false
    private var deadline: Double?
    package var open: Bool { deadline != nil }

    package init() {}

    package mutating func show(now: Double) {
        chatting = false
        deadline = now + 20
    }

    package mutating func sample(p: Bool, escape: Bool, enter: Bool, modified: Bool, now: Double) {
        defer { pWasDown = p; enterWasDown = enter }
        if let deadline, now >= deadline { self.deadline = nil }
        if escape {
            chatting = false
            deadline = nil
        } else if enter && !enterWasDown {
            chatting.toggle()
            deadline = nil
        } else if p && !pWasDown && !enter && !modified && !chatting {
            deadline = open ? nil : now + 20
        }
    }
}
