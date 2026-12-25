import AppKit
import Combine
import Foundation

/// What the gallery needs to know about a board without loading it.
struct LibraryEntry: Codable, Identifiable, Equatable {
    var id: UUID
    var title: String
    var created: Date
    var modified: Date
    var lastOpened: Date?
    var isFavorite = false
    /// Set when the board is in Recently Deleted.
    var deletedAt: Date?
    /// True for boards that came from a shared file.
    var isShared = false
    var itemCount = 0
    /// The folder the board is filed in, if any.
    var folderID: UUID?

    var isDeleted: Bool { deletedAt != nil }

    /// Days left before a deleted board is removed for good.
    var daysUntilPurge: Int {
        guard let deletedAt else { return 0 }
        let elapsed = Date().timeIntervalSince(deletedAt) / 86_400
        return max(0, BoardLibrary.trashRetentionDays - Int(elapsed))
    }
}

/// A folder in the sidebar. Boards point to their folder with `folderID`.
struct BoardFolder: Codable, Identifiable, Hashable {
    var id: UUID
    var name: String
    var created: Date
}

/// Stores every board as its own `.rapidboard` file in Application Support,
/// with a small index for the gallery and a PNG thumbnail per board.
final class BoardLibrary: ObservableObject {
    static let shared = BoardLibrary()
    static let trashRetentionDays = 30

    @Published private(set) var entries: [LibraryEntry] = []
    @Published private(set) var folders: [BoardFolder] = []
    /// Bumped when a thumbnail changes so gallery cards refresh.
    @Published private(set) var thumbnailRevision = 0

    let rootURL: URL
    private let boardsURL: URL
    private let thumbnailsURL: URL
    private let indexURL: URL
    private let foldersURL: URL
    private let ioQueue = DispatchQueue(label: "app.rapidboard.library-io")
    private let thumbnailCache = NSCache<NSString, NSImage>()
    private let fileManager = FileManager.default

    /// The app used to be called Driftboard and kept its boards in
    /// Application Support/Driftboard. On the first launch after the rename,
    /// copy that folder (the old one stays as a backup) and give each board
    /// file the new extension.
    private static func moveBoardsFromDriftboard(support: URL, to newRoot: URL) {
        let fm = FileManager.default
        let oldRoot = support.appendingPathComponent("Driftboard", isDirectory: true)
        guard !fm.fileExists(atPath: newRoot.path), fm.fileExists(atPath: oldRoot.path) else { return }
        do {
            try fm.copyItem(at: oldRoot, to: newRoot)
        } catch {
            return
        }
        let boards = newRoot.appendingPathComponent("Boards", isDirectory: true)
        let files = (try? fm.contentsOfDirectory(at: boards, includingPropertiesForKeys: nil)) ?? []
        for url in files where BoardFileFormat.legacyExtensions.contains(url.pathExtension.lowercased()) {
            let renamed = url.deletingPathExtension().appendingPathExtension(BoardFileFormat.fileExtension)
            try? fm.moveItem(at: url, to: renamed)
        }
    }

