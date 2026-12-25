import AppKit
import PhotosUI
import SwiftUI

/// An open board: the canvas, the toolbar, the format bar, the find bar and the
/// controls at the bottom corners.
struct BoardScreen: View {
    @StateObject private var editor: BoardEditor
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var shortcuts: ShortcutStore
    @State private var showShapes = false
    @State private var photoItems: [PhotosPickerItem] = []

    init(boardID: UUID) {
        _editor = StateObject(wrappedValue: BoardEditor(boardID: boardID))
    }

    var body: some View {
        Group {
            if editor.loadFailed {
                ContentUnavailableView {
                    Label("Couldn’t Open This Board", systemImage: "exclamationmark.triangle")
                } description: {
                    Text("The board file is missing or damaged.")
                } actions: {
                    Button("Back to Boards") { appState.closeBoard() }
                }
            } else {
                ZStack(alignment: .top) {
                    CanvasRepresentable(editor: editor)
                    VStack(spacing: 8) {
                        if editor.findVisible {
                            FindBar(editor: editor)
                        }
                    }
                    .padding(.top, 10)
                    VStack {
                        Spacer()
                        HStack(alignment: .bottom) {
                            ZoomControl(editor: editor)
                            Spacer()
                            if editor.tool.isDrawingTool {
                                DrawingPalette(editor: editor)
                            } else {
                                ToolHint(editor: editor)
                            }
                            Spacer()
                            BoardControls(editor: editor)
                        }
                        .padding(12)
                    }
                }
            }
        }
        .navigationTitle(Binding(get: { editor.board.title }, set: { editor.rename($0) }))
        .toolbarTitleMenu {
            RenameButton()
        }
        .toolbar { toolbarContent }
        .focusedSceneObject(editor)
        .toolbarBackground(editor.board.canvasColor?.color ?? Color.clear, for: .windowToolbar)
        .toolbarBackground(editor.board.canvasColor == nil ? Visibility.automatic : Visibility.visible, for: .windowToolbar)
        .sheet(isPresented: $editor.showShapeLibrary) {
            ShapeLibraryView(editor: editor)
        }
        .sheet(isPresented: $editor.showImageLibrary) {
            ImageLibraryView(editor: editor)
        }
        .sheet(isPresented: Binding(get: { editor.cropItemID != nil },
                                    set: { if !$0 { editor.cropItemID = nil } })) {
            if let id = editor.cropItemID {
                ImageCropView(editor: editor, itemID: id)
            }
        }
        .photosPicker(isPresented: $editor.showPhotosPicker, selection: $photoItems,
                      maxSelectionCount: 20, matching: .images)
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }
            let chosen = items
            photoItems = []
            Task { @MainActor in
                var photos: [Data] = []
                for item in chosen {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        photos.append(data)
                    }
                }
                editor.insertPhotos(photos)
            }
        }
        .onDisappear { editor.close() }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button {
                appState.closeBoard()
            } label: {
                Label("Boards", systemImage: "chevron.left")
            }
            .help("Back to boards")
        }

        ToolbarItem(placement: .principal) {
            Button {
                editor.showImageLibrary = true
            } label: {
                Label("Gallery", systemImage: "photo.stack")
            }
            .help("Gallery: pictures from the image library and your Photos")
        }

        ToolbarItem(placement: .principal) {
            ControlGroup {
                Button {
                    editor.tool = editor.tool.isDrawingTool ? .select : .pen
                    if editor.tool.isDrawingTool { editor.clearSelection() }
                } label: {
                    Label("Draw", systemImage: editor.tool.isDrawingTool ? "pencil.tip.crop.circle.fill" : "pencil.tip.crop.circle")
                }
                .help("Draw (\(shortcuts.displayString(for: .toolPen)))")

                Button {
                    editor.addText()
                } label: {
                    Label("Text Box", systemImage: "character.textbox")
                }
                .help(help("Text box", .insertText))

                Button {
                    showShapes.toggle()
                } label: {
                    Label("Shapes", systemImage: "square.on.circle")
                }
                .help("Shapes and lines")
                .popover(isPresented: $showShapes, arrowEdge: .bottom) {
                    ShapePickerView(editor: editor) { showShapes = false }
                }

                Button {
                    editor.addSticky()
                } label: {
                    Label("Sticky Note", systemImage: "note.text")
                }
                .help(help("Sticky note", .insertSticky))

                Button {
                    editor.addTable()
                } label: {
                    Label("Table", systemImage: "tablecells")
                }
                .help(help("Table", .insertTable))

                Menu {
                    Button {
                        editor.showPhotosPicker = true
                    } label: {
                        Label("Photos…", systemImage: "photo.on.rectangle")
                    }
                    Button {
                        editor.showImageLibrary = true
                    } label: {
                        Label("Image Library…", systemImage: "face.smiling")
                    }
                    Divider()
                    Button {
                        editor.insertMediaWithPanel()
                    } label: {
                        Label("Photo, PDF or File…", systemImage: "folder")
                    }
                } label: {
                    Label("Attach", systemImage: "paperclip")
                }
                .menuIndicator(.hidden)
                .help("Add a photo, a picture from the image library, a PDF or any file")
            }
        }

        ToolbarItemGroup(placement: .primaryAction) {
            Menu {
                Section("Editable") {
                    Button("Board File for Rapidboard…") { editor.share(.board) }
                }
                Section("View only, opens on any phone or computer") {
                    Button("PDF…") { editor.share(.pdf) }
                    Button("Image (PNG)…") { editor.share(.png) }
                }
                Divider()
                Button("Export Board File…") { editor.exportWithPanel(.board) }
                Button("Export as PDF…") { editor.exportWithPanel(.pdf) }
                Button("Export as PNG…") { editor.exportWithPanel(.png) }
                Button("Export Scenes as PDF…") { editor.exportWithPanel(.scenesPDF) }
                    .disabled(editor.board.scenes.isEmpty)
                Divider()
                Button("Print…") { editor.printBoard() }
                Button("Print Scenes…") { editor.printBoard(scenes: true) }
                    .disabled(editor.board.scenes.isEmpty)
            } label: {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            .help("Share this board")

            Button {
                appState.newBoard()
            } label: {
                Label("New Board", systemImage: "square.and.pencil")
            }
            .help("New board")
        }
    }

    private func help(_ title: String, _ action: ShortcutAction) -> String {
        let keys = shortcuts.displayString(for: action)
        return keys.isEmpty ? title : "\(title) (\(keys))"
    }
}

