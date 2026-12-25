import AppKit
import SwiftUI

/// The menu bar. Each item uses the shortcut chosen in Settings.
struct AppCommands: Commands {
    @ObservedObject var appState: AppState
    @ObservedObject var shortcuts: ShortcutStore
    @FocusedObject private var editor: BoardEditor?
    @AppStorage(SettingsKeys.showConnectionHandles) private var showHandles = true
    @AppStorage(SettingsKeys.boardAppearance) private var boardAppearance = BoardAppearance.system.rawValue
    @AppStorage(SettingsKeys.guideCenters) private var guideCenters = true
    @AppStorage(SettingsKeys.guideEdges) private var guideEdges = true
    @AppStorage(SettingsKeys.guideSizing) private var guideSizing = true
    @AppStorage(SettingsKeys.guideSpacing) private var guideSpacing = true
    @AppStorage(SettingsKeys.guideHaptics) private var guideHaptics = true
    @AppStorage(SettingsKeys.snapToGrid) private var snapToGrid = false
    @AppStorage(SettingsKeys.singleKeyShortcuts) private var singleKeyShortcuts = true

    private var noBoard: Bool { editor == nil }
    private var noSelection: Bool { editor?.hasSelection != true }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Board") { appState.newBoard() }
                .shortcut(.newBoard, shortcuts)
            Button("New Folder") { appState.newFolder() }
            Button("Open Shared Board…") { appState.importBoardWithPanel() }
                .shortcut(.importBoard, shortcuts)
            Divider()
            Button("Share Board File (editable)…") { editor?.share(.board) }
                .shortcut(.shareBoard, shortcuts)
                .disabled(noBoard)
            Button("Share as PDF (view only)…") { editor?.share(.pdf) }
                .shortcut(.sharePDF, shortcuts)
                .disabled(noBoard)
            Button("Share as Image (view only)…") { editor?.share(.png) }
                .shortcut(.sharePNG, shortcuts)
                .disabled(noBoard)
            Divider()
            Button("Export Board File…") { editor?.exportWithPanel(.board) }
                .shortcut(.exportBoardFile, shortcuts)
                .disabled(noBoard)
            Button("Export as PDF…") { editor?.exportWithPanel(.pdf) }
                .shortcut(.exportPDF, shortcuts)
                .disabled(noBoard)
            Button("Export as PNG…") { editor?.exportWithPanel(.png) }
                .shortcut(.exportPNG, shortcuts)
                .disabled(noBoard)
            Button("Export Scenes as PDF…") { editor?.exportWithPanel(.scenesPDF) }
                .disabled(editor?.board.scenes.isEmpty != false)
            Divider()
            Button("Print…") { editor?.printBoard() }
                .shortcut(.printBoard, shortcuts)
                .disabled(noBoard)
            Button("Print Scenes…") { editor?.printBoard(scenes: true) }
                .disabled(editor?.board.scenes.isEmpty != false)
        }

        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Duplicate") { editor?.duplicateSelection() }
                .shortcut(.duplicate, shortcuts)
                .disabled(noSelection)
            Button("Deselect All") { editor?.clearSelection() }
                .keyboardShortcut("a", modifiers: [.command, .shift])
                .disabled(noSelection)
            Divider()
            Button("Find on Board…") { editor?.findVisible = true }
                .shortcut(.findOnBoard, shortcuts)
                .disabled(noBoard)
        }

        CommandMenu("Insert") {
            Button("Sticky Note") { editor?.addSticky() }
                .disabled(noBoard)
            Button("Text Box") { editor?.addText() }
                .disabled(noBoard)
            Button("Note Card") { editor?.addCard() }
                .disabled(noBoard)
            Button("Table") { editor?.addTable() }
                .disabled(noBoard)
            Button("Quick Insert…") { editor?.canvas?.showQuickInsert() }
                .disabled(noBoard)
            Menu("Shape") {
                ForEach(ShapeKind.categories, id: \.name) { category in
                    Section(category.name) {
                        ForEach(category.shapes) { kind in
                            Button(kind.title) { editor?.addShape(kind) }
                        }
                    }
                }
            }
            .disabled(noBoard)
            Button("Shape Library…") { editor?.showShapeLibrary = true }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .disabled(noBoard)
            Button("Line") { editor?.tool = .line }
                .disabled(noBoard)
            Button("Line with Arrowhead") { editor?.tool = .arrow }
                .disabled(noBoard)
            Button("Curved Line") { editor?.addLine(style: .curved, endHead: .none) }
            Button("Connection Line") { editor?.addLine(style: .straight, endHead: .arrow) }
                .disabled(noBoard)
                .disabled(noBoard)
            Button("Pen") { editor?.tool = .pen }
                .disabled(noBoard)
            Divider()
            Button("Photos…") { editor?.showPhotosPicker = true }
                .disabled(noBoard)
            Button("Image Library…") { editor?.showImageLibrary = true }
                .keyboardShortcut("k", modifiers: [.command, .shift])
                .disabled(noBoard)
            Button("Draw Shape with Pen") {
                editor?.clearSelection()
                editor?.tool = .shapePen
            }
            .disabled(noBoard)
            Button("Photo, PDF or File…") { editor?.insertMediaWithPanel() }
                .shortcut(.insertMedia, shortcuts)
                .disabled(noBoard)
        }

        CommandMenu("Format") {
            Button("Copy Style") { editor?.copyStyle() }
                .keyboardShortcut("c", modifiers: [.command, .option])
                .disabled(editor?.canCopyStyle != true)
            Button("Paste Style") { editor?.pasteStyle() }
                .keyboardShortcut("v", modifiers: [.command, .option])
                .disabled(editor?.canPasteStyle != true)
            Divider()
            Button("Save Style for New Items") { editor?.saveInsertStyle() }
                .disabled(editor?.canSaveInsertStyle != true)
            Button("Reset Styles for New Items") { editor?.resetInsertStyles() }
            Divider()
            Button("Shadow") { editor?.toggleShadow() }
                .disabled(noSelection)
            Divider()
            Toggle("Autosize Text", isOn: Binding(
                get: { editor?.selectionAutosizesText ?? true },
                set: { _ in editor?.toggleAutosizeText() }))
                .disabled(editor?.canAutosizeText != true)
            Menu("Text Position") {
                Button("Top") { editor?.setTextVertical("top") }
                Button("Middle") { editor?.setTextVertical("middle") }
                Button("Bottom") { editor?.setTextVertical("bottom") }
            }
            .disabled(editor?.canAutosizeText != true)
            Button("Bulleted List") { editor?.toggleList(numbered: false) }
                .keyboardShortcut("7", modifiers: [.command, .shift])
                .disabled(noSelection)
            Button("Numbered List") { editor?.toggleList(numbered: true) }
                .keyboardShortcut("8", modifiers: [.command, .shift])
                .disabled(noSelection)
            Divider()
            Menu("Shapes and Lines") {
                Button("Make Editable") { editor?.makeEditable() }
                    .disabled(editor?.canMakeEditable != true)
                Button("Toggle Line Type") { editor?.toggleLineType() }
                    .keyboardShortcut("l", modifiers: [.command, .option])
                    .disabled(editor?.selectionHasLine != true)
                Divider()
                ForEach(ShapeOperation.allCases) { operation in
                    Button(operation.title) { editor?.combineShapes(operation) }
                        .disabled(editor?.canCombineShapes != true)
                }
                Divider()
                Button("Break Apart") { editor?.breakApart() }
                    .disabled(editor?.canBreakApart != true)
            }
            Menu("Image") {
                Menu("Mask with Shape") {
                    Button("No Mask") { editor?.setMaskShape(nil) }
                    Divider()
                    ForEach(BoardEditor.maskShapes) { kind in
                        Button(kind.title) { editor?.setMaskShape(kind) }
                    }
                }
                Button("Remove Background") { editor?.removeBackgroundFromSelection() }
                Divider()
                Toggle("Rounded Corners", isOn: Binding(
                    get: { editor?.selectionHasRoundedImage ?? false },
                    set: { _ in editor?.toggleImageCorners() }))
                Button("Crop…") { editor?.cropSelectedImage() }
                Button("Original Size") { editor?.originalImageSize() }
                Button("Replace Image…") { editor?.replaceImageWithPanel() }
            }
            .disabled(editor?.selectionHasImage != true)
            Button("Refresh Link Preview") { editor?.refreshLinkPreviews() }
                .disabled(editor?.selectionHasLinkCard != true)
        }

        CommandMenu("Arrange") {
            Button("Bring to Front") { editor?.bringToFront() }
                .shortcut(.bringToFront, shortcuts)
                .disabled(noSelection)
            Button("Bring Forward") { editor?.bringForward() }
                .shortcut(.bringForward, shortcuts)
                .disabled(noSelection)
            Button("Send Backward") { editor?.sendBackward() }
                .shortcut(.sendBackward, shortcuts)
                .disabled(noSelection)
            Button("Send to Back") { editor?.sendToBack() }
                .shortcut(.sendToBack, shortcuts)
                .disabled(noSelection)
            Divider()
            Menu("Align") {
                Button("Left Edges") { editor?.align(.left) }
                    .shortcut(.alignLeft, shortcuts)
                Button("Centers") { editor?.align(.centerX) }
                    .shortcut(.alignCenter, shortcuts)
                Button("Right Edges") { editor?.align(.right) }
                    .shortcut(.alignRight, shortcuts)
                Divider()
                Button("Top Edges") { editor?.align(.top) }
                    .shortcut(.alignTop, shortcuts)
                Button("Middles") { editor?.align(.centerY) }
                    .shortcut(.alignMiddle, shortcuts)
                Button("Bottom Edges") { editor?.align(.bottom) }
                    .shortcut(.alignBottom, shortcuts)
            }
            .disabled(editor?.canAlign != true)
            Menu("Distribute") {
                Button("Horizontally") { editor?.distribute(horizontally: true) }
                    .shortcut(.distributeHorizontally, shortcuts)
                Button("Vertically") { editor?.distribute(horizontally: false) }
                    .shortcut(.distributeVertically, shortcuts)
            }
            .disabled(editor?.canDistribute != true)
            Divider()
            Toggle("Constrain Proportions", isOn: Binding(
                get: { editor?.selectionConstrainsProportions ?? false },
                set: { _ in editor?.toggleConstrainProportions() }))
                .disabled(noSelection)
            Divider()
            Button("Group") { editor?.groupSelection() }
                .shortcut(.group, shortcuts)
                .disabled(editor?.canGroup != true)
            Button("Ungroup") { editor?.ungroupSelection() }
                .shortcut(.ungroup, shortcuts)
                .disabled(editor?.canUngroup != true)
            Divider()
            Button(editor?.selectionIsLocked == true ? "Unlock" : "Lock") { editor?.toggleLock() }
                .shortcut(.toggleLock, shortcuts)
                .disabled(noSelection)
        }

        CommandGroup(before: .toolbar) {
            Button("Zoom In") { editor?.zoomIn() }
                .shortcut(.zoomIn, shortcuts)
                .disabled(noBoard)
            Button("Zoom Out") { editor?.zoomOut() }
                .shortcut(.zoomOut, shortcuts)
                .disabled(noBoard)
            Button("Actual Size") { editor?.actualSize() }
                .shortcut(.actualSize, shortcuts)
                .disabled(noBoard)
            Button("Zoom to Fit") { editor?.zoomToFit() }
                .shortcut(.zoomToFit, shortcuts)
                .disabled(noBoard)
            Button("Zoom to Selection") { editor?.zoomToSelection() }
                .shortcut(.zoomToSelection, shortcuts)
                .disabled(noSelection)
            Divider()
            Button(editor?.board.background == .plain ? "Show Grid" : "Hide Grid") { editor?.toggleGrid() }
                .shortcut(.toggleGrid, shortcuts)
                .disabled(noBoard)
            Menu("Guides") {
                Toggle("Snap to Guides", isOn: Binding(
                    get: { editor?.snapToGuides ?? true },
                    set: { editor?.snapToGuides = $0 }))
                Divider()
                Toggle("Center Guides", isOn: $guideCenters)
                Toggle("Edge Guides", isOn: $guideEdges)
                Toggle("Relative Sizing", isOn: $guideSizing)
                Toggle("Relative Spacing", isOn: $guideSpacing)
                Divider()
                Toggle("Use Haptic Feedback", isOn: $guideHaptics)
            }
            Toggle("Snap to Grid", isOn: $snapToGrid)
            Toggle("Show Connection Arrows", isOn: $showHandles)
                .shortcut(.toggleConnectionHandles, shortcuts)
            Toggle("Single-Key Shortcuts", isOn: $singleKeyShortcuts)
                .help("When off, plain keys like S or R never add items; ⌘ shortcuts and / still work")
            Button("Switch Board Light or Dark") {
                let dark = BoardAppearance.isDark(for: NSApp.effectiveAppearance)
                BoardAppearance.current = dark ? .light : .dark
            }
            .shortcut(.toggleBoardAppearance, shortcuts)
            Picker("Board Appearance", selection: $boardAppearance) {
                ForEach(BoardAppearance.allCases) { option in
                    Text(option.title).tag(option.rawValue)
                }
            }
            Menu("Background Color") {
                Button("Adaptive") { editor?.setBoardColor(nil) }
                Divider()
                ForEach(Palette.boardColors, id: \.name) { option in
                    Button(option.name) { editor?.setBoardColor(option.color) }
                }
            }
            .disabled(noBoard)
            Divider()
            Button("Add Scene") { editor?.addScene() }
                .shortcut(.addScene, shortcuts)
                .disabled(noBoard)
            Button("Next Scene") { editor?.nextScene() }
                .shortcut(.nextScene, shortcuts)
                .disabled(editor?.board.scenes.isEmpty != false)
            Button("Previous Scene") { editor?.previousScene() }
                .shortcut(.previousScene, shortcuts)
                .disabled(editor?.board.scenes.isEmpty != false)
            Divider()
        }

        CommandGroup(replacing: .help) {
            Button("Keyboard Shortcuts") { appState.showShortcuts = true }
                .shortcut(.showShortcuts, shortcuts)
        }
    }
}
