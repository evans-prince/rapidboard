import AppKit

/// In-place text editing. An NSTextView is laid over the item (or the table
/// cell), scaled with the zoom, and the item's text updates as you type.
extension CanvasView: NSTextViewDelegate {
    /// Starts editing an item's text, or one cell of a table.
    /// - Parameters:
    ///   - cell: the table cell to edit; ignored for other items.
    ///   - snapshotBefore: the items before the item was added, so adding and
    ///     typing become one undo step.
    func beginTextEditing(_ id: UUID, cell: (row: Int, column: Int)? = nil,
                          snapshotBefore: [BoardItem]? = nil, actionName: String = "Edit Text") {
        guard let item = editor.item(id), item.hasText || item.kind == .table || item.isConnector, !item.locked else {
            if let snapshotBefore {
                editor.commit(from: snapshotBefore, actionName: actionName)
            }
            return
        }
        endTextEditing()
        editor.selection = [id]
        editingItemID = id
        editingCell = item.kind == .table ? (cell ?? (0, 0)) : nil
        editor.editingItemID = id
        editingSnapshot = snapshotBefore ?? editor.board.items
        editingActionName = actionName
        textUndoManager.removeAllActions()

        let tv = NSTextView(frame: .zero)
        tv.delegate = self
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.drawsBackground = false
        tv.isVerticallyResizable = false
        tv.isHorizontallyResizable = false
        tv.textContainerInset = .zero
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainer?.widthTracksTextView = true
        tv.textContainer?.heightTracksTextView = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.usesFindBar = false
        tv.focusRingType = .none
        tv.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        tv.string = currentEditedText(of: item)
        textView = tv
        editorFontSize = 0
        editorTextStyle = nil
        addSubview(tv)
        positionTextEditor()
        window?.makeFirstResponder(tv)
        let length = (tv.string as NSString).length
        tv.setSelectedRange(NSRange(location: length, length: 0))
        needsDisplay = true
    }

    private func currentEditedText(of item: BoardItem) -> String {
        if item.kind == .table, let cell = editingCell {
            return TableLayout.data(of: item).text(cell.row, cell.column)
        }
        return item.text
    }

    /// Writes typed text into the item (or the table cell) without registering undo.
    private func storeText(_ text: String, id: UUID, cell: (row: Int, column: Int)?) {
        editor.liveUpdate { items in
            guard let i = items.firstIndex(where: { $0.id == id }) else { return }
            if items[i].kind == .table, let cell {
                var table = TableLayout.data(of: items[i])
                table.setText(text, cell.row, cell.column)
                items[i].table = table
            } else {
                items[i].text = text
                if items[i].autoHeight {
                    items[i].frame.size.height = TextLayout.fittedTextBoxHeight(for: items[i])
                }
            }
        }
    }

