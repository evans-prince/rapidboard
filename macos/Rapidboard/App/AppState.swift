import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum SidebarItem: Hashable, Identifiable {
    case all, recents, shared, favorites, recentlyDeleted
    case folder(UUID)

    static let smartLists: [SidebarItem] = [.all, .recents, .shared, .favorites, .recentlyDeleted]

    var id: String {
        switch self {
        case .all: return "all"
        case .recents: return "recents"
        case .shared: return "shared"
        case .favorites: return "favorites"
        case .recentlyDeleted: return "recentlyDeleted"
        case .folder(let id): return "folder-" + id.uuidString
        }
    }

    /// The title of a smart list. Folders use their own name.
    var title: String {
        switch self {
        case .all: return "All Boards"
        case .recents: return "Recents"
        case .shared: return "Shared"
        case .favorites: return "Favorites"
        case .recentlyDeleted: return "Recently Deleted"
        case .folder: return "Folder"
        }
    }

    var symbolName: String {
        switch self {
        case .all: return "square.grid.2x2.fill"
        case .recents: return "clock.fill"
        case .shared: return "person.2.fill"
        case .favorites: return "star.fill"
        case .recentlyDeleted: return "trash.fill"
        case .folder: return "folder"
        }
    }

    /// Rapidboard's own colors for the sidebar badges.
    var tint: Color {
        switch self {
        case .all: return Color(red: 0.31, green: 0.36, blue: 0.84)
        case .recents: return Color(red: 0.95, green: 0.55, blue: 0.20)
        case .shared: return Color(red: 0.10, green: 0.64, blue: 0.62)
        case .favorites: return Color(red: 0.93, green: 0.71, blue: 0.13)
        case .recentlyDeleted: return Color(white: 0.55)
        case .folder: return .accentColor
        }
    }

    var folderID: UUID? {
        if case .folder(let id) = self { return id }
        return nil
    }
}

/// App-wide navigation state for the single main window.
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var sidebarSelection: SidebarItem? = .all
    @Published var openBoardID: UUID?
    @Published var showShortcuts = false

    private init() {}

    func open(_ id: UUID) {
        openBoardID = id
    }

    func closeBoard() {
        openBoardID = nil
    }

    func newBoard() {
        let folder = sidebarSelection?.folderID
        let id = BoardLibrary.shared.createBoard(folderID: folder)
        if sidebarSelection == .recentlyDeleted || sidebarSelection == .shared {
            sidebarSelection = .all
        }
        openBoardID = id
    }

    /// Makes a folder and selects it. Returns its id so the sidebar can offer to rename it.
    @discardableResult
    func newFolder() -> UUID {
        let id = BoardLibrary.shared.createFolder()
        sidebarSelection = .folder(id)
        openBoardID = nil
        return id
    }

    /// Imports a shared `.rapidboard` file and opens it.
    func openSharedBoard(at url: URL) {
        do {
            let id = try BoardLibrary.shared.importBoard(from: url)
            sidebarSelection = .shared
            openBoardID = id
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn’t open “\(url.lastPathComponent)”"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    func importBoardWithPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = BoardFileFormat.openableTypes
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.prompt = "Open"
        panel.message = "Choose a board someone shared with you."
        panel.begin { [weak self] response in
            guard response == .OK else { return }
            for url in panel.urls {
                self?.openSharedBoard(at: url)
            }
        }
    }
}


/// The app's version, shown in the sidebar and Settings so you can tell which build is running.
enum AppVersion {
    static var label: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "Rapidboard \(version) (\(build))"
    }
}
