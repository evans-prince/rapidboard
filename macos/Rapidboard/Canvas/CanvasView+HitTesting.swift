import AppKit

extension CanvasView {
    // MARK: - Items under the pointer

    /// Tolerance for clicks, in board units, so it feels the same at any zoom.
    var hitTolerance: CGFloat { 6 / editor.zoom }

    /// The topmost item at a board point.
    func itemID(atBoardPoint point: CGPoint, excluding: Set<UUID> = [], includeConnectors: Bool = true) -> UUID? {
        let lookup = editor.lookup
        for item in editor.board.items.reversed() where !excluding.contains(item.id) {
            if item.isConnector && !includeConnectors { continue }
            if hitTest(item, at: point, lookup: lookup) {
                return item.id
            }
        }
        return nil
    }

    func hitTest(_ item: BoardItem, at point: CGPoint, lookup: [UUID: BoardItem]) -> Bool {
        let tolerance = hitTolerance
        switch item.kind {
        case .connector:
            guard let route = ConnectorGeometry.route(for: item, items: lookup) else { return false }
            if let label = ConnectorGeometry.labelRect(for: item, items: lookup), label.insetBy(dx: -6, dy: -3).contains(point) {
                return true
            }
            return distance(from: point, toPolyline: route.samples) <= tolerance + item.strokeWidth / 2 + 2
        case .drawing:
            let local = point.rotated(by: -item.rotation, around: item.center)
            guard item.frame.insetBy(dx: -tolerance, dy: -tolerance).contains(local),
                  let drawing = item.drawing else { return false }
            let sx = item.frame.width / max(drawing.baseSize.width, 0.001)
            let sy = item.frame.height / max(drawing.baseSize.height, 0.001)
            for stroke in drawing.strokes {
                let points = stroke.points.map { CGPoint(x: item.frame.minX + $0.x * sx, y: item.frame.minY + $0.y * sy) }
                let reach = tolerance + stroke.width * sqrt(abs(sx * sy)) / 2
                if distance(from: local, toPolyline: points) <= reach { return true }
            }
            return false
        default:
            let local = point.rotated(by: -item.rotation, around: item.center)
            return item.frame.insetBy(dx: -tolerance / 2, dy: -tolerance / 2).contains(local)
        }
    }

    /// Items touched by a marquee rectangle. Lines must be fully inside it.
    func itemIDs(in rect: CGRect) -> Set<UUID> {
        let lookup = editor.lookup
        var result = Set<UUID>()
        for item in editor.board.items {
            let bounds = BoardRenderer.visualBounds(of: item, items: lookup)
            if item.isConnector {
                if rect.contains(bounds.insetBy(dx: item.strokeWidth * 2 + 12, dy: item.strokeWidth * 2 + 12)) {
                    result.insert(item.id)
                }
            } else if rect.intersects(item.frame.rotatedBounds(item.rotation)) {
                result.insert(item.id)
            }
        }
        return result
    }

    // MARK: - Selection frame and handles

    var singleSelectedConnector: BoardItem? {
        guard editor.selection.count == 1, let id = editor.selection.first,
              let item = editor.item(id), item.isConnector else { return nil }
        return item
    }

    func selectionFrame() -> SelectionFrame? {
        guard editingItemID == nil, pointEditID == nil, spinModelID == nil else { return nil }
        let selected = editor.selectedItems.filter { !$0.isConnector }
        guard !selected.isEmpty, !selected.contains(where: \.locked) else { return nil }
        if selected.count == 1, let item = selected.first {
            let handles: [(Int, Int)]
            if item.autoHeight {
                handles = [(-1, 0), (1, 0)]
            } else if item.keepsAspectRatio {
                handles = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
            } else {
                handles = Self.allHandles
            }
            return SelectionFrame(rect: item.frame, rotation: item.rotation, itemID: item.id,
                                  allowsRotation: true, handles: handles)
        }
        guard let rect = selected.map({ $0.frame.rotatedBounds($0.rotation) }).unionRect else { return nil }
        let corners: [(Int, Int)] = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
        return SelectionFrame(rect: rect, rotation: 0, itemID: nil, allowsRotation: true, handles: corners)
    }

    static let allHandles: [(Int, Int)] = [(-1, -1), (0, -1), (1, -1), (1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0)]

    func handlePoint(_ handle: (Int, Int), in frame: SelectionFrame) -> CGPoint {
        let r = frame.rect
        let local = CGPoint(x: r.midX + CGFloat(handle.0) * r.width / 2, y: r.midY + CGFloat(handle.1) * r.height / 2)
        return local.rotated(by: frame.rotation, around: r.center)
    }

    func rotationHandlePoint(in frame: SelectionFrame) -> CGPoint {
        let r = frame.rect
        let gap: CGFloat = 18 / editor.zoom
        let local = CGPoint(x: r.maxX + gap, y: r.minY - gap)
        return local.rotated(by: frame.rotation, around: r.center)
    }

    /// The green handle of a selected shape, in board coordinates: the corner radius of a
    /// rounded rectangle or the tip of a speech bubble's tail. Nil for other items.
    func shapeAdjustPoint(for item: BoardItem) -> CGPoint? {
        guard item.kind == .shape, item.libraryShape == nil, item.outline == nil, !item.locked else { return nil }
        let f = item.frame
        let local: CGPoint
        switch item.shape ?? .rectangle {
        case .roundedRectangle:
            let fraction: CGFloat = item.cornerRadius ?? ShapePaths.defaultCornerFraction
            let radius: CGFloat = fraction * min(f.width, f.height) / 2
            local = CGPoint(x: f.minX + max(radius, 8 / editor.zoom), y: f.minY)
        case .speechBubble:
            let tail = item.tail ?? ShapePaths.defaultTail
            local = CGPoint(x: f.minX + tail.x * f.width, y: f.minY + tail.y * f.height)
        default:
            return nil
        }
        return local.rotated(by: item.rotation, around: f.center)
    }

