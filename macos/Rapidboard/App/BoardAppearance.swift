import AppKit

/// Whether the board is drawn light or dark. "Automatic" follows the Mac's appearance.
enum BoardAppearance: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "Automatic"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    static var current: BoardAppearance {
        get { BoardAppearance(rawValue: UserDefaults.standard.string(forKey: SettingsKeys.boardAppearance) ?? "") ?? .system }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: SettingsKeys.boardAppearance) }
    }

    /// True when the board should be dark in a view with this appearance.
    static func isDark(for appearance: NSAppearance) -> Bool {
        switch current {
        case .light: return false
        case .dark: return true
        case .system: return appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        }
    }
}
