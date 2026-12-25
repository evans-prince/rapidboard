import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// A grid of boards for one sidebar list.
struct GalleryView: View {
    let filter: SidebarItem

    @EnvironmentObject var library: BoardLibrary
    @EnvironmentObject var appState: AppState
    @State private var searchText = ""
    @State private var renameTarget: LibraryEntry?
    @State private var renameText = ""
    @State private var deleteTarget: LibraryEntry?
    @State private var confirmEmptyTrash = false
    @State private var dropTargeted = false

    private var entries: [LibraryEntry] {
        var list: [LibraryEntry]
        switch filter {
        case .all:
            list = library.entries.filter { !$0.isDeleted }.sorted { $0.modified > $1.modified }
        case .recents:
            list = Array(library.entries
                .filter { !$0.isDeleted && $0.lastOpened != nil }
                .sorted { ($0.lastOpened ?? .distantPast) > ($1.lastOpened ?? .distantPast) }
                .prefix(24))
        case .shared:
            list = library.entries.filter { $0.isShared && !$0.isDeleted }.sorted { $0.modified > $1.modified }
        case .favorites:
            list = library.entries.filter { $0.isFavorite && !$0.isDeleted }.sorted { $0.modified > $1.modified }
        case .recentlyDeleted:
            list = library.entries.filter(\.isDeleted)
                .sorted { ($0.deletedAt ?? .distantPast) > ($1.deletedAt ?? .distantPast) }
        case .folder(let id):
            list = library.entries.filter { $0.folderID == id && !$0.isDeleted }.sorted { $0.modified > $1.modified }
        }
        let query = searchText.trimmingCharacters(in: .whitespaces)
        if !query.isEmpty {
            list = list.filter { $0.title.localizedCaseInsensitiveContains(query) }
        }
        return list
    }

