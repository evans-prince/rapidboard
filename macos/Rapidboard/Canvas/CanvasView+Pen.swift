import AppKit

/// Drawing your own shapes with the pen, and editing the points of a shape's outline
/// (Format > Shapes and Lines > Make Editable), like Freeform's pen and Make Editable.
extension CanvasView {
    // MARK: - Coordinates on an outline

    /// A board point as a fraction of the item's frame, in the item's own (unrotated) space.
    func outlineFraction(_ bp: CGPoint, of item: BoardItem) -> CGPoint {
        let local = bp.rotated(by: -item.rotation, around: item.center)
        let w: CGFloat = max(item.frame.width, 0.001)
        let h: CGFloat = max(item.frame.height, 0.001)
        return CGPoint(x: (local.x - item.frame.minX) / w, y: (local.y - item.frame.minY) / h)
    }

    /// Where a fraction of the item's frame is on screen.
    func outlineViewPoint(_ f: CGPoint, of item: BoardItem) -> CGPoint {
        let local = CGPoint(x: item.frame.minX + f.x * item.frame.width, y: item.frame.minY + f.y * item.frame.height)
        return viewPoint(local.rotated(by: item.rotation, around: item.center))
    }

    // MARK: - Pen

    /// Mouse down with the pen: add a point, close the shape on its first point,
    /// or finish an open line with a double-click.
    func penMouseDown(at bp: CGPoint, viewPoint vp: CGPoint, clickCount: Int) {
        if penPoints.count >= 2, let first = penPoints.first, viewPoint(first.point).distance(to: vp) < 9 {
            finishPenShape(closed: penPoints.count >= 3)
            return
        }
        if clickCount >= 2 {
            if penPoints.count >= 2 { finishPenShape(closed: false) }
            return
        }
        penPoints.append(OutlinePoint(point: bp))
        dragMode = .penPoint(index: penPoints.count - 1)
        needsDisplay = true
    }

    /// Dragging after placing a point pulls out curve handles, mirrored on both sides.
    func penDragged(index: Int, to bp: CGPoint) {
        guard penPoints.indices.contains(index) else { return }
        let p = penPoints[index].point
        if p.distance(to: bp) * editor.zoom < 3 {
            penPoints[index].inHandle = nil
            penPoints[index].outHandle = nil
        } else {
            penPoints[index].outHandle = bp
            penPoints[index].inHandle = CGPoint(x: 2 * p.x - bp.x, y: 2 * p.y - bp.y)
        }
        needsDisplay = true
    }

    /// Turns the pen's points into a shape item. Closed shapes are filled; open ones are lines.
    func finishPenShape(closed: Bool) {
        let points = penPoints
        penPoints = []
        needsDisplay = true
        guard points.count >= 2 else { return }
        let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
        let raw = ShapeOutline(contours: [OutlineContour(points: points, closed: closed)])
        var box: CGRect = raw.path(in: unit).boundingBoxOfPath
        if box.width < 2 { box = box.insetBy(dx: (box.width - 2) / 2, dy: 0) }
        if box.height < 2 { box = box.insetBy(dx: 0, dy: (box.height - 2) / 2) }
        var item = BoardItem.shape(.rectangle, center: box.center)
        item.frame = box
        item.outline = raw.remapped(from: unit, to: box)
        if closed {
            InsertStyles.apply(to: &item)
        } else {
            item.fill = nil
            item.stroke = Palette.defaultLine
            item.strokeWidth = 3
        }
        editor.insert([item], actionName: closed ? "Draw Shape" : "Draw Line")
        editor.tool = .select
        refreshCursor()
    }

    /// Esc or Return with the pen: keep what was drawn as an open line, or drop a lone point.
    func endPen() {
        if penPoints.count >= 2 {
            finishPenShape(closed: false)
        } else {
            penPoints = []
            editor.tool = .select
            refreshCursor()
            needsDisplay = true
        }
    }