// MARK: - Shape picker

/// Shapes grouped by kind, plus line and arrow tools.
struct ShapePickerView: View {
    @ObservedObject var editor: BoardEditor
    var dismiss: () -> Void
    @State private var showAll = false

    /// The tiles at the top, in the order shown.
    private enum Tile: Hashable {
        case shape(ShapeKind)
        case library(String)
        case line, arrow, curve
        /// A plain square: the most useful start, since it stretches into any rectangle.
        case square
        /// A square with rounded corners, top right in Freeform's grid.
        case roundedSquare

        /// A tile for a key from RecentShapes, such as "shape:oval" or "library:camel".
        init?(recentKey key: String) {
            switch key {
            case "line": self = .line
            case "arrow": self = .arrow
            case "curve": self = .curve
            case "square": self = .square
            case "roundedSquare": self = .roundedSquare
            default:
                if key.hasPrefix("shape:"), let kind = ShapeKind(rawValue: String(key.dropFirst(6))) {
                    self = .shape(kind)
                } else if key.hasPrefix("library:") {
                    let name = String(key.dropFirst(8))
                    guard ShapeLibrary.shared.icon(named: name) != nil else { return nil }
                    self = .library(name)
                } else {
                    return nil
                }
            }
        }
    }

    /// Up to three shapes used recently that aren't already among the usual tiles,
    /// shown first, like Freeform's shape menu.
    private var recentTiles: [Tile] {
        var result: [Tile] = []
        for key in RecentShapes.keys {
            guard let tile = Tile(recentKey: key), !Self.tiles.contains(tile), !result.contains(tile) else { continue }
            result.append(tile)
            if result.count == 3 { break }
        }
        return result
    }