    /// The locked item whose unlock button is under a view point.
    func lockButtonItem(atViewPoint point: CGPoint) -> UUID? {
        guard editor.selection.count == 1, let id = editor.selection.first,
              let item = editor.item(id), item.locked, !item.isConnector else { return nil }
        return lockButtonRect(for: item).insetBy(dx: -3, dy: -3).contains(point) ? id : nil
    }

    /// The selection handle under a view point, if any.
    func handle(atViewPoint point: CGPoint) -> CanvasHandle? {
        if let connector = singleSelectedConnector, !connector.locked,
           let route = ConnectorGeometry.route(for: connector, items: editor.lookup) {
            if viewPoint(route.end).distance(to: point) <= Self.handleHitRadius { return .connectorEnd }
            if viewPoint(route.start).distance(to: point) <= Self.handleHitRadius { return .connectorStart }
            if viewPoint(route.bendHandle).distance(to: point) <= Self.handleHitRadius { return .connectorBend }
        }
        guard let frame = selectionFrame() else { return nil }
        if let id = frame.itemID, let item = editor.item(id), let adjust = shapeAdjustPoint(for: item),
           viewPoint(adjust).distance(to: point) <= Self.handleHitRadius {
            return .shapeAdjust
        }
        if frame.allowsRotation, viewPoint(rotationHandlePoint(in: frame)).distance(to: point) <= Self.handleHitRadius {
            return .rotate
        }
        for handle in frame.handles where viewPoint(handlePoint(handle, in: frame)).distance(to: point) <= Self.handleHitRadius {
            return .resize(handle.0, handle.1)
        }
        // Like Freeform, an edge of the selection can be dragged too, not only its dots.
        if let side = edgeHandle(atViewPoint: point, in: frame) {
            return .resize(side.0, side.1)
        }
        return nil
    }

    /// The side handle whose edge is under the pointer, when that side can be dragged.
    func edgeHandle(atViewPoint point: CGPoint, in frame: SelectionFrame) -> (Int, Int)? {
        let r = frame.rect
        let local = boardPoint(point).rotated(by: -frame.rotation, around: r.center)
        let t: CGFloat = 5 / editor.zoom
        let insideX: Bool = local.x > r.minX + t && local.x < r.maxX - t
        let insideY: Bool = local.y > r.minY + t && local.y < r.maxY - t
        var side: (Int, Int)?
        if insideY && abs(local.x - r.minX) <= t { side = (-1, 0) }
        else if insideY && abs(local.x - r.maxX) <= t { side = (1, 0) }
        else if insideX && abs(local.y - r.minY) <= t { side = (0, -1) }
        else if insideX && abs(local.y - r.maxY) <= t { side = (0, 1) }
        guard let found = side, frame.handles.contains(where: { $0.0 == found.0 && $0.1 == found.1 }) else { return nil }
        return found
    }

    // MARK: - Connection dots

    /// The four dots around the hovered (or only selected) item that start a connector.
    func connectionPoints() -> [(id: UUID, side: ConnectorSide, point: CGPoint)] {
        guard editor.tool == .select, editingItemID == nil, pointEditID == nil, spinModelID == nil,
              Self.connectionHandlesVisible else { return [] }
        switch dragMode {
        case .none, .connectorEnd: break
        default: return []
        }
        let candidate: UUID?
        if case .connectorEnd = dragMode {
            candidate = connectionTarget?.id
        } else {
            candidate = hoverItemID ?? (editor.selection.count == 1 ? editor.selection.first : nil)
        }
        guard let id = candidate, let item = editor.item(id), !item.isConnector, !item.locked else { return [] }
        let outset = Self.connectionDotOutset / editor.zoom
        return ConnectorSide.allCases.map { side in
            (id: id, side: side, point: ConnectorGeometry.anchorPoint(of: item, side: side, outset: outset))
        }
    }

    /// The View menu and the board's bottom-right buttons can hide connection dots.
    static var connectionHandlesVisible: Bool {
        UserDefaults.standard.object(forKey: SettingsKeys.showConnectionHandles) as? Bool ?? true
    }

    func connectionPoint(atViewPoint point: CGPoint) -> (id: UUID, side: ConnectorSide)? {
        for dot in connectionPoints() where viewPoint(dot.point).distance(to: point) <= Self.handleHitRadius {
            return (dot.id, dot.side)
        }
        return nil
    }

    /// The item and side a dragged connector end should attach to.
    func attachmentTarget(at boardPoint: CGPoint, excluding ids: Set<UUID>) -> (id: UUID, side: ConnectorSide)? {
        let reach = 24 / editor.zoom
        for item in editor.board.items.reversed() where !ids.contains(item.id) && !item.isConnector {
            let local = boardPoint.rotated(by: -item.rotation, around: item.center)
            guard item.frame.insetBy(dx: -reach, dy: -reach).contains(local) else { continue }
            return (item.id, ConnectorGeometry.nearestSide(of: item, to: boardPoint))
        }
        return nil
    }
}
