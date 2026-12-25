import SwiftUI

/// The user's shortcut choices, saved in UserDefaults. Actions without a
/// saved choice use their default binding.
final class ShortcutStore: ObservableObject {
    static let shared = ShortcutStore()

    private struct Stored: Codable {
        var binding: KeyBinding?
    }

    private static let defaultsKey = "shortcutOverrides.v1"

    @Published private var overrides: [String: Stored] = [:]
    /// A short message for the Settings window, such as which shortcut was replaced.
    @Published var feedback: String?

    private var canvasMap: [KeyBinding: ShortcutAction] = [:]

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.defaultsKey),
           let saved = try? JSONDecoder().decode([String: Stored].self, from: data) {
            overrides = saved
        }
        rebuildMap()
    }

    func binding(for action: ShortcutAction) -> KeyBinding? {
        if let stored = overrides[action.rawValue] { return stored.binding }
        return action.defaultBinding
    }

    func isCustomized(_ action: ShortcutAction) -> Bool {
        overrides[action.rawValue] != nil
    }

    func keyboardShortcut(for action: ShortcutAction) -> KeyboardShortcut? {
        binding(for: action)?.keyboardShortcut
    }

    func displayString(for action: ShortcutAction) -> String {
        binding(for: action)?.displayString ?? ""
    }

    /// The canvas action for a key press, if any.
    func canvasAction(for binding: KeyBinding) -> ShortcutAction? {
        canvasMap[binding]
    }

    /// Why a binding can't be used for an action, or nil if it can.
    func problem(with binding: KeyBinding, for action: ShortcutAction) -> String? {
        let reserved: Set<String> = ["delete", "forwarddelete", "escape", "return", "tab", "space"]
        if reserved.contains(binding.key) && binding.modifiers & ~KeyBinding.shift == 0 {
            return "\(binding.displayString) is used for editing the board and can’t be changed."
        }
        if ["left", "right", "up", "down"].contains(binding.key) && binding.modifiers & ~KeyBinding.shift == 0 {
            return "Arrow keys move the selection and can’t be used on their own."
        }
        if action.scope == .menu && !binding.hasCommandOrControl {
            return "Menu commands need ⌘ or ⌃, so they never get in the way of typing."
        }
        let system: Set<KeyBinding> = [
            KeyBinding("q", KeyBinding.command), KeyBinding("w", KeyBinding.command),
            KeyBinding("h", KeyBinding.command), KeyBinding("m", KeyBinding.command),
            KeyBinding(",", KeyBinding.command), KeyBinding("z", KeyBinding.command),
            KeyBinding("z", KeyBinding.command | KeyBinding.shift), KeyBinding("c", KeyBinding.command),
            KeyBinding("v", KeyBinding.command), KeyBinding("x", KeyBinding.command),
            KeyBinding("a", KeyBinding.command), KeyBinding("tab", KeyBinding.command)
        ]
        if system.contains(binding) {
            return "\(binding.displayString) is a standard macOS shortcut and is kept as it is."
        }
        return nil
    }

    /// Saves a binding. Any other action using the same keys loses its shortcut.
    func set(_ binding: KeyBinding?, for action: ShortcutAction) {
        var replaced: [ShortcutAction] = []
        if let binding {
            for other in ShortcutAction.allCases where other != action && self.binding(for: other) == binding {
                overrides[other.rawValue] = Stored(binding: nil)
                replaced.append(other)
            }
        }
        overrides[action.rawValue] = Stored(binding: binding)
        if replaced.isEmpty {
            feedback = nil
        } else {
            let names = replaced.map { "“\($0.title)”" }.joined(separator: ", ")
            feedback = "\(binding?.displayString ?? "") was moved from \(names), which now has no shortcut."
        }
        save()
    }

    func reset(_ action: ShortcutAction) {
        overrides[action.rawValue] = nil
        // Clear any other action that now clashes with the default.
        if let binding = action.defaultBinding {
            for other in ShortcutAction.allCases where other != action && self.binding(for: other) == binding {
                overrides[other.rawValue] = Stored(binding: nil)
            }
        }
        feedback = nil
        save()
    }

    func resetAll() {
        overrides = [:]
        feedback = "All shortcuts are back to their defaults."
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(overrides) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }
        rebuildMap()
    }

    private func rebuildMap() {
        var map: [KeyBinding: ShortcutAction] = [:]
        for action in ShortcutAction.allCases where action.scope == .canvas {
            if let binding = binding(for: action) {
                map[binding] = action
            }
        }
        canvasMap = map
    }
}

extension View {
    /// Attaches the user's shortcut for `action` to a menu item.
    func shortcut(_ action: ShortcutAction, _ store: ShortcutStore) -> some View {
        keyboardShortcut(store.keyboardShortcut(for: action))
    }
}

enum SettingsKeys {
    static let snapToGuides = "snapToGuides"
    static let defaultBackground = "defaultBackground"
    static let stickyColorIndex = "stickyColorIndex"
    static let boardAppearance = "boardAppearance"
    static let showConnectionHandles = "showConnectionHandles"
    static let guideCenters = "guideCenters"
    static let guideEdges = "guideEdges"
    static let guideSizing = "guideSizing"
    static let guideSpacing = "guideSpacing"
    static let guideHaptics = "guideHaptics"
    static let snapToGrid = "snapToGrid"
    static let fetchLinkPreviews = "fetchLinkPreviews"
    /// Whether single keys without ⌘ or ⌃ (S for sticky, R for rectangle…) run
    /// shortcuts on the board. / (Quick Insert) and ? (the shortcut sheet) always work.
    static let singleKeyShortcuts = "singleKeyShortcuts"

    static var singleKeyShortcutsOn: Bool {
        UserDefaults.standard.object(forKey: singleKeyShortcuts) as? Bool ?? true
    }
}
