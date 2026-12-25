import Foundation

enum ShortcutCategory: String, CaseIterable, Identifiable {
    case tools = "Tools"
    case insert = "Insert"
    case edit = "Edit"
    case arrange = "Arrange"
    case view = "View"
    case board = "Board"
    case help = "Help"

    var id: String { rawValue }
}

/// Where a shortcut is handled.
enum ShortcutScope {
    /// Handled by the board canvas while it has focus. Single keys are allowed.
    case canvas
    /// A menu bar command. Needs Command or Control so it never steals typing.
    case menu
}

/// Every action that has a rebindable keyboard shortcut.
enum ShortcutAction: String, CaseIterable, Identifiable {
    // Canvas tools
    case toolSelect, toolHand, toolLine, toolArrow, toolPen, toolHighlighter, toolEraser
    // Canvas inserts
    case insertSticky, insertText, insertCard, insertTable
    case insertRectangle, insertRoundedRectangle, insertOval, insertDiamond, insertTriangle, insertStar
    case insertPentagon, insertHexagon, insertSpeechBubble, insertBlockArrow
    case showShortcutsKey, quickInsert
    // Menu commands
    case newBoard, importBoard, exportBoardFile, shareBoard, sharePDF, sharePNG, exportPDF, exportPNG, insertMedia
    case duplicate, group, ungroup, toggleLock
    case bringForward, sendBackward, bringToFront, sendToBack
    case alignLeft, alignCenter, alignRight, alignTop, alignMiddle, alignBottom
    case distributeHorizontally, distributeVertically
    case zoomIn, zoomOut, actualSize, zoomToFit, zoomToSelection, toggleGrid, toggleConnectionHandles, toggleBoardAppearance
    case findOnBoard, printBoard, addScene, nextScene, previousScene
    case showShortcuts

    var id: String { rawValue }

    var title: String {
        switch self {
        case .toolSelect: return "Select tool"
        case .toolHand: return "Hand tool (pan)"
        case .toolLine: return "Line tool"
        case .toolArrow: return "Arrow tool"
        case .toolPen: return "Pen"
        case .toolHighlighter: return "Highlighter"
        case .toolEraser: return "Eraser"
        case .insertSticky: return "Sticky note"
        case .insertText: return "Text box"
        case .insertCard: return "Note card"
        case .insertTable: return "Table"
        case .insertRectangle: return "Rectangle"
        case .insertRoundedRectangle: return "Rounded rectangle"
        case .insertOval: return "Oval"
        case .insertDiamond: return "Diamond"
        case .insertTriangle: return "Triangle"
        case .insertStar: return "Star"
        case .insertPentagon: return "Pentagon"
        case .insertHexagon: return "Hexagon"
        case .insertSpeechBubble: return "Speech bubble"
        case .insertBlockArrow: return "Block arrow"
        case .showShortcutsKey: return "Show shortcuts (on the board)"
        case .quickInsert: return "Quick insert: type a name, Tab to complete"
        case .newBoard: return "New board"
        case .importBoard: return "Open shared board…"
        case .exportBoardFile: return "Export board file…"
        case .shareBoard: return "Share board file (editable)…"
        case .sharePDF: return "Share as PDF…"
        case .sharePNG: return "Share as image…"
        case .exportPDF: return "Export as PDF…"
        case .exportPNG: return "Export as PNG…"
        case .insertMedia: return "Insert photo or file…"
        case .duplicate: return "Duplicate"
        case .group: return "Group"
        case .ungroup: return "Ungroup"
        case .toggleLock: return "Lock or unlock"
        case .bringForward: return "Bring forward"
        case .sendBackward: return "Send backward"
        case .bringToFront: return "Bring to front"
        case .sendToBack: return "Send to back"
        case .alignLeft: return "Align left edges"
        case .alignCenter: return "Align centers"
        case .alignRight: return "Align right edges"
        case .alignTop: return "Align top edges"
        case .alignMiddle: return "Align middles"
        case .alignBottom: return "Align bottom edges"
        case .distributeHorizontally: return "Distribute horizontally"
        case .distributeVertically: return "Distribute vertically"
        case .zoomIn: return "Zoom in"
        case .zoomOut: return "Zoom out"
        case .actualSize: return "Actual size"
        case .zoomToFit: return "Zoom to fit"
        case .zoomToSelection: return "Zoom to selection"
        case .toggleGrid: return "Show or hide grid"
        case .toggleConnectionHandles: return "Show or hide connection dots"
        case .toggleBoardAppearance: return "Light or dark board"
        case .showShortcuts: return "Keyboard shortcuts"
        case .findOnBoard: return "Find on board"
        case .printBoard: return "Print"
        case .addScene: return "Add scene"
        case .nextScene: return "Next scene"
        case .previousScene: return "Previous scene"
        }
    }