    /// Ends editing. Empty text boxes are removed.
    func endTextEditing(commit: Bool = true) {
        guard let tv = textView, let id = editingItemID else { return }
        let text = tv.string
        let cell = editingCell
        textView = nil
        editingItemID = nil
        editingCell = nil
        editor.editingItemID = nil
        tv.delegate = nil
        let hadFocus = window?.firstResponder === tv
        tv.removeFromSuperview()
        textUndoManager.removeAllActions()
        if hadFocus {
            window?.makeFirstResponder(self)
        }
        let snapshot = editingSnapshot
        editingSnapshot = nil

        if commit, let item = editor.item(id) {
            if item.kind == .text && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                editor.liveUpdate { items in items.removeAll { $0.id == id } }
                editor.selection.remove(id)
            } else {
                storeText(text, id: id, cell: cell)
            }
        }
        if let snapshot {
            editor.commit(from: snapshot, actionName: editingActionName)
        }
        needsDisplay = true
    }

    /// Moves to another table cell while editing, keeping one undo step.
    private func moveToCell(_ row: Int, _ column: Int) {
        guard let tv = textView, let id = editingItemID, let item = editor.item(id), item.kind == .table else { return }
        storeText(tv.string, id: id, cell: editingCell)
        let table = TableLayout.data(of: item)
        let r = (row + table.rows) % table.rows
        let c = (column + table.columns) % table.columns
        editingCell = (r, c)
        tv.string = table.text(r, c)
        textUndoManager.removeAllActions()
        editorTextStyle = nil
        positionTextEditor()
        tv.setSelectedRange(NSRange(location: 0, length: (tv.string as NSString).length))
        needsDisplay = true
    }

    /// Keeps the text view on top of its item as the board pans, zooms or changes.
    /// Called after the text style changes from the format bar while typing.
    func textStyleDidChange() {
        if textView != nil { positionTextEditor() }
    }

    func positionTextEditor() {
        guard let tv = textView, let id = editingItemID, let item = editor.item(id) else { return }
        let dark = isDark
        let style: TextStyle
        let fontSize: CGFloat
        let rect: CGRect
        if item.kind == .table, let cell = editingCell {
            style = TableLayout.style(of: item, row: cell.row, dark: dark)
            fontSize = style.fontSize
            rect = TableLayout.textBlockRect(of: item, row: cell.row, column: cell.column, text: tv.string, dark: dark)
        } else if item.isConnector {
            // A line's label, centered on the line.
            var labelStyle = item.textStyle
            labelStyle.color = labelStyle.color.adapted(dark: dark)
            style = labelStyle
            fontSize = labelStyle.fontSize
            let lookup = editor.lookup
            let label = ConnectorGeometry.labelRect(for: item, items: lookup, text: tv.string)
                ?? CGRect(center: .zero, size: CGSize(width: 24, height: fontSize * 1.3))
            rect = CGRect(center: label.center, size: CGSize(width: max(label.width + 12, 60), height: label.height))
        } else {
            style = TextLayout.displayStyle(for: item, dark: dark)
            fontSize = TextLayout.effectiveFontSize(for: item)
            let container = TextLayout.textContainerRect(for: item)
            if TextLayout.centersVertically(item) {
                let height = min(container.height,
                                 TextLayout.textHeight(tv.string, style: style, fontSize: fontSize, width: container.width))
                var top: CGFloat = container.midY - height / 2
                if item.textVertical == "top" { top = container.minY }
                if item.textVertical == "bottom" { top = container.maxY - height }
                rect = CGRect(x: container.minX, y: top, width: container.width, height: height)
            } else {
                rect = container
            }
        }
        if abs(fontSize * editor.zoom - editorFontSize) > 0.01 || editorTextStyle != style {
            applyTextAttributes(to: tv, style: style, fontSize: fontSize)
        }
        // Rotated items are edited upright, centered on the item.
        let frame = viewRect(rect).integral
        if tv.frame != frame {
            tv.frame = frame
        }
        tv.textContainer?.containerSize = CGSize(width: frame.width, height: .greatestFiniteMagnitude)
    }

    private func applyTextAttributes(to tv: NSTextView, style: TextStyle, fontSize: CGFloat) {
        let scaled = fontSize * editor.zoom
        let attributes = TextLayout.attributes(for: style, fontSize: scaled)
        tv.typingAttributes = attributes
        if let paragraph = attributes[.paragraphStyle] as? NSParagraphStyle {
            tv.defaultParagraphStyle = paragraph
        }
        if let storage = tv.textStorage, storage.length > 0, !tv.hasMarkedText() {
            storage.setAttributes(attributes, range: NSRange(location: 0, length: storage.length))
        }
        tv.insertionPointColor = style.color.nsColor
        tv.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        editorFontSize = scaled
        editorTextStyle = style
    }

    // MARK: NSTextViewDelegate

    func textDidChange(_ notification: Notification) {
        guard let tv = textView, let id = editingItemID else { return }
        storeText(tv.string, id: id, cell: editingCell)
        positionTextEditor()
    }

    func textDidEndEditing(_ notification: Notification) {
        // The text view lost focus, for example to the sidebar.
        endTextEditing()
    }

    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            endTextEditing()
            return true
        }
        if let cell = editingCell {
            // In a table, Tab and Return move between cells like a spreadsheet.
            switch commandSelector {
            case #selector(NSResponder.insertTab(_:)):
                moveToCell(cell.row + (cell.column + 1 == columnCount ? 1 : 0), cell.column + 1)
                return true
            case #selector(NSResponder.insertBacktab(_:)):
                moveToCell(cell.row - (cell.column == 0 ? 1 : 0), cell.column - 1)
                return true
            case #selector(NSResponder.insertNewline(_:)):
                moveToCell(cell.row + 1, cell.column)
                return true
            default:
                break
            }
        }
        return false
    }

    private var columnCount: Int {
        guard let id = editingItemID, let item = editor.item(id) else { return 1 }
        return TableLayout.data(of: item).columns
    }

    func undoManager(for view: NSTextView) -> UndoManager? {
        textUndoManager
    }
}
