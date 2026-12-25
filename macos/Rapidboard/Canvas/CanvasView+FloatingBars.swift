import AppKit
import SwiftUI

/// The bars that float over the board next to the selection: the format bar
/// above selected items (or under an item being typed in) and the line bar
/// above a selected line.
extension CanvasView {
    func updateFloatingBars() {
        updateConnectorPill()
        updateFormatBar()
        updateArrangeButton()
        positionMediaOverlays()
    }

    /// Shows the round arrange button under a selection of two or more items.
    func updateArrangeButton() {
        let lookup = editor.lookup
        let selected = editor.selectedItems
        guard barsAllowed, editingItemID == nil, selected.count >= 2,
              let area = selected.map({ BoardRenderer.visualBounds(of: $0, items: lookup) }).unionRect else {
            arrangeButton?.isHidden = true
            return
        }
        let button: NSHostingView<ArrangeButtonView>
        if let existing = arrangeButton {
            button = existing
        } else {
            button = NSHostingView(rootView: ArrangeButtonView(editor: editor))
            addSubview(button)
            arrangeButton = button
        }
        let size = button.fittingSize
        let rect = viewRect(area)
        let gap: CGFloat = CanvasView.connectionHandlesVisible ? 40 : 8
        var frame = CGRect(x: rect.midX - size.width / 2, y: rect.maxY + gap, width: size.width, height: size.height)
        if frame.maxY > self.bounds.height - 60 {
            frame.origin.y = rect.minY - gap - size.height - 50
        }
        place(button, in: frame)
    }

    private var barsAllowed: Bool {
        guard quickInsert == nil, !editor.tool.isDrawingTool else { return false }
        if case .none = dragMode { return true }
        return false
    }

    /// Shows the line bar above the selected line, or hides it.
    func updateConnectorPill() {
        guard barsAllowed, let connector = singleSelectedConnector, !connector.locked, editingItemID == nil,
              let route = ConnectorGeometry.route(for: connector, items: editor.lookup) else {
            connectorPill?.isHidden = true
            return
        }
        let pill: NSHostingView<ConnectorPillView>
        if let existing = connectorPill {
            pill = existing
        } else {
            pill = NSHostingView(rootView: ConnectorPillView(editor: editor))
            addSubview(pill)
            connectorPill = pill
        }
        let size = pill.fittingSize
        let anchor = viewPoint(route.bendHandle)
        var frame = CGRect(x: anchor.x - size.width / 2, y: anchor.y - size.height - 16,
                           width: size.width, height: size.height)
        if frame.minY < 8 { frame.origin.y = anchor.y + 16 }
        place(pill, in: frame)
    }

    /// Shows the format bar above the selection, or under the item being typed in.
    func updateFormatBar() {
        let lookup = editor.lookup
        let selected = editor.selectedItems.filter { !$0.isConnector && !$0.locked }
        let editing = editingItemID != nil
        guard barsAllowed, !selected.isEmpty,
              let bounds = selected.map({ BoardRenderer.visualBounds(of: $0, items: lookup) }).unionRect else {
            formatBar?.isHidden = true
            return
        }
        let bar: NSHostingView<FormatBar>
        if let existing = formatBar {
            bar = existing
            if formatBarShowsTextOnly != editing {
                bar.rootView = FormatBar(editor: editor, editingText: editing)
            }
        } else {
            bar = NSHostingView(rootView: FormatBar(editor: editor, editingText: editing))
            addSubview(bar)
            formatBar = bar
        }
        formatBarShowsTextOnly = editing
        let size = bar.fittingSize
        let rect = viewRect(bounds)
        // Leave room for the connection arrows above and below the selection.
        let gap: CGFloat = CanvasView.connectionHandlesVisible && !editing ? 46 : 12
        var frame = CGRect(x: rect.midX - size.width / 2, y: rect.minY - gap - size.height,
                           width: size.width, height: size.height)
        if editing || frame.minY < 8 {
            frame.origin.y = rect.maxY + gap
        }
        place(bar, in: frame)
    }

    private func place(_ view: NSView, in proposed: CGRect) {
        var frame = proposed
        frame.origin.x = min(max(8, frame.origin.x), max(8, bounds.width - frame.width - 8))
        frame.origin.y = min(max(8, frame.origin.y), max(8, bounds.height - frame.height - 8))
        frame = frame.integral
        if view.frame != frame { view.frame = frame }
        view.isHidden = false
    }
}
