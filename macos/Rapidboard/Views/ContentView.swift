import SwiftUI

/// The main window: the board gallery with its sidebar, or an open board.
struct ContentView: View {
    @EnvironmentObject var appState: AppState
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 280)
        } detail: {
            if let id = appState.openBoardID {
                BoardScreen(boardID: id)
                    .id(id)
            } else {
                GalleryView(filter: appState.sidebarSelection ?? .all)
                    .id(appState.sidebarSelection ?? .all)
            }
        }
        .sheet(isPresented: $appState.showShortcuts) {
            ShortcutSheetView()
        }
    }
}
