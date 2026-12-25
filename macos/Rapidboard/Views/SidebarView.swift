import SwiftUI

/// The sidebar: smart lists of boards, then your folders, each with a count.
struct SidebarView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var library: BoardLibrary
    @State private var renamingFolder: BoardFolder?
    @State private var folderName = ""
    @State private var deletingFolder: BoardFolder?

    var body: some View {
        List(selection: Binding(
            get: { appState.sidebarSelection },
            set: { newValue in
                // Picking a list in the sidebar goes back to its boards.
                appState.sidebarSelection = newValue
                appState.closeBoard()
            })) {
            Section("Boards") {
                ForEach(SidebarItem.smartLists) { item in
                    SmartListRow(item: item, count: count(for: item))
                        .tag(item)
                }
            }
            Section("Folders") {
                ForEach(library.sortedFolders) { folder in
                    HStack {
                        Label(folder.name, systemImage: "folder")
                        Spacer()
                        Text("\(library.boardCount(in: folder.id))")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .tag(SidebarItem.folder(folder.id))
                    .contextMenu {
                        Button("Rename Folder…") { startRename(folder) }
                        Button("New Board in Folder") {
                            appState.sidebarSelection = .folder(folder.id)
                            appState.newBoard()
                        }
                        Divider()
                        Button("Delete Folder…", role: .destructive) { deletingFolder = folder }
                    }
                }
                if library.folders.isEmpty {
                    Text("Make a folder with the button above.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            Text(AppVersion.label)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .help("The version of Rapidboard you're running")
        }
        .toolbar {
            ToolbarItem {
                Button {
                    let id = appState.newFolder()
                    if let folder = library.folder(id) { startRename(folder) }
                } label: {
                    Label("New Folder", systemImage: "folder.badge.plus")
                }
                .help("New Folder")
            }
        }
        .alert("Rename Folder", isPresented: Binding(
            get: { renamingFolder != nil },
            set: { if !$0 { renamingFolder = nil } })) {
            TextField("Folder name", text: $folderName)
            Button("Rename") {
                if let folder = renamingFolder { library.renameFolder(folder.id, to: folderName) }
                renamingFolder = nil
            }
            Button("Cancel", role: .cancel) { renamingFolder = nil }
        }
        .confirmationDialog("Delete the folder “\(deletingFolder?.name ?? "")”?",
                            isPresented: Binding(get: { deletingFolder != nil }, set: { if !$0 { deletingFolder = nil } }),
                            titleVisibility: .visible) {
            Button("Delete Folder", role: .destructive) {
                if let folder = deletingFolder {
                    if appState.sidebarSelection == .folder(folder.id) { appState.sidebarSelection = .all }
                    library.deleteFolder(folder.id)
                }
                deletingFolder = nil
            }
            Button("Cancel", role: .cancel) { deletingFolder = nil }
        } message: {
            Text("The boards in it stay in All Boards.")
        }
    }

    private func startRename(_ folder: BoardFolder) {
        folderName = folder.name
        renamingFolder = folder
    }

    private func count(for item: SidebarItem) -> Int {
        let entries = library.entries
        switch item {
        case .all: return entries.filter { !$0.isDeleted }.count
        case .recents: return entries.filter { !$0.isDeleted && $0.lastOpened != nil }.count
        case .shared: return entries.filter { $0.isShared && !$0.isDeleted }.count
        case .favorites: return entries.filter { $0.isFavorite && !$0.isDeleted }.count
        case .recentlyDeleted: return entries.filter(\.isDeleted).count
        case .folder(let id): return library.boardCount(in: id)
        }
    }
}

/// A smart list row: a white symbol in a colored circle, the name and a count.
struct SmartListRow: View {
    let item: SidebarItem
    let count: Int

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: item.symbolName)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(Circle().fill(item.tint))
            Text(item.title)
            Spacer()
            Text("\(count)")
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }
}