    /// The shape being drawn, the line to the pointer, and its points.
    func drawPenPreview(in ctx: CGContext) {
        guard editor.tool == .shapePen, !penPoints.isEmpty else { return }
        let accent = Self.selectionBlue.cgColor
        let preview = ShapeOutline(contours: [OutlineContour(points: penPoints, closed: false)])
        let boardPath = preview.path(in: CGRect(x: 0, y: 0, width: 1, height: 1))
        var toView = CGAffineTransform(translationX: editor.offset.x, y: editor.offset.y).scaledBy(x: editor.zoom, y: editor.zoom)
        let viewPath: CGPath = boardPath.copy(using: &toView) ?? boardPath
        ctx.saveGState()
        ctx.addPath(viewPath)
        ctx.setStrokeColor(accent)
        ctx.setLineWidth(2)
        ctx.strokePath()
        if let last = penPoints.last, let mouse = lastMouseViewPoint {
            ctx.setLineDash(phase: 0, lengths: [4, 4])
            ctx.setLineWidth(1)
            ctx.move(to: viewPoint(last.point))
            ctx.addLine(to: mouse)
            ctx.strokePath()
            ctx.setLineDash(phase: 0, lengths: [])
        }
        for (i, p) in penPoints.enumerated() {
            let v = viewPoint(p.point)
            let isFirst = i == 0 && penPoints.count >= 3
            drawPointSquare(at: v, selected: isFirst, in: ctx)
            if i == penPoints.count - 1, let out = p.outHandle, let inside = p.inHandle {
                drawCurveHandle(from: v, to: viewPoint(out), in: ctx)
                drawCurveHandle(from: v, to: viewPoint(inside), in: ctx)
            }
        }
        ctx.restoreGState()
    }

    // MARK: - Editing points

    func beginPointEditing(_ id: UUID) {
        endTextEditing()
        pointEditID = id
        selectedPoint = nil
        editor.selection = [id]
        needsDisplay = true
    }

    func endPointEditing() {
        guard pointEditID != nil else { return }
        pointEditID = nil
        selectedPoint = nil
        needsDisplay = true
    }

    /// Mouse down while editing points. Returns false when the click is away from the
    /// shape, which ends point editing.
    func pointEditMouseDown(at bp: CGPoint, viewPoint vp: CGPoint, event: NSEvent) -> Bool {
        guard let id = pointEditID, let item = editor.item(id), let outline = item.outline else {
            endPointEditing()
            return false
        }
        // Handles of the selected point.
        if let sel = selectedPoint, outline.contours.indices.contains(sel.contour),
           outline.contours[sel.contour].points.indices.contains(sel.index) {
            let p = outline.contours[sel.contour].points[sel.index]
            if let h = p.outHandle, outlineViewPoint(h, of: item).distance(to: vp) < 7 {
                editor.beginInteraction()
                dragMode = .editHandle(id: id, contour: sel.contour, index: sel.index, isOut: true)
                return true
            }
            if let h = p.inHandle, outlineViewPoint(h, of: item).distance(to: vp) < 7 {
                editor.beginInteraction()
                dragMode = .editHandle(id: id, contour: sel.contour, index: sel.index, isOut: false)
                return true
            }
        }
        // Points.
        for (c, contour) in outline.contours.enumerated() {
            for (i, p) in contour.points.enumerated() where outlineViewPoint(p.point, of: item).distance(to: vp) < 7 {
                selectedPoint = (c, i)
                if event.clickCount >= 2 {
                    toggleSmooth(contour: c, index: i, of: item)
                } else {
                    editor.beginInteraction()
                    dragMode = .editPoint(id: id, contour: c, index: i)
                }
                needsDisplay = true
                return true
            }
        }
        // A click on the outline adds a point there.
        if let hit = nearestSegment(to: vp, item: item, outline: outline) {
            insertPoint(contour: hit.contour, after: hit.index, t: hit.t, item: item)
            return true
        }
        // Anywhere else on the shape keeps editing.
        let local = bp.rotated(by: -item.rotation, around: item.center)
        if item.frame.insetBy(dx: -8 / editor.zoom, dy: -8 / editor.zoom).contains(local) {
            selectedPoint = nil
            needsDisplay = true
            return true
        }
        endPointEditing()
        return false
    }