    var category: ShortcutCategory {
        switch self {
        case .toolSelect, .toolHand, .toolLine, .toolArrow, .toolPen, .toolHighlighter, .toolEraser:
            return .tools
        case .insertSticky, .insertText, .insertCard, .insertTable, .insertRectangle, .insertRoundedRectangle, .insertOval, .insertDiamond,
             .insertTriangle, .insertStar, .insertPentagon, .insertHexagon, .insertSpeechBubble, .insertBlockArrow,
             .insertMedia, .quickInsert:
            return .insert
        case .duplicate:
            return .edit
        case .group, .ungroup, .toggleLock, .bringForward, .sendBackward, .bringToFront, .sendToBack,
             .alignLeft, .alignCenter, .alignRight, .alignTop, .alignMiddle, .alignBottom,
             .distributeHorizontally, .distributeVertically:
            return .arrange
        case .zoomIn, .zoomOut, .actualSize, .zoomToFit, .zoomToSelection, .toggleGrid,
             .toggleConnectionHandles, .toggleBoardAppearance, .addScene, .nextScene, .previousScene:
            return .view
        case .findOnBoard:
            return .edit
        case .newBoard, .importBoard, .exportBoardFile, .shareBoard, .sharePDF, .sharePNG, .exportPDF, .exportPNG, .printBoard:
            return .board
        case .showShortcuts, .showShortcutsKey:
            return .help
        }
    }

    var scope: ShortcutScope {
        switch self {
        case .toolSelect, .toolHand, .toolLine, .toolArrow, .toolPen, .toolHighlighter, .toolEraser,
             .insertSticky, .insertText, .insertCard, .insertTable, .insertRectangle, .insertRoundedRectangle, .insertOval, .insertDiamond,
             .insertTriangle, .insertStar, .insertPentagon, .insertHexagon, .insertSpeechBubble, .insertBlockArrow,
             .showShortcutsKey, .quickInsert:
            return .canvas
        default:
            return .menu
        }
    }

    var shapeKind: ShapeKind? {
        switch self {
        case .insertRectangle: return .rectangle
        case .insertRoundedRectangle: return .roundedRectangle
        case .insertOval: return .oval
        case .insertDiamond: return .diamond
        case .insertTriangle: return .triangle
        case .insertStar: return .star
        case .insertPentagon: return .pentagon
        case .insertHexagon: return .hexagon
        case .insertSpeechBubble: return .speechBubble
        case .insertBlockArrow: return .blockArrow
        default: return nil
        }
    }