    /// The usual tiles, in Freeform's order (with Rapidboard's own bird and cube where Freeform
    /// has its pictures). These always show; recent shapes are added in front.
    private static let tiles: [Tile] = [
        .library("bird"), .shape(.oval), .roundedSquare,
        .shape(.blockArrow), .library("cube"), .line,
        .arrow, .curve, .shape(.triangle),
        .shape(.pentagon), .square, .shape(.diamond)
    ]

    private let tileColumns = Array(repeating: GridItem(.fixed(84), spacing: 10), count: 3)
    private let smallColumns = Array(repeating: GridItem(.fixed(60), spacing: 10), count: 4)
    private static let tileFill = NSColor(srgbRed: 0.384, green: 0.702, blue: 0.925, alpha: 1)

    var body: some View {
        VStack(spacing: 10) {
            if showAll {
                allShapes
            } else {
                LazyVGrid(columns: tileColumns, spacing: 10) {
                    ForEach(recentTiles + Self.tiles, id: \.self) { tile in
                        tileButton(tile)
                    }
                }
            }
            wideButton("Draw with Pen", systemImage: "pencil.and.outline") {
                editor.tool = .shapePen
                editor.clearSelection()
                dismiss()
            }
            wideButton("Browse Shape Library", systemImage: "books.vertical") {
                dismiss()
                editor.showShapeLibrary = true
            }
            wideButton("Browse Image Library", systemImage: "face.smiling") {
                dismiss()
                editor.showImageLibrary = true
            }
            wideButton(showAll ? "Fewer Shapes" : "More Shapes", systemImage: showAll ? "chevron.up" : "square.grid.3x3") {
                showAll.toggle()
            }
        }
        .padding(14)
        .frame(width: 300)
    }

    private func tileButton(_ tile: Tile) -> some View {
        Button {
            insert(tile)
        } label: {
            Image(nsImage: image(for: tile))
                .frame(width: 84, height: 84)
                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title(for: tile))
    }

