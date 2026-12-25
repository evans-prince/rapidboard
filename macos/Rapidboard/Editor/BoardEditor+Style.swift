import AppKit

/// The look of an item that Copy Style and Paste Style carry: colors, line and text styling.
struct CopiedStyle {
    var fill: RGBA?
    var stroke: RGBA?
    var strokeWidth: CGFloat
    var dashed: Bool
    var dotted: Bool
    var shadow: Bool
    var opacity: CGFloat
    var textStyle: TextStyle
    var connectorStyle: ConnectorStyle?
    var startHead: ArrowHead?
    var endHead: ArrowHead?
}

extension BoardEditor {
    /// Kept for the whole session, like Freeform's Copy Style.
    static var copiedStyle: CopiedStyle?

    var canCopyStyle: Bool { selectedItems.count == 1 }
    var canPasteStyle: Bool { Self.copiedStyle != nil && hasSelection && !selectionIsLocked }

    func copyStyle() {
        guard let item = selectedItems.first else { return }
        Self.copiedStyle = CopiedStyle(fill: item.fill, stroke: item.stroke, strokeWidth: item.strokeWidth,
                                       dashed: item.dashed, dotted: item.dotted, shadow: item.shadow,
                                       opacity: item.opacity, textStyle: item.textStyle,
                                       connectorStyle: item.connector?.style,
                                       startHead: item.connector?.startHead, endHead: item.connector?.endHead)
    }

    func pasteStyle() {
        guard let style = Self.copiedStyle else { return }
        canvas?.endTextEditing()
        modifySelected("Paste Style") { item in
            switch item.kind {
            case .sticky:
                if let fill = style.fill { item.fill = fill }
            case .shape, .text, .card, .table:
                item.fill = style.fill
                item.stroke = style.stroke
            case .image:
                item.stroke = style.stroke
            case .connector:
                if let stroke = style.stroke { item.stroke = stroke }
                if let kind = style.connectorStyle { item.connector?.style = kind }
                if let head = style.startHead { item.connector?.startHead = head }
                if let head = style.endHead { item.connector?.endHead = head }
            case .pdf, .file, .drawing:
                break
            }
            item.strokeWidth = style.strokeWidth
            item.dashed = style.dashed
            item.dotted = style.dotted
            item.shadow = style.shadow
            item.opacity = style.opacity
            if item.usesTextStyle || item.isConnector {
                item.textStyle = style.textStyle
            }
        }
    }

    func toggleShadow() {
        guard hasSelection else { return }
        let on = !selectedItems.allSatisfy(\.shadow)
        modifySelected(on ? "Add Shadow" : "Remove Shadow") { item in
            if !item.isConnector { item.shadow = on }
        }
    }

    /// Sets a fixed board color, or nil to follow light and dark mode.
    func setBoardColor(_ color: RGBA?) {
        guard board.canvasColor != color else { return }
        board.canvasColor = color
        didChange()
        canvas?.needsDisplay = true
    }
}