    func pointDragged(id: UUID, contour c: Int, index i: Int, to bp: CGPoint) {
        guard let item = editor.item(id) else { return }
        let f = outlineFraction(bp, of: item)
        editor.liveUpdate { items in
            guard let k = items.firstIndex(where: { $0.id == id }), var outline = items[k].outline,
                  outline.contours.indices.contains(c), outline.contours[c].points.indices.contains(i) else { return }
            var p = outline.contours[c].points[i]
            let dx: CGFloat = f.x - p.point.x
            let dy: CGFloat = f.y - p.point.y
            p.point = f
            p.inHandle = p.inHandle.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
            p.outHandle = p.outHandle.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
            outline.contours[c].points[i] = p
            items[k].outline = outline
        }
    }

    /// Moves a curve handle. The opposite handle follows, mirrored, unless Option is held.
    func handleDragged(id: UUID, contour c: Int, index i: Int, isOut: Bool, to bp: CGPoint, independent: Bool) {
        guard let item = editor.item(id) else { return }
        let f = outlineFraction(bp, of: item)
        editor.liveUpdate { items in
            guard let k = items.firstIndex(where: { $0.id == id }), var outline = items[k].outline,
                  outline.contours.indices.contains(c), outline.contours[c].points.indices.contains(i) else { return }
            var p = outline.contours[c].points[i]
            let mirror = CGPoint(x: 2 * p.point.x - f.x, y: 2 * p.point.y - f.y)
            if isOut {
                p.outHandle = f
                if !independent && p.inHandle != nil { p.inHandle = mirror }
            } else {
                p.inHandle = f
                if !independent && p.outHandle != nil { p.outHandle = mirror }
            }
            outline.contours[c].points[i] = p
            items[k].outline = outline
        }
    }

    /// After a drag, fits the frame to the outline again without moving anything on screen.
    func finishPointDrag() {
        if let id = pointEditID {
            editor.liveUpdate { items in
                guard let k = items.firstIndex(where: { $0.id == id }) else { return }
                items[k] = BoardEditor.fittedToOutline(items[k])
            }
        }
        editor.endInteraction(actionName: "Edit Points")
    }

    /// Double-click a point: a corner becomes a smooth curve point, and a curve point a corner.
    private func toggleSmooth(contour c: Int, index i: Int, of item: BoardItem) {
        let id = item.id
        editor.modify("Change Point") { items in
            guard let k = items.firstIndex(where: { $0.id == id }), var outline = items[k].outline,
                  outline.contours.indices.contains(c), outline.contours[c].points.indices.contains(i) else { return }
            let pts = outline.contours[c].points
            var p = pts[i]
            if p.isSmooth {
                p.inHandle = nil
                p.outHandle = nil
            } else {
                let count = pts.count
                let closed = outline.contours[c].closed
                let prev: CGPoint = (i > 0 || closed) ? pts[(i - 1 + count) % count].point : p.point
                let next: CGPoint = (i < count - 1 || closed) ? pts[(i + 1) % count].point : p.point
                let dx: CGFloat = (next.x - prev.x) / 6
                let dy: CGFloat = (next.y - prev.y) / 6
                p.inHandle = CGPoint(x: p.point.x - dx, y: p.point.y - dy)
                p.outHandle = CGPoint(x: p.point.x + dx, y: p.point.y + dy)
            }
            outline.contours[c].points[i] = p
            items[k].outline = outline
            items[k] = BoardEditor.fittedToOutline(items[k])
        }
    }

    fileprivate struct SegmentHit {
        var contour: Int
        var index: Int
        var t: CGFloat
    }

    /// The segment of the outline nearest the pointer, if it's within a few points.
    fileprivate func nearestSegment(to vp: CGPoint, item: BoardItem, outline: ShapeOutline) -> SegmentHit? {
        var best: SegmentHit?
        var bestDistance: CGFloat = 6
        for (c, contour) in outline.contours.enumerated() {
            let pts = contour.points
            let count = contour.closed ? pts.count : pts.count - 1
            guard count > 0 else { continue }
            for i in 0..<count {
                let a = pts[i]
                let b = pts[(i + 1) % pts.count]
                let c1: CGPoint = a.outHandle ?? a.point
                let c2: CGPoint = b.inHandle ?? b.point
                for step in 1..<24 {
                    let t = CGFloat(step) / 24
                    let f = Bezier.point(a.point, c1, c2, b.point, t)
                    let d = outlineViewPoint(f, of: item).distance(to: vp)
                    if d < bestDistance {
                        bestDistance = d
                        best = SegmentHit(contour: c, index: i, t: t)
                    }
                }
            }
        }
        return best
    }