    private func wideButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(Color.primary.opacity(0.07), in: Capsule())
                .overlay(Capsule().stroke(Color.primary.opacity(0.12)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func image(for tile: Tile) -> NSImage {
        switch tile {
        case .shape(let kind):
            return ShapePaths.filledIcon(for: kind, size: 48, color: Self.tileFill)
        case .square:
            return ShapePaths.squareIcon(size: 48, color: Self.tileFill)
        case .roundedSquare:
            return ShapePaths.squareIcon(size: 48, color: Self.tileFill, rounded: true)
        case .library(let name):
            if let icon = ShapeLibrary.shared.icon(named: name) {
                return ShapeLibrary.image(for: icon.shape, size: 52, color: Self.tileFill)
            }
            return ShapePaths.filledIcon(for: .star, size: 48, color: Self.tileFill)
        case .line:
            return ShapePaths.lineIcon(style: .straight, arrow: false, size: 52)
        case .arrow:
            return ShapePaths.lineIcon(style: .straight, arrow: true, size: 52)
        case .curve:
            return ShapePaths.lineIcon(style: .curved, arrow: false, size: 52)
        }
    }

    private func title(for tile: Tile) -> String {
        switch tile {
        case .shape(let kind): return kind.title
        case .square: return "Square"
        case .roundedSquare: return "Rounded Square"
        case .library(let name): return ShapeLibrary.shared.icon(named: name)?.title ?? name
        case .line: return "Line"
        case .arrow: return "Arrow"
        case .curve: return "Curved Line"
        }
    }

    private func insert(_ tile: Tile) {
        switch tile {
        case .shape(let kind):
            editor.addShape(kind)
        case .square:
            editor.addSquare()
        case .roundedSquare:
            editor.addSquare(rounded: true)
        case .library(let name):
            if let icon = ShapeLibrary.shared.icon(named: name) { editor.addLibraryShape(icon) }
        case .line:
            editor.addLine(style: .straight, endHead: .none)
        case .arrow:
            editor.addLine(style: .straight, endHead: .arrow)
        case .curve:
            editor.addLine(style: .curved, endHead: .none)
        }
        dismiss()
    }

    private var allShapes: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(ShapeKind.categories, id: \.name) { category in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(category.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        LazyVGrid(columns: smallColumns, alignment: .leading, spacing: 10) {
                            ForEach(category.shapes) { kind in
                                Button {
                                    editor.addShape(kind)
                                    dismiss()
                                } label: {
                                    Image(nsImage: ShapePaths.filledIcon(for: kind, size: 34, color: Self.tileFill))
                                        .frame(width: 60, height: 60)
                                        .background(Color.primary.opacity(0.07),
                                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help(kind.title)
                            }
                        }
                    }
                }
            }
            .frame(width: 270, alignment: .leading)
        }
        .frame(width: 272, height: 380)
    }
}

// MARK: - Find bar

struct FindBar: View {
    @ObservedObject var editor: BoardEditor
    @State private var query = ""
    @State private var replacement = ""
    @State private var showReplace = false
    @State private var matches: [UUID] = []
    @State private var index = 0
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Find on board", text: $query)
                    .textFieldStyle(.plain)
                    .frame(width: 180)
                    .focused($focused)
                    .onSubmit { step(1) }
                    .onChange(of: query) { _, _ in refresh() }
                Text(matches.isEmpty ? (query.isEmpty ? "" : "Not Found") : "\(index + 1) of \(matches.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .frame(minWidth: 58)
            }
            if showReplace {
                TextField("Replace", text: $replacement)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 150)
                Button("Replace") {
                    guard matches.indices.contains(index) else { return }
                    editor.replace(query, with: replacement, in: matches[index])
                    refresh()
                }
                .disabled(matches.isEmpty)
                Button("All") {
                    editor.replaceAll(query, with: replacement)
                    refresh()
                }
                .disabled(matches.isEmpty)
            }
            Button { step(-1) } label: { Image(systemName: "chevron.left") }
                .disabled(matches.isEmpty)
            Button { step(1) } label: { Image(systemName: "chevron.right") }
                .disabled(matches.isEmpty)
            Toggle("Replace", isOn: $showReplace)
                .toggleStyle(.checkbox)
            Button("Done") { editor.findVisible = false }
                .keyboardShortcut(.cancelAction)
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.12)))
        .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
        .onAppear { focused = true }
    }

    private func refresh() {
        matches = editor.findMatches(query)
        index = min(index, max(0, matches.count - 1))
        if matches.indices.contains(index) { editor.reveal(matches[index]) }
    }

    private func step(_ delta: Int) {
        guard !matches.isEmpty else { return }
        index = (index + delta + matches.count) % matches.count
        editor.reveal(matches[index])
    }
}

// MARK: - Zoom and scenes (bottom left)

/// Zoom out, zoom level and zoom in; then, once the board has scenes, previous
/// scene, the scene list and next scene; and the star that adds a scene.
struct ZoomControl: View {
    @ObservedObject var editor: BoardEditor
    @State private var showScenes = false

