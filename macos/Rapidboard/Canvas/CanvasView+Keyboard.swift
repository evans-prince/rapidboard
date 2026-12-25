import AppKit

extension CanvasView: NSMenuItemValidation {
    // MARK: - Keys

    override func keyDown(with event: NSEvent) {
        if handleKey(event) { return }
        super.keyDown(with: event)
    }

    override func keyUp(with event: NSEvent) {
        if event.keyCode == KeyCode.space {
            spaceHeld = false
            refreshCursor()
            return
        }
        super.keyUp(with: event)
    }

    /// Command-key handling for the canvas. Runs before the menu bar, so
    /// standard editing keys work even when the menu wiring differs.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown, let window else { return super.performKeyEquivalent(with: event) }
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let canvasFocused = window.firstResponder === self
        let editorFocused = textView != nil && window.firstResponder === textView

        if canvasFocused || editorFocused {
            if flags == .command && key == "z" {
                undo(nil)
                return true
            }
            if flags == [.command, .shift] && key == "z" {
                redo(nil)
                return true
            }
        }

        if canvasFocused && flags == .command {
            switch key {
            case "c": copy(nil); return true
            case "x": cut(nil); return true
            case "v": paste(nil); return true
            case "a": editor.selectAll(); return true
            default: break
            }
        }

        if canvasFocused, let binding = KeyBinding(event: event), binding.hasCommandOrControl,
           let action = ShortcutStore.shared.canvasAction(for: binding) {
            runShortcut(action)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if editor.tool == .shapePen {
            switch event.keyCode {
            case KeyCode.escape, KeyCode.returnKey, KeyCode.enter:
                endPen()
                return true
            case KeyCode.delete, KeyCode.forwardDelete:
                if !penPoints.isEmpty {
                    penPoints.removeLast()
                    needsDisplay = true
                }
                return true
            default:
                break
            }
        }
        if pointEditID != nil {
            switch event.keyCode {
            case KeyCode.escape, KeyCode.returnKey, KeyCode.enter:
                endPointEditing()
                return true
            case KeyCode.delete, KeyCode.forwardDelete:
                if deleteSelectedPoint() { return true }
            default:
                break
            }
        }
        if spinModelID != nil && (event.keyCode == KeyCode.escape || event.keyCode == KeyCode.returnKey) {
            endSpinning()
            return true
        }
        if event.keyCode == KeyCode.escape && !mediaPlayers.isEmpty && editor.selection.isEmpty {
            stopAllMedia()
            return true
        }
        switch event.keyCode {
        case KeyCode.delete, KeyCode.forwardDelete:
            if flags.isEmpty || flags == .command {
                editor.deleteSelection()
                return true
            }
        case KeyCode.escape:
            if cancelDrag() { return true }
            if editor.tool != .select {
                editor.tool = .select
                refreshCursor()
            } else {
                editor.clearSelection()
            }
            return true
        case KeyCode.returnKey, KeyCode.enter:
            if flags.isEmpty {
                editor.beginEditingSelection()
                return true
            }
        case KeyCode.space:
            if flags.isEmpty {
                if !event.isARepeat {
                    spaceHeld = true
                    refreshCursor()
                }
                return true
            }
        case KeyCode.tab:
            if flags.isEmpty || flags == .shift {
                selectNextItem(backwards: flags == .shift)
                return true
            }
        case KeyCode.leftArrow, KeyCode.rightArrow, KeyCode.upArrow, KeyCode.downArrow:
            if flags.isSubset(of: .shift) && editor.hasSelection {
                let step: CGFloat = flags.contains(.shift) ? 10 : 1
                switch event.keyCode {
                case KeyCode.leftArrow: nudge(dx: -step, dy: 0)
                case KeyCode.rightArrow: nudge(dx: step, dy: 0)
                case KeyCode.upArrow: nudge(dx: 0, dy: -step)
                default: nudge(dx: 0, dy: step)
                }
                return true
            }
        default:
            break
        }

        // Like Freeform: with one item selected, typing writes in it.
        if startTypingInSelection(event, flags: flags) { return true }

        if let binding = KeyBinding(event: event), let action = ShortcutStore.shared.canvasAction(for: binding) {
            let alwaysOn: Set<ShortcutAction> = [.quickInsert, .showShortcutsKey]
            if !binding.hasCommandOrControl && !SettingsKeys.singleKeyShortcutsOn && !alwaysOn.contains(action) {
                return false
            }
            runShortcut(action)
            return true
        }
        return false
    }