    private init() {
        let support = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                     appropriateFor: nil, create: true))
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        rootURL = support.appendingPathComponent("Rapidboard", isDirectory: true)
        Self.moveBoardsFromDriftboard(support: support, to: rootURL)
        boardsURL = rootURL.appendingPathComponent("Boards", isDirectory: true)
        thumbnailsURL = rootURL.appendingPathComponent("Thumbnails", isDirectory: true)
        indexURL = rootURL.appendingPathComponent("index.json")
        foldersURL = rootURL.appendingPathComponent("folders.json")
        try? fileManager.createDirectory(at: boardsURL, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: thumbnailsURL, withIntermediateDirectories: true)
        loadIndex()
        loadFolders()
        purgeExpiredTrash()
        // Only a brand-new library gets a board made for it: the welcome board.
        // Launch never adds an empty board when boards already exist.
        if entries.isEmpty {
            createWelcomeBoard()
        }
    }

    // MARK: - Paths

    func boardURL(_ id: UUID) -> URL {
        boardsURL.appendingPathComponent(id.uuidString).appendingPathExtension(BoardFileFormat.fileExtension)
    }

    private func thumbnailURL(_ id: UUID) -> URL {
        thumbnailsURL.appendingPathComponent(id.uuidString).appendingPathExtension("png")
    }

    func entry(_ id: UUID) -> LibraryEntry? {
        entries.first { $0.id == id }
    }

    // MARK: - Index

    private func loadIndex() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: indexURL),
           let saved = try? decoder.decode([LibraryEntry].self, from: data) {
            // Keep only entries whose board file still exists.
            entries = saved.filter { fileManager.fileExists(atPath: boardURL($0.id).path) }
        }
        // Pick up board files that are missing from the index.
        let known = Set(entries.map(\.id))
        let files = (try? fileManager.contentsOfDirectory(at: boardsURL, includingPropertiesForKeys: nil)) ?? []
        for url in files where url.pathExtension == BoardFileFormat.fileExtension {
            guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent),
                  !known.contains(id),
                  let data = try? Data(contentsOf: url),
                  let board = try? BoardFileFormat.decode(data) else { continue }
            entries.append(LibraryEntry(id: id, title: board.title, created: board.created,
                                        modified: board.modified, itemCount: board.items.count))
        }
        writeIndex()
    }

    private func writeIndex() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(entries) else { return }
        let url = indexURL
        ioQueue.async {
            try? data.write(to: url, options: .atomic)
        }
    }

    private func loadFolders() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: foldersURL),
           let saved = try? decoder.decode([BoardFolder].self, from: data) {
            folders = saved
        }
    }

    private func writeFolders() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(folders) else { return }
        let url = foldersURL
        ioQueue.async {
            try? data.write(to: url, options: .atomic)
        }
    }

    // MARK: - Folders

    func folder(_ id: UUID) -> BoardFolder? {
        folders.first { $0.id == id }
    }

    /// Folders sorted by name, as shown in the sidebar.
    var sortedFolders: [BoardFolder] {
        folders.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    @discardableResult
    func createFolder(named name: String? = nil) -> UUID {
        let names = Set(folders.map(\.name))
        var candidate = name ?? "New Folder"
        var n = 2
        while names.contains(candidate) {
            candidate = (name ?? "New Folder") + " \(n)"
            n += 1
        }
        let folder = BoardFolder(id: UUID(), name: candidate, created: Date())
        folders.append(folder)
        writeFolders()
        return folder.id
    }

    func renameFolder(_ id: UUID, to newName: String) {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[index].name = name
        writeFolders()
    }

    /// Removes a folder. Its boards stay in All Boards.
    func deleteFolder(_ id: UUID) {
        folders.removeAll { $0.id == id }
        for index in entries.indices where entries[index].folderID == id {
            entries[index].folderID = nil
        }
        writeFolders()
        writeIndex()
    }

    func move(_ boardID: UUID, to folderID: UUID?) {
        updateEntry(boardID) { $0.folderID = folderID }
    }

    func boardCount(in folderID: UUID) -> Int {
        entries.filter { $0.folderID == folderID && !$0.isDeleted }.count
    }

    private func updateEntry(_ id: UUID, _ change: (inout LibraryEntry) -> Void) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        change(&entries[index])
        writeIndex()
    }

    // MARK: - Reading and writing boards

    func loadBoard(_ id: UUID) -> Board? {
        ioQueue.sync {} // let pending writes finish first
        guard let data = try? Data(contentsOf: boardURL(id)),
              var board = try? BoardFileFormat.decode(data) else { return nil }
        board.id = id
        return board
    }

    /// Saves a board in the background. Pass a thumbnail to refresh the gallery card.
    func save(_ board: Board, thumbnail: NSImage? = nil) {
        updateEntry(board.id) { entry in
            entry.title = board.title
            entry.modified = board.modified
            entry.itemCount = board.items.count
        }
        let url = boardURL(board.id)
        ioQueue.async {
            // No preview picture for the library copy: drawing stays on the main thread.
            if let data = try? BoardFileFormat.encode(board, includePreview: false) {
                try? data.write(to: url, options: .atomic)
            }
        }
        if let thumbnail {
            storeThumbnail(thumbnail, for: board.id)
        }
    }

    /// Waits until every queued write is on disk.
    func flush() {
        ioQueue.sync {}
    }

    private func writeBoardNow(_ board: Board) {
        if let data = try? BoardFileFormat.encode(board, includePreview: false) {
            ioQueue.sync {
                try? data.write(to: boardURL(board.id), options: .atomic)
            }
        }
    }

    // MARK: - Thumbnails

    func thumbnail(for id: UUID) -> NSImage? {
        let key = id.uuidString as NSString
        if let cached = thumbnailCache.object(forKey: key) { return cached }
        guard let image = NSImage(contentsOf: thumbnailURL(id)) else { return nil }
        thumbnailCache.setObject(image, forKey: key)
        return image
    }

    private func storeThumbnail(_ image: NSImage, for id: UUID) {
        thumbnailCache.setObject(image, forKey: id.uuidString as NSString)
        thumbnailRevision += 1
        let url = thumbnailURL(id)
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return }
        ioQueue.async {
            try? png.write(to: url, options: .atomic)
        }
    }

    private func refreshThumbnail(for board: Board) {
        if let image = BoardExporter.thumbnail(of: board) {
            storeThumbnail(image, for: board.id)
        }
    }

    // MARK: - Board management

    @discardableResult
    func createBoard(title: String? = nil, folderID: UUID? = nil) -> UUID {
        let background = BoardBackground(rawValue: UserDefaults.standard.string(forKey: SettingsKeys.defaultBackground) ?? "") ?? .dots
        let board = Board(title: title ?? nextUntitledName(), background: background)
        var entry = LibraryEntry(id: board.id, title: board.title, created: board.created,
                                 modified: board.modified, lastOpened: Date())
        entry.folderID = folderID
        entries.append(entry)
        writeIndex()
        writeBoardNow(board)
        return board.id
    }

    /// "Untitled", then "Untitled 2", "Untitled 3"… using the lowest number that no
    /// board in the library uses. Boards in Recently Deleted don't count.
    private func nextUntitledName() -> String {
        let titles = Set(entries.filter { !$0.isDeleted }.map(\.title))
        if !titles.contains("Untitled") { return "Untitled" }
        var n = 2
        while titles.contains("Untitled \(n)") { n += 1 }
        return "Untitled \(n)"
    }

    func rename(_ id: UUID, to newTitle: String) {
        let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, var board = loadBoard(id) else { return }
        board.title = title
        board.modified = Date()
        updateEntry(id) { $0.title = title; $0.modified = board.modified }
        writeBoardNow(board)
    }

    @discardableResult
    func duplicate(_ id: UUID) -> UUID? {
        guard var board = loadBoard(id) else { return nil }
        board.id = UUID()
        board.title = board.title + " copy"
        board.created = Date()
        board.modified = Date()
        var entry = LibraryEntry(id: board.id, title: board.title, created: board.created,
                                 modified: board.modified, itemCount: board.items.count)
        entry.folderID = self.entry(id)?.folderID
        entries.append(entry)
        writeIndex()
        writeBoardNow(board)
        refreshThumbnail(for: board)
        return board.id
    }

    func setFavorite(_ id: UUID, _ favorite: Bool) {
        updateEntry(id) { $0.isFavorite = favorite }
    }

    func markOpened(_ id: UUID) {
        updateEntry(id) { $0.lastOpened = Date() }
    }

    /// Moves a board to Recently Deleted. It can be recovered for 30 days.
    func moveToTrash(_ id: UUID) {
        updateEntry(id) { $0.deletedAt = Date() }
    }

    func recover(_ id: UUID) {
        updateEntry(id) { $0.deletedAt = nil }
    }

    /// Removes a board and its files for good.
    func deletePermanently(_ id: UUID) {
        entries.removeAll { $0.id == id }
        writeIndex()
        thumbnailCache.removeObject(forKey: id.uuidString as NSString)
        let urls = [boardURL(id), thumbnailURL(id)]
        ioQueue.async {
            for url in urls { try? FileManager.default.removeItem(at: url) }
        }
    }

    func emptyTrash() {
        for entry in entries where entry.isDeleted {
            deletePermanently(entry.id)
        }
    }

    private func purgeExpiredTrash() {
        for entry in entries where entry.isDeleted && entry.daysUntilPurge == 0 {
            deletePermanently(entry.id)
        }
    }

    // MARK: - Sharing

    /// Copies a shared board file into the library and returns its new id.
    /// The board always gets a fresh id so it never overwrites an existing board.
    func importBoard(from url: URL) throws -> UUID {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        var board = try BoardFileFormat.decode(data)
        board.id = UUID()
        if board.title.trimmingCharacters(in: .whitespaces).isEmpty {
            board.title = url.deletingPathExtension().lastPathComponent
        }
        entries.append(LibraryEntry(id: board.id, title: board.title, created: board.created,
                                    modified: board.modified, lastOpened: Date(),
                                    isShared: true, itemCount: board.items.count))
        writeIndex()
        writeBoardNow(board)
        refreshThumbnail(for: board)
        return board.id
    }

    /// Writes a copy of the board, named after its title, to a temporary folder
    /// (or `directory`) and returns its URL. Used for sharing and exporting.
    func exportFile(for id: UUID, to directory: URL? = nil) throws -> URL {
        guard let board = loadBoard(id) else { throw BoardFileError.notABoard }
        return try Self.writeShareFile(for: board, to: directory)
    }

    static func writeShareFile(for board: Board, to directory: URL? = nil) throws -> URL {
        let folder: URL
        if let directory {
            folder = directory
        } else {
            folder = FileManager.default.temporaryDirectory
                .appendingPathComponent("RapidboardShare", isDirectory: true)
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        let url = folder.appendingPathComponent(BoardFileFormat.fileName(for: board.title))
        try BoardFileFormat.encode(board).write(to: url, options: .atomic)
        return url
    }

    // MARK: - First launch

    private func createWelcomeBoard() {
        var board = Board(title: "Welcome to Rapidboard", background: .dots)
        var note = BoardItem.sticky(center: CGPoint(x: 0, y: 0), color: Palette.stickyColors[0])
        note.text = "Press S for a sticky note, T for text, R for a rectangle"
        var tip = BoardItem.sticky(center: CGPoint(x: 260, y: 0), color: Palette.stickyColors[4])
        tip.text = "Press / and type a name to add anything. Press ? for every shortcut"
        var share = BoardItem.sticky(center: CGPoint(x: 520, y: 0), color: Palette.stickyColors[5])
        share.text = "Share a board as a file with the Share button"
        var link = BoardItem.connector(
            from: ConnectorEnd(itemID: note.id, side: .right, point: .zero),
            to: ConnectorEnd(itemID: tip.id, side: .left, point: .zero),
            style: .curved, endHead: .arrow)
        link.frame = .zero
        board.items = [note, tip, share, link]
        entries.append(LibraryEntry(id: board.id, title: board.title, created: board.created,
                                    modified: board.modified, itemCount: board.items.count))
        writeIndex()
        writeBoardNow(board)
        // Draw the thumbnail once the app has finished launching.
        DispatchQueue.main.async { [weak self] in
            self?.refreshThumbnail(for: board)
        }
    }
}