    var body: some View {
        HStack(spacing: 2) {
            Button { editor.zoomOut() } label: { Image(systemName: "minus").frame(width: 22, height: 20) }
                .help("Zoom out")
            Menu {
                ForEach([0.5, 0.75, 1.0, 1.5, 2.0, 4.0], id: \.self) { value in
                    Button("\(Int(value * 100))%") { editor.setZoom(CGFloat(value)) }
                }
                Divider()
                Button("Zoom to Fit") { editor.zoomToFit() }
                Button("Zoom to Selection") { editor.zoomToSelection() }
                    .disabled(!editor.hasSelection)
            } label: {
                Text("\(Int((editor.zoom * 100).rounded()))%")
                    .monospacedDigit()
                    .frame(minWidth: 44)
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .fixedSize()
            Button { editor.zoomIn() } label: { Image(systemName: "plus").frame(width: 22, height: 20) }
                .help("Zoom in")
            if !editor.board.scenes.isEmpty {
                Divider().frame(height: 16).padding(.horizontal, 4)
                Button { editor.previousScene() } label: { Image(systemName: "chevron.left").frame(width: 20, height: 20) }
                    .help("Previous scene")
                Button { showScenes.toggle() } label: { Image(systemName: "list.bullet").frame(width: 24, height: 20) }
                    .help("Scenes")
                    .popover(isPresented: $showScenes, arrowEdge: .top) { SceneList(editor: editor) }
                Button { editor.nextScene() } label: { Image(systemName: "chevron.right").frame(width: 20, height: 20) }
                    .help("Next scene")
            }
            Divider().frame(height: 16).padding(.horizontal, 4)
            Button { editor.addScene() } label: { Image(systemName: "star.square").frame(width: 24, height: 20) }
                .help("Add a scene from this view")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.1)))
    }
}

/// The board's scenes: click one to go there, with rename, update and delete.
struct SceneList: View {
    @ObservedObject var editor: BoardEditor
    @State private var renamingScene: BoardScene?
    @State private var sceneName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Scenes").font(.headline).padding(.bottom, 4)
            ForEach(Array(editor.board.scenes.enumerated()), id: \.element.id) { pair in
                HStack {
                    Button {
                        editor.goToScene(pair.element)
                    } label: {
                        HStack {
                            Image(systemName: editor.currentSceneIndex == pair.offset ? "star.fill" : "star")
                                .foregroundStyle(Color.accentColor)
                            Text(pair.element.name)
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Menu {
                        Button("Update to This View") { editor.updateScene(pair.element) }
                        Button("Move Up") { editor.moveScene(pair.element, by: -1) }
                            .disabled(pair.offset == 0)
                        Button("Move Down") { editor.moveScene(pair.element, by: 1) }
                            .disabled(pair.offset == editor.board.scenes.count - 1)
                        Button("Rename…") {
                            sceneName = pair.element.name
                            renamingScene = pair.element
                        }
                        Divider()
                        Button("Delete Scene", role: .destructive) { editor.deleteScene(pair.element) }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuStyle(.button)
                    .buttonStyle(.borderless)
                    .menuIndicator(.hidden)
                    .fixedSize()
                }
            }
        }
        .padding(12)
        .frame(width: 240)
        .alert("Rename Scene", isPresented: Binding(
            get: { renamingScene != nil },
            set: { if !$0 { renamingScene = nil } })) {
            TextField("Scene name", text: $sceneName)
            Button("Rename") {
                if let scene = renamingScene { editor.renameScene(scene, to: sceneName) }
                renamingScene = nil
            }
            Button("Cancel", role: .cancel) { renamingScene = nil }
        }
    }
}

// MARK: - Board controls (bottom right)

/// Connection arrows on or off, the board's background color, and the grid.
struct BoardControls: View {
    @ObservedObject var editor: BoardEditor
    @AppStorage(SettingsKeys.snapToGrid) private var snapToGrid = false
    @AppStorage(SettingsKeys.showConnectionHandles) private var showHandles = true
    @AppStorage(SettingsKeys.boardAppearance) private var appearance = BoardAppearance.system.rawValue