    var defaultBinding: KeyBinding? {
        let cmd = KeyBinding.command, shift = KeyBinding.shift, opt = KeyBinding.option
        switch self {
        case .toolSelect: return KeyBinding("v")
        case .toolHand: return KeyBinding("h")
        case .toolLine: return KeyBinding("l")
        case .toolArrow: return KeyBinding("a")
        case .toolPen: return KeyBinding("p")
        case .toolHighlighter: return KeyBinding("p", shift)
        case .toolEraser: return KeyBinding("e")
        case .insertSticky: return KeyBinding("s")
        case .insertText: return KeyBinding("t")
        case .insertCard: return KeyBinding("c")
        case .insertTable: return KeyBinding("t", shift)
        case .insertRectangle: return KeyBinding("r")
        case .insertRoundedRectangle: return KeyBinding("r", shift)
        case .insertOval: return KeyBinding("o")
        case .insertDiamond: return KeyBinding("d")
        case .insertTriangle: return KeyBinding("y")
        case .insertStar: return KeyBinding("s", shift)
        case .insertPentagon: return nil
        case .insertHexagon: return nil
        case .insertSpeechBubble: return KeyBinding("b")
        case .insertBlockArrow: return KeyBinding("a", shift)
        case .showShortcutsKey: return KeyBinding("/", shift)
        case .quickInsert: return KeyBinding("/")
        case .newBoard: return KeyBinding("n", cmd)
        case .importBoard: return KeyBinding("o", cmd | shift)
        case .exportBoardFile: return KeyBinding("e", cmd | opt)
        case .shareBoard: return KeyBinding("s", cmd | opt | shift)
        case .sharePDF: return KeyBinding("p", cmd | opt)
        case .sharePNG: return nil
        case .exportPDF: return KeyBinding("e", cmd | shift)
        case .exportPNG: return KeyBinding("e", cmd | opt | shift)
        case .insertMedia: return KeyBinding("i", cmd | shift)
        case .duplicate: return KeyBinding("d", cmd)
        case .group: return KeyBinding("g", cmd)
        case .ungroup: return KeyBinding("g", cmd | shift)
        case .toggleLock: return KeyBinding("l", cmd)
        case .bringForward: return KeyBinding("]", cmd)
        case .sendBackward: return KeyBinding("[", cmd)
        case .bringToFront: return KeyBinding("]", cmd | shift)
        case .sendToBack: return KeyBinding("[", cmd | shift)
        case .alignLeft: return KeyBinding("left", cmd | opt)
        case .alignCenter: return nil
        case .alignRight: return KeyBinding("right", cmd | opt)
        case .alignTop: return KeyBinding("up", cmd | opt)
        case .alignMiddle: return nil
        case .alignBottom: return KeyBinding("down", cmd | opt)
        case .distributeHorizontally: return nil
        case .distributeVertically: return nil
        case .zoomIn: return KeyBinding("=", cmd)
        case .zoomOut: return KeyBinding("-", cmd)
        case .actualSize: return KeyBinding("0", cmd)
        case .zoomToFit: return KeyBinding("1", cmd)
        case .zoomToSelection: return KeyBinding("0", cmd | shift)
        case .toggleGrid: return KeyBinding("'", cmd)
        case .toggleConnectionHandles: return KeyBinding("k", cmd | opt)
        case .toggleBoardAppearance: return KeyBinding("d", cmd | opt)
        case .showShortcuts: return KeyBinding("/", cmd)
        case .findOnBoard: return KeyBinding("f", cmd)
        case .printBoard: return KeyBinding("p", cmd)
        case .addScene: return KeyBinding("s", cmd | shift)
        case .nextScene: return KeyBinding("]", cmd | opt)
        case .previousScene: return KeyBinding("[", cmd | opt)
        }
    }

    static func actions(in category: ShortcutCategory) -> [ShortcutAction] {
        allCases.filter { $0.category == category }
    }
}

/// Shortcuts that are fixed and shown in the shortcut sheet for reference.
enum FixedShortcut: CaseIterable {
    case editText, endEditing, delete, nudge, nudgeFar, pan, duplicateDrag, multiSelect, cycle, undo, redo, copyPaste, selectAll, zoomGesture
    case connect, lineLabel, tableCells, quickInsertKeys

    var keys: String {
        switch self {
        case .editText: return "↩ or double-click"
        case .endEditing: return "⎋"
        case .delete: return "⌫"
        case .nudge: return "← → ↑ ↓"
        case .nudgeFar: return "⇧ + arrows"
        case .pan: return "Space + drag"
        case .duplicateDrag: return "⌥ + drag"
        case .multiSelect: return "⇧ + click"
        case .cycle: return "⇥ / ⇧⇥"
        case .undo: return "⌘Z"
        case .redo: return "⇧⌘Z"
        case .copyPaste: return "⌘C  ⌘X  ⌘V"
        case .selectAll: return "⌘A"
        case .zoomGesture: return "Pinch or ⌘ + scroll"
        case .connect: return "Drag a dot"
        case .lineLabel: return "Double-click a line"
        case .tableCells: return "⇥  ↩"
        case .quickInsertKeys: return "/ then ⇥ and ↩"
        }
    }

    var title: String {
        switch self {
        case .editText: return "Edit text of the selected item"
        case .endEditing: return "Stop editing, or go back to the Select tool"
        case .delete: return "Delete selection"
        case .nudge: return "Nudge selection"
        case .nudgeFar: return "Nudge 10 points"
        case .pan: return "Pan the board"
        case .duplicateDrag: return "Duplicate while dragging"
        case .multiSelect: return "Add to selection"
        case .cycle: return "Select next or previous item"
        case .undo: return "Undo"
        case .redo: return "Redo"
        case .copyPaste: return "Copy, cut, paste"
        case .selectAll: return "Select all"
        case .zoomGesture: return "Zoom"
        case .connect: return "Connect items (drop on empty board to add a shape)"
        case .lineLabel: return "Add a label to a line"
        case .tableCells: return "Next cell, cell below (in a table)"
        case .quickInsertKeys: return "Quick insert: type, Tab to complete, Return to add"
        }
    }
}