    var body: some View {
        ScrollView {
            if filter == .recentlyDeleted && !entries.isEmpty {
                Text("Boards here are removed for good \(BoardLibrary.trashRetentionDays) days after you delete them.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24)
                    .padding(.top, 16)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 320), spacing: 22)], spacing: 26) {
                ForEach(entries) { entry in
                    card(for: entry)
                }
            }
            .padding(24)
        }
        .overlay {
            if entries.isEmpty { emptyState }
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 14)
                    .stroke(Color.accentColor, lineWidth: 3)
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
        .navigationTitle(title)
        .searchable(text: $searchText, placement: .toolbar, prompt: "Search Boards")
        .toolbar { toolbarContent }
        .onDrop(of: [UTType.fileURL], isTargeted: $dropTargeted) { providers in
            handleDrop(providers)
        }
        .alert("Rename Board", isPresented: Binding(
            get: { renameTarget != nil },
            set: { if !$0 { renameTarget = nil } })) {
            TextField("Board name", text: $renameText)
            Button("Rename") {
                if let target = renameTarget { library.rename(target.id, to: renameText) }
                renameTarget = nil
            }
            Button("Cancel", role: .cancel) { renameTarget = nil }
        }
        .confirmationDialog("Delete “\(deleteTarget?.title ?? "")” for good?",
                            isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }),
                            titleVisibility: .visible) {
            Button("Delete Permanently", role: .destructive) {
                if let target = deleteTarget { library.deletePermanently(target.id) }
                deleteTarget = nil
            }
            Button("Cancel", role: .cancel) { deleteTarget = nil }
        } message: {
            Text("You can’t undo this.")
        }
        .confirmationDialog("Delete all boards in Recently Deleted?", isPresented: $confirmEmptyTrash,
                            titleVisibility: .visible) {
            Button("Delete All", role: .destructive) { library.emptyTrash() }
        } message: {
            Text("You can’t undo this.")
        }
    }

    private var title: String {
        if let id = filter.folderID { return library.folder(id)?.name ?? "Folder" }
        return filter.title
    }

    // MARK: - Pieces

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            if filter == .recentlyDeleted {
                Button("Delete All") { confirmEmptyTrash = true }
                    .disabled(entries.isEmpty)
            } else {
                Button {
                    appState.importBoardWithPanel()
                } label: {
                    Label("Open Shared Board", systemImage: "square.and.arrow.down")
                }
                .help("Open a board someone shared with you")
                Button {
                    appState.newBoard()
                } label: {
                    Label("New Board", systemImage: "plus")
                }
                .help("New Board")
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if !searchText.isEmpty {
            ContentUnavailableView.search(text: searchText)
        } else {
            switch filter {
            case .all, .recents:
                ContentUnavailableView {
                    Label("No Boards", systemImage: "square.on.square.dashed")
                } description: {
                    Text("Create a board to start. Press ⌘N.")
                } actions: {
                    Button("New Board") { appState.newBoard() }
                }
            case .shared:
                ContentUnavailableView("No Shared Boards", systemImage: "person.2",
                                       description: Text("Boards that people send you appear here. Double-click a .rapidboard file, or drop it on this window."))
            case .favorites:
                ContentUnavailableView("No Favorites", systemImage: "star",
                                       description: Text("Right-click a board and choose Add to Favorites."))
            case .recentlyDeleted:
                ContentUnavailableView("Nothing Here", systemImage: "trash",
                                       description: Text("Deleted boards stay here for \(BoardLibrary.trashRetentionDays) days."))
            case .folder:
                ContentUnavailableView {
                    Label("This Folder Is Empty", systemImage: "folder")
                } description: {
                    Text("Make a board here, or right-click a board and choose Move to Folder.")
                } actions: {
                    Button("New Board") { appState.newBoard() }
                }
            }
        }
    }

    @ViewBuilder
    private func card(for entry: LibraryEntry) -> some View {
        if entry.isDeleted {
            BoardCardView(entry: entry)
                .contextMenu {
                    Button("Recover") { library.recover(entry.id) }
                    Divider()
                    Button("Delete Permanently…", role: .destructive) { deleteTarget = entry }
                }
        } else {
            Button {
                appState.open(entry.id)
            } label: {
                BoardCardView(entry: entry)
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button("Open") { appState.open(entry.id) }
                Button("Rename…") {
                    renameText = entry.title
                    renameTarget = entry
                }
                Button("Duplicate") { library.duplicate(entry.id) }
                Button(entry.isFavorite ? "Remove from Favorites" : "Add to Favorites") {
                    library.setFavorite(entry.id, !entry.isFavorite)
                }
                Menu("Move to Folder") {
                    Button("No Folder") { library.move(entry.id, to: nil) }
                        .disabled(entry.folderID == nil)
                    if !library.folders.isEmpty { Divider() }
                    ForEach(library.sortedFolders) { folder in
                        Button(folder.name) { library.move(entry.id, to: folder.id) }
                            .disabled(entry.folderID == folder.id)
                    }
                    Divider()
                    Button("New Folder…") {
                        let id = library.createFolder()
                        library.move(entry.id, to: id)
                    }
                }
                Divider()
                Menu("Share") {
                    Button("Board File (editable in Rapidboard)…") { share(entry, as: .board) }
                    Button("PDF (anyone can view)…") { share(entry, as: .pdf) }
                    Button("Image (anyone can view)…") { share(entry, as: .png) }
                }
                Button("Export Board File…") { export(entry) }
                Divider()
                Button("Delete", role: .destructive) { library.moveToTrash(entry.id) }
            }
            .onDrag {
                dragProvider(for: entry)
            }
        }
    }

    // MARK: - Actions

    private func share(_ entry: LibraryEntry, as kind: ShareKind) {
        guard let board = library.loadBoard(entry.id) else { return }
        if let url = ShareFiles.write(board, as: kind) {
            SharingHelper.presentPicker(for: [url])
        }
    }

    private func export(_ entry: LibraryEntry) {
        guard let board = library.loadBoard(entry.id) else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = BoardFileFormat.fileName(for: board.title)
        panel.allowedContentTypes = BoardFileFormat.openableTypes
        panel.canCreateDirectories = true
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try BoardFileFormat.encode(board).write(to: url, options: .atomic)
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }

    /// Dragging a card to Finder, Mail or Messages hands over the board file.
    private func dragProvider(for entry: LibraryEntry) -> NSItemProvider {
        if let url = try? library.exportFile(for: entry.id), let provider = NSItemProvider(contentsOf: url) {
            return provider
        }
        return NSItemProvider()
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers where provider.canLoadObject(ofClass: URL.self) {
            accepted = true
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url, url.pathExtension.lowercased() == BoardFileFormat.fileExtension else { return }
                DispatchQueue.main.async {
                    AppState.shared.openSharedBoard(at: url)
                }
            }
        }
        return accepted
    }
}

/// One board in the gallery.
struct BoardCardView: View {
    let entry: LibraryEntry
    @EnvironmentObject var library: BoardLibrary
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                thumbnail
                    .frame(height: 150)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Color.primary.opacity(hovering ? 0.35 : 0.12), lineWidth: hovering ? 2 : 1)
                    )
                HStack(spacing: 4) {
                    if entry.isShared { badge("person.2.fill") }
                    if entry.isFavorite { badge("star.fill") }
                }
                .padding(8)
            }
            Text(entry.title)
                .font(.headline)
                .lineLimit(1)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .opacity(entry.isDeleted ? 0.7 : 1)
    }

    @ViewBuilder
    private var thumbnail: some View {
        let _ = library.thumbnailRevision
        if let image = library.thumbnail(for: entry.id) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
        } else {
            ZStack {
                Color(nsColor: Palette.canvas.nsColor)
                Image(systemName: "scribble.variable")
                    .font(.system(size: 34))
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private func badge(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(.white)
            .padding(5)
            .background(Circle().fill(Color.black.opacity(0.45)))
    }

    private var subtitle: String {
        if entry.isDeleted {
            let days = entry.daysUntilPurge
            return days == 1 ? "1 day left" : "\(days) days left"
        }
        return "Edited " + entry.modified.formatted(.relative(presentation: .named))
    }
}