    var body: some View {
        HStack(spacing: 4) {
            Button {
                showHandles.toggle()
            } label: {
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .foregroundStyle(showHandles ? Color.primary : Color.secondary)
                    .frame(width: 24, height: 20)
            }
            .help(showHandles ? "Hide connection arrows" : "Show connection arrows")

            Menu {
                Button {
                    editor.setBoardColor(nil)
                } label: {
                    Label(editor.board.canvasColor == nil ? "✓ Adaptive (follows light and dark mode)" : "Adaptive (follows light and dark mode)",
                          systemImage: "circle.lefthalf.filled")
                }
                Picker("Light or Dark", selection: $appearance) {
                    ForEach(BoardAppearance.allCases) { option in
                        Text(option.title).tag(option.rawValue)
                    }
                }
                Divider()
                ForEach(Palette.boardColors, id: \.name) { option in
                    Button {
                        editor.setBoardColor(option.color)
                    } label: {
                        Label {
                            Text(editor.board.canvasColor == option.color ? "✓ " + option.name : option.name)
                        } icon: {
                            Image(nsImage: ColorNames.swatchImage(option.color))
                        }
                    }
                }
                Divider()
                Button("Choose Color…") { BoardColorPanel.shared.show(for: editor) }
            } label: {
                backgroundIcon
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Background")

            Menu {
                Picker("Background", selection: Binding(get: { editor.board.background },
                                                        set: { editor.setBackground($0) })) {
                    ForEach(BoardBackground.allCases) { background in
                        Text(background.title).tag(background)
                    }
                }
                .pickerStyle(.inline)
                Toggle("Snap to Guides", isOn: $editor.snapToGuides)
                Toggle("Snap to Grid", isOn: $snapToGrid)
            } label: {
                Image(systemName: editor.board.background == .plain ? "square" : "squareshape.split.3x3")
                    .frame(width: 24, height: 20)
            } primaryAction: {
                editor.toggleGrid()
            }
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Show or hide the grid (hold for options)")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.1)))
    }

    @ViewBuilder private var backgroundIcon: some View {
        if let color = editor.board.canvasColor {
            Circle()
                .fill(color.color)
                .overlay(Circle().stroke(Color.primary.opacity(0.3), lineWidth: 1))
                .frame(width: 16, height: 16)
                .frame(width: 24, height: 20)
        } else {
            Image(systemName: "circle.lefthalf.filled")
                .frame(width: 24, height: 20)
        }
    }
}

/// Opens the system color panel to pick any board color.
final class BoardColorPanel: NSObject {
    static let shared = BoardColorPanel()
    private weak var editor: BoardEditor?

    func show(for editor: BoardEditor) {
        self.editor = editor
        let panel = NSColorPanel.shared
        panel.showsAlpha = false
        panel.color = (editor.board.canvasColor ?? Palette.canvas).nsColor
        panel.setTarget(self)
        panel.setAction(#selector(colorChanged(_:)))
        panel.makeKeyAndOrderFront(nil)
    }

    @objc private func colorChanged(_ sender: NSColorPanel) {
        editor?.setBoardColor(RGBA(nsColor: sender.color))
    }
}

// MARK: - Drawing palette (bottom middle)

/// Shown while drawing: lasso select, the drawing tool with its widths, and the ink color.
struct DrawingPalette: View {
    @ObservedObject var editor: BoardEditor
    @State private var showTools = false
    @State private var showColor = false

    var body: some View {
        HStack(spacing: 6) {
            Button {
                editor.tool = editor.tool == .lasso ? .pen : .lasso
            } label: {
                Image(systemName: "lasso")
                    .frame(width: 30, height: 26)
                    .background(editor.tool == .lasso ? Color.primary.opacity(0.15) : Color.clear, in: Capsule())
            }
            .help("Lasso select")

            Button {
                showTools.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: currentSymbol)
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                }
                .frame(width: 48, height: 26)
                .background(editor.tool == .lasso ? Color.clear : Color.primary.opacity(0.15), in: Capsule())
            }
            .help("Drawing tool and width")
            .popover(isPresented: $showTools, arrowEdge: .top) { toolsPopover }

            Button {
                showColor.toggle()
            } label: {
                ColorDot(color: editor.activeBrush == .highlighter ? editor.highlighterColor : editor.penColor)
                    .frame(width: 30, height: 26)
            }
            .help("Ink color")
            .popover(isPresented: $showColor, arrowEdge: .top) {
                ColorChooser(current: editor.inkColor, colors: Palette.textColors + [Palette.highlighter]) { color, _ in
                    if editor.activeBrush == .highlighter {
                        editor.highlighterColor = color
                    } else {
                        editor.penColor = color
                    }
                }
                .padding(12)
            }

            Divider().frame(height: 18)
            Button("Done") { editor.tool = .select }
                .help("Stop drawing (⎋)")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.1)))
    }

