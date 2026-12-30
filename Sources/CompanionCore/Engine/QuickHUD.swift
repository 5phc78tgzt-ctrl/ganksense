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

/// The menu shortcut is independent of the four commands inside the panel.
public enum HUDMenuShortcut: String, Codable, CaseIterable, Sendable {
    case commandOptionComma, commandOptionG, controlOptionG

    package var label: String {
        switch self {
        case .commandOptionComma: "⌥⌘,"
        case .commandOptionG: "⌥⌘G"
        case .controlOptionG: "⌃⌥G"
        }
    }

    package var instruction: String {
        switch self {
        case .commandOptionComma: "Option + Command + comma"
        case .commandOptionG: "Option + Command + G"
        case .controlOptionG: "Control + Option + G"
        }
    }

    package func matches(command: Bool, option: Bool, control: Bool, shift: Bool) -> Bool {
        guard option, !shift else { return false }
        return self == .controlOptionG ? control && !command : command && !control
    }
}

/// Ignore repeats until key-up, and discard events for a previous registration.
package struct HUDMenuPress {
    package init() {}
    private var held = false
    package private(set) var registration: UInt32 = 0

    package mutating func reset() {
        registration &+= 1
        held = false
    }

    package mutating func receive(id: UInt32, down: Bool, foreground: Bool) -> Bool {
        guard id == registration else { return false }
        defer { held = down }
        return foreground && down && !held
    }
}
