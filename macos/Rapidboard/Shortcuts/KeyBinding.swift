import AppKit
import SwiftUI

/// A key plus modifiers, stored in a form that survives keyboard layout changes.
struct KeyBinding: Codable, Hashable {
    /// A lowercased character such as "s" or "/", or a named key such as "delete" or "up".
    var key: String
    /// Bit mask of `command`, `shift`, `option` and `control`.
    var modifiers: Int

    static let command = 1
    static let shift = 2
    static let option = 4
    static let control = 8

    init(_ key: String, _ modifiers: Int = 0) {
        self.key = key.lowercased()
        self.modifiers = modifiers
    }

    /// Named keys by hardware key code.
    private static let namedKeys: [UInt16: String] = [
        36: "return", 76: "return", 48: "tab", 49: "space", 51: "delete", 117: "forwarddelete",
        53: "escape", 123: "left", 124: "right", 125: "down", 126: "up"
    ]

    /// Builds a binding from a key press. Returns nil for keys that cannot be bound,
    /// such as function keys or a lone modifier.
    init?(event: NSEvent) {
        guard event.type == .keyDown else { return nil }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var mask = 0
        if flags.contains(.command) { mask |= Self.command }
        if flags.contains(.shift) { mask |= Self.shift }
        if flags.contains(.option) { mask |= Self.option }
        if flags.contains(.control) { mask |= Self.control }

        if let named = Self.namedKeys[event.keyCode] {
            self.init(named, mask)
            return
        }
        // Use the unshifted character so Shift+/ is stored as "/" with Shift.
        guard let characters = event.characters(byApplyingModifiers: []) ?? event.charactersIgnoringModifiers,
              let scalar = characters.lowercased().unicodeScalars.first,
              scalar.value >= 0x20, scalar.value < 0xF700, scalar.value != 0x7F else { return nil }
        self.init(String(Character(scalar)), mask)
    }

    var hasCommandOrControl: Bool {
        modifiers & (Self.command | Self.control) != 0
    }

    var isPlainKey: Bool { modifiers == 0 }

    // MARK: Display

    private static let keySymbols: [String: String] = [
        "return": "↩", "tab": "⇥", "space": "Space", "delete": "⌫", "forwarddelete": "⌦",
        "escape": "⎋", "left": "←", "right": "→", "up": "↑", "down": "↓"
    ]

    /// For example "⇧⌘E" or "S".
    var displayString: String {
        var result = ""
        if modifiers & Self.control != 0 { result += "⌃" }
        if modifiers & Self.option != 0 { result += "⌥" }
        if modifiers & Self.shift != 0 { result += "⇧" }
        if modifiers & Self.command != 0 { result += "⌘" }
        result += Self.keySymbols[key] ?? key.uppercased()
        return result
    }

    // MARK: SwiftUI menus

    var keyEquivalent: KeyEquivalent? {
        switch key {
        case "return": return .return
        case "tab": return .tab
        case "space": return .space
        case "delete": return .delete
        case "forwarddelete": return .deleteForward
        case "escape": return .escape
        case "left": return .leftArrow
        case "right": return .rightArrow
        case "up": return .upArrow
        case "down": return .downArrow
        default:
            guard key.count == 1, let character = key.first else { return nil }
            return KeyEquivalent(character)
        }
    }

    var eventModifiers: EventModifiers {
        var result: EventModifiers = []
        if modifiers & Self.command != 0 { result.insert(.command) }
        if modifiers & Self.shift != 0 { result.insert(.shift) }
        if modifiers & Self.option != 0 { result.insert(.option) }
        if modifiers & Self.control != 0 { result.insert(.control) }
        return result
    }

    var keyboardShortcut: KeyboardShortcut? {
        guard let keyEquivalent else { return nil }
        return KeyboardShortcut(keyEquivalent, modifiers: eventModifiers)
    }
}