    private var currentSymbol: String {
        switch editor.tool {
        case .eraser: return "eraser"
        case .highlighter: return InkBrush.highlighter.symbolName
        default: return editor.brush.symbolName
        }
    }

    private var toolsPopover: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(0..<5, id: \.self) { index in
                    Button {
                        editor.brushWidthIndex = index
                    } label: {
                        Circle()
                            .fill(Color.primary)
                            .frame(width: 4 + CGFloat(index) * 3, height: 4 + CGFloat(index) * 3)
                            .frame(width: 32, height: 28)
                            .background(editor.brushWidthIndex == index ? Color.primary.opacity(0.15) : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 7))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Width \(index + 1)")
                }
            }
            Divider()
            ForEach(InkBrush.allCases) { brush in
                Button {
                    if brush == .highlighter {
                        editor.tool = .highlighter
                    } else {
                        editor.brush = brush
                        editor.tool = .pen
                    }
                    showTools = false
                } label: {
                    HStack {
                        Image(systemName: "checkmark").opacity(isCurrent(brush) ? 1 : 0).frame(width: 14)
                        Image(systemName: brush.symbolName).frame(width: 18)
                        Text(brush.title)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Button {
                editor.tool = .eraser
                showTools = false
            } label: {
                HStack {
                    Image(systemName: "checkmark").opacity(editor.tool == .eraser ? 1 : 0).frame(width: 14)
                    Image(systemName: "eraser").frame(width: 18)
                    Text("Eraser")
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .frame(width: 210)
    }

    private func isCurrent(_ brush: InkBrush) -> Bool {
        if brush == .highlighter { return editor.tool == .highlighter }
        return editor.tool == .pen && editor.brush == brush
    }
}

/// A small note at the bottom while a drawing or line tool is active.
struct ToolHint: View {
    @ObservedObject var editor: BoardEditor

    var body: some View {
        if editor.tool != .select {
            HStack(spacing: 6) {
                Image(systemName: editor.tool.symbolName)
                Text(message)
                Button("Done") {
                    if editor.tool == .shapePen, let canvas = editor.canvas {
                        canvas.endPen()
                    } else {
                        editor.tool = .select
                    }
                }
                    .buttonStyle(.borderless)
            }
            .font(.callout)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().stroke(Color.primary.opacity(0.1)))
        }
    }

    private var message: String {
        switch editor.tool {
        case .pen: return "Drawing. Press ⎋ when you’re done."
        case .highlighter: return "Highlighting. Press ⎋ when you’re done."
        case .eraser: return "Drag across drawings to erase them."
        case .line: return "Drag to draw a line."
        case .arrow: return "Drag to draw an arrow."
        case .hand: return "Drag to move around the board."
        case .lasso: return "Draw a loop around what you want to select."
        case .shapePen: return "Click to add points, drag to curve. Click the first point to close, or press Return."
        case .select: return ""
        }
    }
}

/// Friendly names and small images for palette colors, used in menus.
enum ColorNames {
    static func name(for color: RGBA) -> String {
        let names: [UInt32: String] = [
            0x1D1D1F: "Black", 0x6E6E73: "Gray", 0xC7C7CC: "Light Gray", 0xFFFFFF: "White",
            0xE5484D: "Red", 0xF5821F: "Orange", 0xF7C325: "Yellow", 0x34A853: "Green",
            0x14B8A6: "Teal", 0x2F6BFF: "Blue", 0x7C4DFF: "Purple", 0xE84393: "Pink"
        ]
        let hex = (UInt32((color.r * 255).rounded()) << 16) | (UInt32((color.g * 255).rounded()) << 8)
            | UInt32((color.b * 255).rounded())
        return names[hex] ?? "Color"
    }

    static func swatchImage(_ color: RGBA, size: CGFloat = 14) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            color.nsColor.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            NSColor.black.withAlphaComponent(0.2).setStroke()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).stroke()
            return true
        }
        return image
    }
}