    /// Starts editing the selected item's text with the typed character, when one
    /// item that takes text is selected. / still opens Quick Insert.
    private func startTypingInSelection(_ event: NSEvent, flags: NSEvent.ModifierFlags) -> Bool {
        guard flags.isSubset(of: [.shift, .option]), editingItemID == nil,
              editor.selection.count == 1, let id = editor.selection.first,
              let item = editor.item(id), item.hasText, !item.locked,
              let typed = event.characters, typed.count == 1, typed != "/",
              let scalar = typed.unicodeScalars.first,
              !CharacterSet.controlCharacters.contains(scalar),
              scalar.value < 0xF700 || scalar.value > 0xF8FF  // function and arrow keys
        else { return false }
        beginTextEditing(id)
        guard let tv = textView else { return false }
        tv.insertText(typed, replacementRange: tv.selectedRange())
        return true
    }

    /// Stops a drag in progress and puts things back. Returns false when nothing was being dragged.
    private func cancelDrag() -> Bool {
        if case .none = dragMode { return false }
        editor.cancelInteraction()
        dragMode = .none
        guides = []
        dragHUD = nil
        dragCursor = nil
        lastSnapSignature = ""
        connectionTarget = nil
        dragActionName = ""
        refreshCursor()
        needsDisplay = true
        return true
    }

    private func nudge(dx: CGFloat, dy: CGFloat) {
        let ids = editor.selection
        let delta = CGPoint(x: dx, y: dy)
        editor.modify("Move", coalesceKey: "nudge") { items in
            for i in items.indices where ids.contains(items[i].id) && !items[i].locked {
                if var data = items[i].connector {
                    if !data.start.isAttached { data.start.point = data.start.point + delta }
                    if !data.end.isAttached { data.end.point = data.end.point + delta }
                    items[i].connector = data
                } else {
                    items[i].frame = items[i].frame.offsetBy(dx: dx, dy: dy)
                }
            }
        }
    }

    private func selectNextItem(backwards: Bool) {
        let items = editor.board.items.filter { !$0.isConnector }
        guard !items.isEmpty else { return }
        var index = 0
        if let current = editor.selection.first, let i = items.firstIndex(where: { $0.id == current }) {
            index = backwards ? (i - 1 + items.count) % items.count : (i + 1) % items.count
        }
        editor.selection = [items[index].id]
    }

    /// Runs a canvas shortcut. New items go where the pointer is, or in the middle of the view.
    func runShortcut(_ action: ShortcutAction) {
        let point = pointerBoardLocation
        if let kind = action.shapeKind {
            editor.addShape(kind, at: point)
            return
        }
        switch action {
        case .toolSelect: editor.tool = .select
        case .toolHand: editor.tool = .hand
        case .toolLine: editor.tool = .line
        case .toolArrow: editor.tool = .arrow
        case .toolPen: editor.tool = .pen
        case .toolHighlighter: editor.tool = .highlighter
        case .toolEraser: editor.tool = .eraser
        case .insertSticky: editor.addSticky(at: point)
        case .insertText: editor.addText(at: point)
        case .insertCard: editor.addCard(at: point)
        case .insertTable: editor.addTable(at: point)
        case .showShortcutsKey: AppState.shared.showShortcuts = true
        case .quickInsert: showQuickInsert()
        default: break // Menu commands are handled by the menu bar.
        }
        if editor.tool != .select { editor.clearSelection() }
        refreshCursor()
    }

    // MARK: - Quick Insert

