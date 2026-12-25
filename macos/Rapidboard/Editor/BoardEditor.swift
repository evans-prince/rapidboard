import AppKit
import Combine

extension Notification.Name {
    static let rapidboardWillTerminate = Notification.Name("RapidboardWillTerminate")
}

/// Holds one open board: its items, the selection, the current tool, the
/// viewport and undo. The canvas view draws from it and edits through it.
final class BoardEditor: ObservableObject {
    @Published var board: Board
    @Published var selection: Set<UUID> = []
    @Published var tool: Tool = .select
    @Published var zoom: CGFloat = 1
    @Published var offset: CGPoint = .zero
    @Published var penColor: RGBA = Palette.black
    @Published var penWidth: CGFloat = 3
    @Published var highlighterColor: RGBA = Palette.highlighter
    /// The look of the pen tool (pen, marker, crayon and so on).
    @Published var brush: InkBrush = .pen
    /// Which of the brush's five widths is chosen.
    @Published var brushWidthIndex: Int = 1

    /// The brush the current tool draws with.
    var activeBrush: InkBrush { tool == .highlighter ? .highlighter : brush }

    var inkWidth: CGFloat {
        let widths = activeBrush.widths
        return widths[max(0, min(widths.count - 1, brushWidthIndex))]
    }

    var inkColor: RGBA { activeBrush == .highlighter ? highlighterColor : penColor }
    @Published var editingItemID: UUID?
    /// The scene last shown, for stepping to the next one.
    @Published var currentSceneIndex: Int?
    /// The picture being cropped in the crop window.
    @Published var cropItemID: UUID?
    /// The timer gliding the view between scenes.
    var sceneAnimation: Timer?
    /// Shows the shape library window over the board.
    @Published var showShapeLibrary = false
    /// Shows the image library window over the board.
    @Published var showImageLibrary = false
    /// Shows the system Photos picker.
    @Published var showPhotosPicker = false
    /// The find bar at the top of the board.
    @Published var findVisible = false
    @Published var snapToGuides: Bool {
        didSet { UserDefaults.standard.set(snapToGuides, forKey: SettingsKeys.snapToGuides) }
    }

    /// True when the board file could not be read.
    let loadFailed: Bool
    let undoManager = UndoManager()
    weak var canvas: CanvasView?

    /// Size of the canvas view, kept up to date by the canvas.
    var viewportSize = CGSize(width: 1000, height: 700)
    /// False until the canvas has placed the board for the first time.
    var hasInitialViewport: Bool

    static let minZoom: CGFloat = 0.1
    static let maxZoom: CGFloat = 8
    static let zoomSteps: [CGFloat] = [0.1, 0.25, 0.33, 0.5, 0.67, 0.75, 1, 1.25, 1.5, 2, 3, 4, 6, 8]

    private var autosaveWork: DispatchWorkItem?
    private var interactionSnapshot: [BoardItem]?
    private var coalesceKey: String?
    private var coalesceDate = Date.distantPast
    private var lastThumbnailDate = Date.distantPast
    private var terminateObserver: NSObjectProtocol?
    private var isClosed = false
    var pasteCount = 0