    /// Splits a segment at `t`, keeping its curve exactly.
    private func insertPoint(contour c: Int, after i: Int, t: CGFloat, item: BoardItem) {
        let id = item.id
        var newIndex = i + 1
        editor.modify("Add Point") { items in
            guard let k = items.firstIndex(where: { $0.id == id }), var outline = items[k].outline,
                  outline.contours.indices.contains(c) else { return }
            var pts = outline.contours[c].points
            guard pts.indices.contains(i) else { return }
            let j = (i + 1) % pts.count
            let a = pts[i]
            let b = pts[j]
            if a.outHandle == nil && b.inHandle == nil {
                pts.insert(OutlinePoint(point: Bezier.lerp(a.point, b.point, t)), at: i + 1)
            } else {
                let c1: CGPoint = a.outHandle ?? a.point
                let c2: CGPoint = b.inHandle ?? b.point
                let p01 = Bezier.lerp(a.point, c1, t)
                let p12 = Bezier.lerp(c1, c2, t)
                let p23 = Bezier.lerp(c2, b.point, t)
                let p012 = Bezier.lerp(p01, p12, t)
                let p123 = Bezier.lerp(p12, p23, t)
                let mid = Bezier.lerp(p012, p123, t)
                pts[i].outHandle = p01
                pts[j].inHandle = p23
                pts.insert(OutlinePoint(point: mid, inHandle: p012, outHandle: p123), at: i + 1)
            }
            outline.contours[c].points = pts
            items[k].outline = outline
        }
        newIndex = i + 1
        selectedPoint = (c, newIndex)
        needsDisplay = true
    }

    /// Delete while editing points removes the selected point. Returns false when no point is selected.
    func deleteSelectedPoint() -> Bool {
        guard let id = pointEditID, let sel = selectedPoint else { return false }
        var removeItem = false
        editor.modify("Delete Point") { items in
            guard let k = items.firstIndex(where: { $0.id == id }), var outline = items[k].outline,
                  outline.contours.indices.contains(sel.contour),
                  outline.contours[sel.contour].points.indices.contains(sel.index) else { return }
            outline.contours[sel.contour].points.remove(at: sel.index)
            let contour = outline.contours[sel.contour]
            let minimum = contour.closed ? 3 : 2
            if contour.points.count < minimum {
                outline.contours.remove(at: sel.contour)
            }
            if outline.contours.isEmpty {
                removeItem = true
                items.remove(at: k)
                return
            }
            items[k].outline = outline
            items[k] = BoardEditor.fittedToOutline(items[k])
        }
        selectedPoint = nil
        if removeItem { endPointEditing() }
        needsDisplay = true
        return true
    }

    /// The outline, its points and the selected point's handles, drawn over the shape.
    func drawPointEditing(in ctx: CGContext) {
        guard let id = pointEditID else { return }
        guard editor.selection == [id], let item = editor.item(id), let outline = item.outline else {
            pointEditID = nil
            selectedPoint = nil
            return
        }
        let accent = Self.selectionBlue.cgColor
        let path = ShapePaths.path(for: item)
        let c = item.frame.center
        var transform = CGAffineTransform(translationX: editor.offset.x, y: editor.offset.y)
            .scaledBy(x: editor.zoom, y: editor.zoom)
            .translatedBy(x: c.x, y: c.y)
            .rotated(by: item.rotation)
            .translatedBy(x: -c.x, y: -c.y)
        let viewPath: CGPath = path.copy(using: &transform) ?? path
        ctx.saveGState()
        ctx.addPath(viewPath)
        ctx.setStrokeColor(accent)
        ctx.setLineWidth(1)
        ctx.strokePath()
        for (ci, contour) in outline.contours.enumerated() {
            for (i, p) in contour.points.enumerated() {
                let v = outlineViewPoint(p.point, of: item)
                let isSelected = selectedPoint.map { $0.contour == ci && $0.index == i } ?? false
                if isSelected {
                    if let h = p.inHandle { drawCurveHandle(from: v, to: outlineViewPoint(h, of: item), in: ctx) }
                    if let h = p.outHandle { drawCurveHandle(from: v, to: outlineViewPoint(h, of: item), in: ctx) }
                }
                drawPointSquare(at: v, selected: isSelected, smooth: p.isSmooth, in: ctx)
            }
        }
        ctx.restoreGState()
    }

