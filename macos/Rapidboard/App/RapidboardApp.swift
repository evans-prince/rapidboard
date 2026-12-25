import SwiftUI

@main
struct RapidboardApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState.shared
    @StateObject private var library = BoardLibrary.shared
    @StateObject private var shortcuts = ShortcutStore.shared

    init() {
        // Runs before any setting is read, so shortcuts and view choices carry over.
        SettingsMigration.copyFromDriftboard()
    }

    var body: some Scene {
        Window("Rapidboard", id: "main") {
            ContentView()
                .environmentObject(appState)
                .environmentObject(library)
                .environmentObject(shortcuts)
                .frame(minWidth: 820, minHeight: 540)
        }
        .defaultSize(width: 1280, height: 820)
        .commands {
            AppCommands(appState: appState, shortcuts: shortcuts)
        }

        Settings {
            SettingsView()
                .environmentObject(shortcuts)
        }
    }
}

/// The app used to be called Driftboard, with the bundle identifier
/// app.driftboard.Driftboard. A new identifier means a new settings domain, so on
/// the first launch after the rename this copies the old settings across. Keys
/// already set in the new domain are left alone.
enum SettingsMigration {
    private static let oldDomain = "app.driftboard.Driftboard"
    private static let doneKey = "migratedSettingsFromDriftboard"

    static func copyFromDriftboard() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: doneKey) else { return }
        if let old = defaults.persistentDomain(forName: oldDomain) {
            for (key, value) in old where defaults.object(forKey: key) == nil {
                defaults.set(value, forKey: key)
            }
        }
        defaults.set(true, forKey: doneKey)
    }
}