    init(boardID: UUID) {
        let loaded = BoardLibrary.shared.loadBoard(boardID)
        let board = loaded ?? Board(id: boardID, title: "Missing Board")
        self.board = board
        self.loadFailed = loaded == nil
        // Version 1.5 turns Snap to Guides back on once, in case it was switched off by accident
        // from the grid button's menu.
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: "guidesResetV15") {
            defaults.set(true, forKey: "guidesResetV15")
            defaults.set(true, forKey: SettingsKeys.snapToGuides)
            for key in [SettingsKeys.guideCenters, SettingsKeys.guideEdges, SettingsKeys.guideSizing, SettingsKeys.guideSpacing] {
                defaults.removeObject(forKey: key)
            }
        }
        self.snapToGuides = defaults.object(forKey: SettingsKeys.snapToGuides) as? Bool ?? true
        if let viewport = board.viewport {
            self.zoom = viewport.zoom
            self.offset = viewport.offset
            self.hasInitialViewport = true
        } else {
            self.hasInitialViewport = false
        }
        undoManager.levelsOfUndo = 200
        if loaded != nil {
            BoardLibrary.shared.markOpened(boardID)
        }
        terminateObserver = NotificationCenter.default.addObserver(
            forName: .rapidboardWillTerminate, object: nil, queue: nil) { [weak self] _ in
                self?.close()
            }
    }

    // MARK: - Lookups

    var lookup: [UUID: BoardItem] { BoardRenderer.lookup(board.items) }

    func item(_ id: UUID) -> BoardItem? {
        board.items.first { $0.id == id }
    }

    func index(of id: UUID) -> Int? {
        board.items.firstIndex { $0.id == id }
    }

    var selectedItems: [BoardItem] {
        board.items.filter { selection.contains($0.id) }
    }

    var hasSelection: Bool { !selection.isEmpty }

    // MARK: - Changing items, with undo

    /// Replaces all items and registers one undo step.
    func setItems(_ newItems: [BoardItem], actionName: String) {
        let oldItems = board.items
        guard oldItems != newItems else { return }
        registerUndo(restoring: oldItems, actionName: actionName)
        apply(newItems)
    }

    private func registerUndo(restoring items: [BoardItem], actionName: String) {
        undoManager.registerUndo(withTarget: self) { editor in
            editor.undoRestore(items, actionName: actionName)
        }
        undoManager.setActionName(actionName)
        coalesceKey = nil
    }

    private func undoRestore(_ items: [BoardItem], actionName: String) {
        canvas?.endTextEditing()
        let current = board.items
        undoManager.registerUndo(withTarget: self) { editor in
            editor.undoRestore(current, actionName: actionName)
        }
        undoManager.setActionName(actionName)
        coalesceKey = nil
        apply(items)
    }

    private func apply(_ items: [BoardItem]) {
        board.items = items
        let ids = Set(items.map(\.id))
        if !selection.isSubset(of: ids) {
            selection = selection.intersection(ids)
        }
        didChange()
    }

    /// Changes items and registers an undo step. Changes that share a
    /// `coalesceKey` within a second and a half become one step, so dragging a
    /// color slider does not fill the undo history.
    func modify(_ actionName: String, coalesceKey key: String? = nil, _ change: (inout [BoardItem]) -> Void) {
        var items = board.items
        change(&items)
        guard items != board.items else { return }
        if let key, key == coalesceKey, Date().timeIntervalSince(coalesceDate) < 1.5 {
            apply(items)
            coalesceDate = Date()
            return
        }
        setItems(items, actionName: actionName)
        if let key {
            coalesceKey = key
            coalesceDate = Date()
        }
    }

    /// Changes each selected item. Locked items are skipped unless `includeLocked` is set.
    func modifySelected(_ actionName: String, coalesceKey: String? = nil, includeLocked: Bool = false,
                        _ change: (inout BoardItem) -> Void) {
        let ids = selection
        modify(actionName, coalesceKey: coalesceKey) { items in
            for i in items.indices where ids.contains(items[i].id) && (includeLocked || !items[i].locked) {
                change(&items[i])
                if items[i].autoHeight {
                    items[i].frame.size.height = TextLayout.fittedTextBoxHeight(for: items[i])
                }
            }
        }
    }

    // MARK: - Live interactions (drags)

    /// Remembers the items so a whole drag becomes one undo step.
    func beginInteraction() {
        if interactionSnapshot == nil {
            interactionSnapshot = board.items
        }
    }

    /// Changes items without registering undo. Used while dragging and typing.
    func liveUpdate(_ change: (inout [BoardItem]) -> Void) {
        change(&board.items)
        didChange()
    }

    func endInteraction(actionName: String) {
        guard let snapshot = interactionSnapshot else { return }
        interactionSnapshot = nil
        commit(from: snapshot, actionName: actionName)
    }

    /// Throws away a drag in progress.
    func cancelInteraction() {
        guard let snapshot = interactionSnapshot else { return }
        interactionSnapshot = nil
        apply(snapshot)
    }

    /// Registers one undo step that returns the board to `snapshot`.
    func commit(from snapshot: [BoardItem], actionName: String) {
        if snapshot != board.items {
            registerUndo(restoring: snapshot, actionName: actionName)
        }
        didChange()
    }

    func didChange() {
        board.modified = Date()
        scheduleAutosave()
    }

    // MARK: - Selection

    /// Adds the other members of any group in `ids`.
    func expandGroups(_ ids: Set<UUID>) -> Set<UUID> {
        let groups = Set(board.items.filter { ids.contains($0.id) }.compactMap(\.groupID))
        guard !groups.isEmpty else { return ids }
        let members = board.items.filter { item in item.groupID.map { groups.contains($0) } ?? false }.map(\.id)
        return ids.union(members)
    }

    func selectAll() {
        selection = Set(board.items.map(\.id))
    }

    func clearSelection() {
        if !selection.isEmpty { selection = [] }
    }

    // MARK: - Adding items

    var visibleBoardRect: CGRect {
        CGRect(x: -offset.x / zoom, y: -offset.y / zoom,
               width: viewportSize.width / zoom, height: viewportSize.height / zoom)
    }

    var visibleCenter: CGPoint { visibleBoardRect.center }

    /// Moves a new item's position along a little if another item already sits there.
    func freePlacement(near point: CGPoint) -> CGPoint {
        var p = point
        var tries = 0
        while tries < 20 && board.items.contains(where: { !$0.isConnector && $0.frame.center.distance(to: p) < 8 }) {
            p = p + CGPoint(x: 24, y: 24)
            tries += 1
        }
        return p
    }

    func insert(_ items: [BoardItem], actionName: String, select: Bool = true, undoable: Bool = true) {
        guard !items.isEmpty else { return }
        let newItems = board.items + items
        if undoable {
            setItems(newItems, actionName: actionName)
        } else {
            apply(newItems)
        }
        if select {
            selection = Set(items.map(\.id))
        }
    }

    var defaultStickyColor: RGBA {
        let index = UserDefaults.standard.integer(forKey: SettingsKeys.stickyColorIndex)
        return Palette.stickyColors.indices.contains(index) ? Palette.stickyColors[index] : Palette.stickyColors[0]
    }

    func makeSticky(at point: CGPoint?) -> BoardItem {
        var item = BoardItem.sticky(center: freePlacement(near: point ?? visibleCenter), color: defaultStickyColor)
        InsertStyles.apply(to: &item)
        return item
    }

    func makeTextBox(at point: CGPoint?) -> BoardItem {
        var item = BoardItem.textBox(center: freePlacement(near: point ?? visibleCenter))
        InsertStyles.apply(to: &item)
        item.frame.size.height = TextLayout.fittedTextBoxHeight(for: item)
        return item
    }

    func makeShape(_ kind: ShapeKind, at point: CGPoint?) -> BoardItem {
        BoardItem.shape(kind, center: freePlacement(near: point ?? visibleCenter))
    }

    /// Adds a sticky note and starts typing in it.
    func addSticky(at point: CGPoint? = nil) {
        add(makeSticky(at: point), actionName: "Add Sticky Note", edit: true)
    }

    /// Adds a text box and starts typing in it.
    func addText(at point: CGPoint? = nil) {
        add(makeTextBox(at: point), actionName: "Add Text", edit: true)
    }

    func addShape(_ kind: ShapeKind, at point: CGPoint? = nil) {
        var item = makeShape(kind, at: point)
        InsertStyles.apply(to: &item)
        add(item, actionName: "Add \(kind.title)", edit: false)
        RecentShapes.record("shape:" + kind.rawValue)
    }

    /// Adds a 150 by 150 square (or rounded square), which stretches into any rectangle.
    func addSquare(rounded: Bool = false, at point: CGPoint? = nil) {
        var item = makeShape(rounded ? .roundedRectangle : .rectangle, at: point)
        item.frame = CGRect(center: item.frame.center, size: CGSize(width: 150, height: 150))
        InsertStyles.apply(to: &item)
        add(item, actionName: rounded ? "Add Rounded Square" : "Add Square", edit: false)
        RecentShapes.record(rounded ? "roundedSquare" : "square")
    }

    /// Adds a shape from the shape library.
    func addLibraryShape(_ icon: LibraryIcon, at point: CGPoint? = nil) {
        var item = BoardItem.libraryShape(icon.shape, center: freePlacement(near: point ?? visibleCenter))
        InsertStyles.apply(to: &item)
        add(item, actionName: "Add \(icon.title)", edit: false)
        RecentShapes.record("library:" + icon.name)
    }

    /// Adds a free-standing line in the middle of the view, rising to the right.
    func addLine(style: ConnectorStyle, endHead: ArrowHead, at point: CGPoint? = nil) {
        let center = point ?? visibleCenter
        let half = CGPoint(x: 90, y: -70)
        var item = BoardItem.connector(from: .free(center - half), to: .free(center + half),
                                       style: style, endHead: endHead)
        if style == .curved {
            item.connector?.bend = CGPoint(x: -40, y: -40)
        }
        let name = endHead == .none ? (style == .curved ? "Add Curve" : "Add Line") : "Add Arrow"
        add(item, actionName: name, edit: false)
        RecentShapes.record(endHead == .none ? (style == .curved ? "curve" : "line") : "arrow")
    }

    /// Adds a note card and starts typing in it.
    func addCard(at point: CGPoint? = nil) {
        var item = BoardItem.card(center: freePlacement(near: point ?? visibleCenter))
        item.frame.size.height = TextLayout.fittedTextBoxHeight(for: item)
        add(item, actionName: "Add Card", edit: true)
    }

    /// Adds a 3 by 3 table and starts typing in its first cell.
    func addTable(at point: CGPoint? = nil) {
        add(BoardItem.table(center: freePlacement(near: point ?? visibleCenter)), actionName: "Add Table", edit: true)
    }

    private func add(_ item: BoardItem, actionName: String, edit: Bool) {
        canvas?.endTextEditing()
        let before = board.items
        insert([item], actionName: actionName, undoable: false)
        tool = .select
        if edit, let canvas {
            canvas.beginTextEditing(item.id, cell: item.kind == .table ? (row: 0, column: 0) : nil,
                                    snapshotBefore: before, actionName: actionName)
        } else {
            commit(from: before, actionName: actionName)
        }
    }

    func beginEditingSelection() {
        guard selection.count == 1, let id = selection.first else { return }
        canvas?.beginTextEditing(id)
    }

    // MARK: - Deleting

    func deleteSelection(actionName: String = "Delete") {
        let removable = Set(selectedItems.filter { !$0.locked }.map(\.id))
        guard !removable.isEmpty else {
            if hasSelection { NSSound.beep() }
            return
        }
        modify(actionName) { items in
            items.removeAll { removable.contains($0.id) }
            // Connectors attached to a removed item go too.
            items.removeAll { item in
                guard let data = item.connector else { return false }
                let ends = [data.start.itemID, data.end.itemID].compactMap { $0 }
                return ends.contains { removable.contains($0) }
            }
        }
        selection.subtract(removable)
    }

    // MARK: - Board settings

    func rename(_ title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != board.title else { return }
        board.title = trimmed
        didChange()
    }

    func setBackground(_ background: BoardBackground) {
        guard board.background != background else { return }
        board.background = background
        didChange()
    }

    func toggleGrid() {
        setBackground(board.background == .plain ? .dots : .plain)
    }

    // MARK: - Viewport

    func setZoom(_ newZoom: CGFloat, anchor: CGPoint? = nil) {
        let z = min(max(newZoom, Self.minZoom), Self.maxZoom)
        let a = anchor ?? CGPoint(x: viewportSize.width / 2, y: viewportSize.height / 2)
        let boardPoint = (a - offset) / zoom
        zoom = z
        offset = a - boardPoint * z
    }

    func zoomIn() {
        setZoom(Self.zoomSteps.first { $0 > zoom + 0.001 } ?? Self.maxZoom)
    }

    func zoomOut() {
        setZoom(Self.zoomSteps.last { $0 < zoom - 0.001 } ?? Self.minZoom)
    }

    func actualSize() {
        setZoom(1)
    }

    func zoom(toFit rect: CGRect, maxZoom: CGFloat = 1.5) {
        let margin: CGFloat = 60
        let zx = (viewportSize.width - margin * 2) / max(rect.width, 1)
        let zy = (viewportSize.height - margin * 2) / max(rect.height, 1)
        let z = min(max(min(zx, zy), Self.minZoom), maxZoom)
        zoom = z
        offset = CGPoint(x: viewportSize.width / 2 - rect.midX * z, y: viewportSize.height / 2 - rect.midY * z)
    }

    func zoomToFit() {
        if let bounds = BoardExporter.contentBounds(of: board.items, lookup: lookup) {
            zoom(toFit: bounds)
        } else {
            zoom = 1
            offset = CGPoint(x: viewportSize.width / 2, y: viewportSize.height / 2)
        }
    }

    func zoomToSelection() {
        let lk = lookup
        guard let bounds = selectedItems.map({ BoardRenderer.visualBounds(of: $0, items: lk) }).unionRect else {
            zoomToFit()
            return
        }
        zoom(toFit: bounds, maxZoom: 3)
    }

    func pan(by delta: CGPoint) {
        offset = offset + delta
    }

    // MARK: - Saving

    func scheduleAutosave() {
        autosaveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        autosaveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: work)
    }

    /// The board as it should be saved or shared, including the current view.
    var snapshot: Board {
        var copy = board
        copy.viewport = Viewport(offset: offset, zoom: zoom)
        return copy
    }

    func saveNow(forceThumbnail: Bool = false) {
        guard !loadFailed else { return }
        autosaveWork?.cancel()
        autosaveWork = nil
        let board = snapshot
        var thumbnail: NSImage?
        if forceThumbnail || Date().timeIntervalSince(lastThumbnailDate) > 5 {
            thumbnail = BoardExporter.thumbnail(of: board, dark: canvas?.isDark ?? false)
            lastThumbnailDate = Date()
        }
        BoardLibrary.shared.save(board, thumbnail: thumbnail)
    }

    /// Saves and stops listening for app events. Called when the board closes.
    func close() {
        guard !isClosed else { return }
        isClosed = true
        canvas?.endTextEditing()
        saveNow(forceThumbnail: true)
        if let terminateObserver {
            NotificationCenter.default.removeObserver(terminateObserver)
        }
        terminateObserver = nil
    }
}
