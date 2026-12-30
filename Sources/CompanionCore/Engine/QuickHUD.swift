/// No raw key history. Only accept a new chord after the shortcut keys have been released.
package struct QuickHUDShortcut {
    package enum Command: Int, CaseIterable, Sendable {
        case menu, restore, overlay, tab, shop
    }

    private var armed = false
    package init() {}

    package mutating func sample(_ pressed: [Command], modifiers: Bool, open: Bool) -> Command? {
        defer { armed = pressed.isEmpty }
        guard modifiers, armed, pressed.count == 1, let key = pressed.first, open || key == .menu else { return nil }
        return key
    }
}