    /// Opens the / command field at the pointer.
    func showQuickInsert() {
        endTextEditing()
        closeQuickInsert()
        var anchor = CGPoint(x: bounds.midX - QuickInsertView.width / 2, y: bounds.midY - 60)
        if let window {
            let p = convert(window.mouseLocationOutsideOfEventStream, from: nil)
            if bounds.contains(p) { anchor = p }
        }
        let target = boardPoint(anchor)
        let view = QuickInsertView()
        view.onChoose = { [weak self] command in
            self?.closeQuickInsert()
            self?.runQuickInsert(command, at: target)
        }
        view.onCancel = { [weak self] in
            self?.closeQuickInsert()
        }
        let maxHeight: CGFloat = 220
        let x = min(max(8, anchor.x + 10), max(8, bounds.maxX - QuickInsertView.width - 8))
        let y = min(max(8, anchor.y + 10), max(8, bounds.maxY - maxHeight - 8))
        view.setFrameOrigin(CGPoint(x: x, y: y))
        addSubview(view)
        quickInsert = view
        view.focus()
    }

    func closeQuickInsert() {
        guard let view = quickInsert else { return }
        quickInsert = nil
        view.onChoose = nil
        view.onCancel = nil
        view.removeFromSuperview()
        window?.makeFirstResponder(self)
    }

    private func runQuickInsert(_ command: QuickInsertCommand, at point: CGPoint) {
        switch command.action {
        case .sticky: editor.addSticky(at: point)
        case .text: editor.addText(at: point)
        case .card: editor.addCard(at: point)
        case .table: editor.addTable(at: point)
        case .media: editor.insertMediaWithPanel()
        case .shape(let kind): editor.addShape(kind, at: point)
        case .square: editor.addSquare(at: point)
        case .library(let name):
            if let icon = ShapeLibrary.shared.icon(named: name) {
                editor.addLibraryShape(icon, at: point)
            }
        case .curve: editor.addLine(style: .curved, endHead: .none, at: point)
        case .openLibrary: editor.showShapeLibrary = true
        case .openImageLibrary: editor.showImageLibrary = true
        case .photos: editor.showPhotosPicker = true
        case .sticker(let file):
            if let sticker = StickerLibrary.shared.sticker(file: file) {
                editor.insertSticker(sticker, at: point)
            }
        case .tool(let tool):
            editor.tool = tool
            if tool != .select { editor.clearSelection() }
        }
        refreshCursor()
    }

    // MARK: - Edit menu actions

    @objc func undo(_ sender: Any?) {
        if editingItemID != nil {
            if textUndoManager.canUndo {
                textUndoManager.undo()
                return
            }
            endTextEditing()
        }
        if editor.undoManager.canUndo { editor.undoManager.undo() } else { NSSound.beep() }
    }

    @objc func redo(_ sender: Any?) {
        if editingItemID != nil {
            if textUndoManager.canRedo {
                textUndoManager.redo()
                return
            }
            endTextEditing()
        }
        if editor.undoManager.canRedo { editor.undoManager.redo() } else { NSSound.beep() }
    }

    @objc func copy(_ sender: Any?) {
        editor.copySelection()
    }

    @objc func cut(_ sender: Any?) {
        editor.cutSelection()
    }

    @objc func paste(_ sender: Any?) {
        editor.paste(at: nil)
    }