    private func drawPointSquare(at v: CGPoint, selected: Bool, smooth: Bool = false, in ctx: CGContext) {
        let size: CGFloat = 8
        let rect = CGRect(x: v.x - size / 2, y: v.y - size / 2, width: size, height: size)
        let shape: CGPath = smooth ? CGPath(ellipseIn: rect, transform: nil) : CGPath(rect: rect, transform: nil)
        ctx.addPath(shape)
        ctx.setFillColor(selected ? Self.selectionBlue.cgColor : NSColor.white.cgColor)
        ctx.fillPath()
        ctx.addPath(shape)
        ctx.setStrokeColor(Self.selectionBlue.cgColor)
        ctx.setLineWidth(1.5)
        ctx.strokePath()
    }

    private func drawCurveHandle(from a: CGPoint, to b: CGPoint, in ctx: CGContext) {
        ctx.setStrokeColor(Self.selectionBlue.withAlpha(0.8).cgColor)
        ctx.setLineWidth(1)
        ctx.move(to: a)
        ctx.addLine(to: b)
        ctx.strokePath()
        let r: CGFloat = 3.5
        let dot = CGRect(x: b.x - r, y: b.y - r, width: r * 2, height: r * 2)
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fillEllipse(in: dot)
        ctx.setStrokeColor(Self.selectionBlue.cgColor)
        ctx.strokeEllipse(in: dot)
    }
}

extension BoardEditor {
    /// The item with its frame fitted tightly around its outline. On screen nothing moves,
    /// even when the item is rotated.
    static func fittedToOutline(_ item: BoardItem) -> BoardItem {
        guard let outline = item.outline else { return item }
        let rect = item.frame
        var box: CGRect = outline.path(in: rect).boundingBoxOfPath
        guard !box.isNull, !box.isInfinite else { return item }
        if box.width < 2 { box = box.insetBy(dx: (box.width - 2) / 2, dy: 0) }
        if box.height < 2 { box = box.insetBy(dx: 0, dy: (box.height - 2) / 2) }
        var result = item
        result.outline = outline.remapped(from: rect, to: box)
        let c = rect.center
        let shift = CGPoint(x: box.midX - c.x, y: box.midY - c.y).rotated(by: item.rotation, around: .zero)
        result.frame = CGRect(center: CGPoint(x: c.x + shift.x, y: c.y + shift.y), size: box.size)
        return result
    }

    var canMakeEditable: Bool {
        selectedItems.count == 1 && selectedItems[0].kind == .shape && !selectedItems[0].locked
    }

    /// Format > Shapes and Lines > Make Editable (or Edit Points for a shape that already is):
    /// shows the outline's points so you can drag them.
    func makeEditable() {
        guard canMakeEditable, let item = selectedItems.first else { NSSound.beep(); return }
        if item.outline == nil {
            let path = ShapePaths.path(for: item)
            let outline = ShapeOutline.from(path, relativeTo: item.frame)
            guard !outline.contours.isEmpty else { NSSound.beep(); return }
            let id = item.id
            modify("Make Editable") { items in
                guard let k = items.firstIndex(where: { $0.id == id }) else { return }
                items[k].outline = outline
                items[k].cornerRadius = nil
                items[k].tail = nil
                items[k].points = nil
                items[k] = Self.fittedToOutline(items[k])
            }
        }
        canvas?.beginPointEditing(item.id)
    }
}
