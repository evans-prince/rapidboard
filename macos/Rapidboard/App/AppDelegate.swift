import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Touch the library early so the welcome board and index are ready.
        _ = BoardLibrary.shared
    }

    /// Called when a `.rapidboard` (or older `.driftboard`) file is double-clicked, dropped on the Dock
    /// icon or opened from AirDrop, Messages or Mail.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where BoardFileFormat.isBoardFile(url) {
            AppState.shared.openSharedBoard(at: url)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        NotificationCenter.default.post(name: .rapidboardWillTerminate, object: nil)
        BoardLibrary.shared.flush()
    }
}