    @objc func delete(_ sender: Any?) {
        editor.deleteSelection()
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(undo(_:)):
            menuItem.title = editor.undoManager.undoMenuItemTitle
            return editor.undoManager.canUndo || textUndoManager.canUndo
        case #selector(redo(_:)):
            menuItem.title = editor.undoManager.redoMenuItemTitle
            return editor.undoManager.canRedo || textUndoManager.canRedo
        case #selector(copy(_:)), #selector(cut(_:)), #selector(delete(_:)):
            return editor.hasSelection
        case #selector(paste(_:)):
            return editor.canPaste
        default:
            return true
        }
    }

    // MARK: - Right-click menu

    override func menu(for event: NSEvent) -> NSMenu? {
        if editingItemID != nil { endTextEditing() }
        let bp = boardPoint(location(of: event))
        let menu = NSMenu()
        if let id = itemID(atBoardPoint: bp) {
            if !editor.selection.contains(id) {
                editor.selection = editor.expandGroups([id])
            }
            if let item = editor.item(id) {
                addSpecialItems(for: item, to: menu)
            }
            menu.addItem(ActionMenuItem("Cut") { [weak self] in self?.editor.cutSelection() })
            menu.addItem(ActionMenuItem("Copy") { [weak self] in self?.editor.copySelection() })
            menu.addItem(ActionMenuItem("Duplicate") { [weak self] in self?.editor.duplicateSelection() })
            menu.addItem(ActionMenuItem("Delete") { [weak self] in self?.editor.deleteSelection() })
            menu.addItem(.separator())
            menu.addItem(ActionMenuItem("Bring to Front") { [weak self] in self?.editor.bringToFront() })
            menu.addItem(ActionMenuItem("Send to Back") { [weak self] in self?.editor.sendToBack() })
            menu.addItem(.separator())
            if editor.canGroup {
                menu.addItem(ActionMenuItem("Group") { [weak self] in self?.editor.groupSelection() })
            }
            if editor.canUngroup {
                menu.addItem(ActionMenuItem("Ungroup") { [weak self] in self?.editor.ungroupSelection() })
            }
            let lockTitle = editor.selectionIsLocked ? "Unlock" : "Lock"
            menu.addItem(ActionMenuItem(lockTitle) { [weak self] in self?.editor.toggleLock() })
        } else {
            editor.clearSelection()
            menu.addItem(ActionMenuItem("Paste") { [weak self] in self?.editor.paste(at: bp) })
            menu.addItem(.separator())
            menu.addItem(ActionMenuItem("Add Sticky Note Here") { [weak self] in self?.editor.addSticky(at: bp) })
            menu.addItem(ActionMenuItem("Add Text Here") { [weak self] in self?.editor.addText(at: bp) })
            menu.addItem(ActionMenuItem("Add Rectangle Here") { [weak self] in self?.editor.addShape(.rectangle, at: bp) })
            menu.addItem(.separator())
            menu.addItem(ActionMenuItem("Select All") { [weak self] in self?.editor.selectAll() })
            menu.addItem(ActionMenuItem("Zoom to Fit") { [weak self] in self?.editor.zoomToFit() })
        }
        return menu
    }
}

extension CanvasView {
    /// Menu items that only some items have: play, turn, edit points, open links.
    func addSpecialItems(for item: BoardItem, to menu: NSMenu) {
        let before = menu.items.count
        switch AttachmentKind.of(item) {
        case .video, .audio:
            if mediaPlayers[item.id] == nil {
                menu.addItem(ActionMenuItem("Play") { [weak self] in self?.playMedia(item) })
            } else {
                menu.addItem(ActionMenuItem("Stop Playing") { [weak self] in self?.stopMedia(item.id) })
            }
        case .model:
            menu.addItem(ActionMenuItem("Turn 3D Model") { [weak self] in self?.beginSpinning(item.id) })
            menu.addItem(ActionMenuItem("Reset 3D View") { [weak self] in
                self?.editor.modifySelected("Reset 3D View") { $0.modelAngles = AttachmentPreviews.defaultModelAngles }
            })
        case .other:
            break
        }
        if item.kind == .shape && editor.canMakeEditable {
            let title = item.outline == nil ? "Make Editable" : "Edit Points"
            menu.addItem(ActionMenuItem(title) { [weak self] in self?.editor.makeEditable() })
        }
        for link in TextLayout.links(in: item.text).prefix(3) {
            let name = link.url.host ?? link.url.absoluteString
            menu.addItem(ActionMenuItem("Open \(name)") { NSWorkspace.shared.open(link.url) })
        }
        if item.kind == .card, item.link != nil {
            menu.addItem(ActionMenuItem("Refresh Link Preview") { [weak self] in self?.editor.refreshLinkPreviews() })
        }
        if menu.items.count > before {
            menu.addItem(.separator())
        }
    }
}

/// A menu item that runs a closure.
final class ActionMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    @objc private func run() {
        handler()
    }
}

/// Hardware key codes for keys that have no printable character.
enum KeyCode {
    static let returnKey: UInt16 = 36
    static let tab: UInt16 = 48
    static let space: UInt16 = 49
    static let delete: UInt16 = 51
    static let escape: UInt16 = 53
    static let enter: UInt16 = 76
    static let forwardDelete: UInt16 = 117
    static let leftArrow: UInt16 = 123
    static let rightArrow: UInt16 = 124
    static let downArrow: UInt16 = 125
    static let upArrow: UInt16 = 126
}
