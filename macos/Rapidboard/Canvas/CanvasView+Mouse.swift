import AppKit

extension CanvasView {
    // MARK: - Mouse down

    override func mouseDown(with event: NSEvent) {
        let vp = location(of: event)
        lastMouseViewPoint = vp
        if editingItemID != nil {
            endTextEditing()
        }
        window?.makeFirstResponder(self)
        let bp = boardPoint(vp)

        if spaceHeld || editor.tool == .hand {
            dragMode = .pan(last: vp)
            refreshCursor()
            return
        }

        if editor.tool != .shapePen && !penPoints.isEmpty {
            penPoints = []
        }
        if pointEditID != nil && editor.tool == .select {
            if pointEditMouseDown(at: bp, viewPoint: vp, event: event) { return }
        }
        if spinModelID != nil && editor.tool == .select {
            if spinMouseDown(at: bp) { return }
        }

        switch editor.tool {
        case .pen, .highlighter:
            editor.clearSelection()
            dragMode = .ink(points: [bp])
            needsDisplay = true
            return
        case .eraser:
            editor.beginInteraction()
            dragMode = .erase
            erase(at: bp)
            return
        case .lasso:
            editor.clearSelection()
            dragMode = .lasso(points: [bp])
            needsDisplay = true
            return
        case .line, .arrow:
            let source = attachmentTarget(at: bp, excluding: [])
            startNewConnector(at: bp, from: source, style: .straight,
                              endHead: editor.tool == .arrow ? .arrow : .none)
            return
        case .shapePen:
            editor.clearSelection()
            penMouseDown(at: bp, viewPoint: vp, clickCount: event.clickCount)
            return
        case .select, .hand:
            break
        }

        if event.clickCount >= 2 {
            if let id = itemID(atBoardPoint: bp) {
                handleDoubleClick(on: id, at: bp)
            } else {
                // Double-click on an empty spot to start typing there.
                editor.addText(at: bp)
            }
            return
        }

        if lockButtonItem(atViewPoint: vp) != nil {
            editor.toggleLock()
            return
        }

        if let handle = handle(atViewPoint: vp) {
            // Like Freeform: Command-drag a corner handle to rotate.
            if case .resize(let hx, let hy) = handle, hx != 0, hy != 0,
               event.modifierFlags.contains(.command), selectionFrame()?.itemID != nil {
                startHandleDrag(.rotate, at: bp)
            } else {
                startHandleDrag(handle, at: bp)
            }
            return
        }

        if let dot = connectionPoint(atViewPoint: vp) {
            startNewConnector(at: bp, from: dot, style: .straight, endHead: .arrow)
            return
        }

        let extend = event.modifierFlags.contains(.shift) || event.modifierFlags.contains(.command)
        if let id = itemID(atBoardPoint: bp), let clickedItem = editor.item(id) {
            if event.modifierFlags.contains(.command), !event.modifierFlags.contains(.shift),
               openLinkInText(of: clickedItem, at: bp) {
                return
            }
            if event.modifierFlags.contains(.option), !extend, clickedItem.isConnector,
               startBranch(from: clickedItem, at: bp) {
                return
            }
            let ids = editor.expandGroups([id])
            if extend {
                if editor.selection.contains(id) {
                    editor.selection.subtract(ids)
                } else {
                    editor.selection.formUnion(ids)
                }
                return
            }
            if !editor.selection.contains(id) {
                editor.selection = ids
            }
            startMove(at: bp, clicked: id, duplicate: event.modifierFlags.contains(.option))
        } else {
            if !extend { editor.clearSelection() }
            dragMode = .marquee(start: bp, current: bp, base: extend ? editor.selection : [])
        }
    }

    private func handleDoubleClick(on id: UUID, at point: CGPoint) {
        guard let item = editor.item(id) else { return }
        editor.selection = [id]
        if let link = item.link, !NSEvent.modifierFlags.contains(.option), let url = URL(string: link) {
            // Links open in the browser. Option-double-click edits the card instead.
            NSWorkspace.shared.open(url)
        } else if item.kind == .file {
            switch AttachmentKind.of(item) {
            case .video, .audio:
                if NSEvent.modifierFlags.contains(.option) { openAttachment(item) } else { playMedia(item) }
            case .model:
                if NSEvent.modifierFlags.contains(.option) { openAttachment(item) } else { beginSpinning(id) }
            case .other:
                openAttachment(item)
            }
        } else if item.kind == .table && !item.locked {
            let local = point.rotated(by: -item.rotation, around: item.center)
            beginTextEditing(id, cell: TableLayout.cell(at: local, in: item) ?? (0, 0))
        } else if (item.hasText || item.isConnector) && !item.locked {
            // Double-clicking a line adds or edits its label.
            beginTextEditing(id)
        } else if item.kind == .pdf {
            openInPreview(item)
        } else if item.kind == .image && !item.locked {
            // Double-click a picture to crop it, as in Freeform.
            editor.cropItemID = item.id
        }
    }

    private func openAttachment(_ item: BoardItem) {
        guard let data = item.pdfData else { return }
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("RapidboardFiles", isDirectory: true)
            .appendingPathComponent(item.id.uuidString, isDirectory: true)
        let url = folder.appendingPathComponent(item.fileName ?? "File")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            NSWorkspace.shared.open(url)
        } catch {
            NSSound.beep()
        }
    }

    private func openInPreview(_ item: BoardItem) {
        guard let data = item.pdfData else { return }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("Rapidboard-\(item.id.uuidString.prefix(8)).pdf")
        do {
            try data.write(to: url, options: .atomic)
            NSWorkspace.shared.open(url)
        } catch {
            NSSound.beep()
        }
    }

    private func startMove(at bp: CGPoint, clicked: UUID, duplicate: Bool) {
        editor.beginInteraction()
        dragActionName = "Move"
        if duplicate {
            let copies = BoardEditor.cloned(editor.selectedItems, offsetBy: .zero, lookup: editor.lookup)
            editor.liveUpdate { $0.append(contentsOf: copies) }
            editor.selection = Set(copies.map(\.id))
            dragActionName = "Duplicate"
        }
        var frames: [UUID: CGRect] = [:]
        var ends: [UUID: ConnectorData] = [:]
        for item in editor.selectedItems where !item.locked {
            if let data = item.connector {
                ends[item.id] = data
            } else {
                frames[item.id] = item.frame
            }
        }
        dragMode = .move(start: bp, frames: frames, freeEnds: ends, clicked: clicked, moved: false)
    }

    private func startHandleDrag(_ handle: CanvasHandle, at bp: CGPoint) {
        switch handle {
        case .rotate:
            dragCursor = Self.rotateCursor
            dragCursor?.set()
            if let frame = selectionFrame(), frame.itemID == nil {
                startGroupRotation(frame: frame, at: bp)
                return
            }
            guard let frame = selectionFrame(), let id = frame.itemID, let item = editor.item(id) else { return }
            editor.beginInteraction()
            let c = item.center
            dragMode = .rotate(id: id, startAngle: atan2(bp.y - c.y, bp.x - c.x), startRotation: item.rotation)
            dragActionName = "Rotate"
        case .resize(let hx, let hy):
            guard let frame = selectionFrame() else { return }
            dragCursor = Self.resizeCursor(handle: (hx, hy), rotation: frame.rotation)
            dragCursor?.set()
            editor.beginInteraction()
            var frames: [UUID: CGRect] = [:]
            var ends: [UUID: ConnectorData] = [:]
            for item in editor.selectedItems where !item.locked {
                if let data = item.connector {
                    ends[item.id] = data
                } else {
                    frames[item.id] = item.frame
                }
            }
            dragMode = .resize(handle: (hx, hy), frames: frames, bounds: frame.rect, freeEnds: ends, singleID: frame.itemID)
            dragActionName = "Resize"
        case .connectorStart, .connectorEnd:
            guard let connector = singleSelectedConnector else { return }
            editor.beginInteraction()
            dragMode = .connectorEnd(id: connector.id, isStart: handle == .connectorStart, isNew: false)
            dragActionName = "Move Line"
        case .connectorBend:
            guard let connector = singleSelectedConnector else { return }
            editor.beginInteraction()
            dragMode = .bend(id: connector.id)
            dragActionName = "Bend Line"
        case .shapeAdjust:
            guard let frame = selectionFrame(), let id = frame.itemID else { return }
            editor.beginInteraction()
            dragMode = .adjust(id: id)
            dragActionName = "Change Shape"
        }
    }

    private func startNewConnector(at bp: CGPoint, from source: (id: UUID, side: ConnectorSide)?,
                                   style: ConnectorStyle, endHead: ArrowHead) {
        editor.beginInteraction()
        var start = ConnectorEnd.free(bp)
        if let source, let item = editor.item(source.id) {
            start = ConnectorEnd(itemID: source.id, side: source.side,
                                 point: ConnectorGeometry.anchorPoint(of: item, side: source.side))
        }
        let connector = BoardItem.connector(from: start, to: .free(bp), style: style, endHead: endHead)
        editor.liveUpdate { $0.append(connector) }
        editor.selection = [connector.id]
        dragMode = .connectorEnd(id: connector.id, isStart: false, isNew: true)
        if source != nil && editor.tool == .select {
            dragActionName = "Add Connection"
        } else {
            dragActionName = endHead == .none ? "Add Line" : "Add Arrow"
        }
    }

    // MARK: - Dragging

    override func mouseDragged(with event: NSEvent) {
        let vp = location(of: event)
        lastMouseViewPoint = vp
        let bp = boardPoint(vp)

        switch dragMode {
        case .none:
            break

        case .pan(let last):
            editor.pan(by: vp - last)
            dragMode = .pan(last: vp)

        case .ink(var points):
            if let previous = points.last, previous.distance(to: bp) * editor.zoom < 1 { return }
            points.append(bp)
            dragMode = .ink(points: points)
            needsDisplay = true

        case .erase:
            erase(at: bp)

        case .lasso(var points):
            if let previous = points.last, previous.distance(to: bp) * editor.zoom < 2 { return }
            points.append(bp)
            dragMode = .lasso(points: points)
            needsDisplay = true

        case .marquee(let start, _, let base):
            dragMode = .marquee(start: start, current: bp, base: base)
            let hits = editor.expandGroups(itemIDs(in: CGRect.spanning(start, bp)))
            let newSelection = base.union(hits)
            if newSelection != editor.selection { editor.selection = newSelection }
            needsDisplay = true

        case .move(let start, let frames, let ends, let clicked, let moved):
            var delta = bp - start
            if !moved && delta.length * editor.zoom < 3 { return }
            if event.modifierFlags.contains(.shift) {
                if abs(delta.x) > abs(delta.y) { delta.y = 0 } else { delta.x = 0 }
            }
            let rotations = Dictionary(uniqueKeysWithValues: editor.board.items.map { ($0.id, $0.rotation) })
            let movedBounds = frames.map { id, frame in
                frame.offsetBy(dx: delta.x, dy: delta.y).rotatedBounds(rotations[id] ?? 0)
            }.unionRect
            if let movedBounds, !event.modifierFlags.contains(.command) {
                let snap = smartSnapMove(movedBounds, excluding: Set(frames.keys))
                delta = delta + snap.delta
                guides = snap.guides
                feelSnap(snap.signature)
                dragHUD = Self.positionText(movedBounds.offsetBy(dx: snap.delta.x, dy: snap.delta.y))
            } else {
                guides = []
                dragHUD = movedBounds.map { Self.positionText($0) }
            }
            let d = delta
            editor.liveUpdate { items in
                for i in items.indices {
                    let id = items[i].id
                    if let frame = frames[id] {
                        items[i].frame = frame.offsetBy(dx: d.x, dy: d.y)
                    } else if var data = ends[id] {
                        if !data.start.isAttached { data.start.point = data.start.point + d }
                        if !data.end.isAttached { data.end.point = data.end.point + d }
                        items[i].connector = data
                    }
                }
            }
            dragMode = .move(start: start, frames: frames, freeEnds: ends, clicked: clicked, moved: true)

        case .resize(let handle, let frames, let bounds, let ends, let singleID):
            resizeSelection(handle: handle, frames: frames, bounds: bounds, ends: ends, singleID: singleID,
                            to: bp, shift: event.modifierFlags.contains(.shift))

        case .rotate(let id, let startAngle, let startRotation):
            guard let item = editor.item(id) else { break }
            let c = item.center
            var rotation = startRotation + atan2(bp.y - c.y, bp.x - c.x) - startAngle
            if event.modifierFlags.contains(.shift) {
                // Shift turns in 45 degree steps, as in Freeform.
                let step = CGFloat.pi / 4
                rotation = (rotation / step).rounded() * step
            } else {
                let quarter = CGFloat.pi / 2
                let nearest = (rotation / quarter).rounded() * quarter
                if abs(rotation - nearest) < 0.06 { rotation = nearest }
            }
            rotation = atan2(sin(rotation), cos(rotation))
            if abs(rotation) < 0.000_1 { rotation = 0 }
            let r = rotation
            dragHUD = Self.angleText(r)
            editor.liveUpdate { items in
                if let i = items.firstIndex(where: { $0.id == id }) { items[i].rotation = r }
            }

        case .adjust(let id):
            guard let item = editor.item(id) else { break }
            let f = item.frame
            let local = bp.rotated(by: -item.rotation, around: f.center)
            let kind = item.shape ?? .rectangle
            editor.liveUpdate { items in
                guard let i = items.firstIndex(where: { $0.id == id }) else { return }
                if kind == .roundedRectangle {
                    let half: CGFloat = max(1, min(f.width, f.height) / 2)
                    let radius: CGFloat = max(0, min(half, local.x - f.minX))
                    items[i].cornerRadius = radius / half
                } else if kind == .speechBubble {
                    let tx: CGFloat = (local.x - f.minX) / max(1, f.width)
                    let ty: CGFloat = (local.y - f.minY) / max(1, f.height)
                    items[i].tail = CGPoint(x: max(-2, min(3, tx)), y: max(-2, min(3, ty)))
                }
            }

        case .bend(let id):
            let lookup = editor.lookup
            guard let item = lookup[id], let data = item.connector else { break }
            let ends = ConnectorGeometry.endpoints(of: data, items: lookup, lineWidth: item.strokeWidth)
            let mid: CGPoint = (ends.start + ends.end) * 0.5
            let offset: CGPoint = bp - mid
            editor.liveUpdate { items in
                guard let i = items.firstIndex(where: { $0.id == id }), var current = items[i].connector else { return }
                current.style = .curved
                current.bend = offset
                items[i].connector = current
            }

        case .penPoint(let index):
            penDragged(index: index, to: bp)

        case .editPoint(let id, let contour, let index):
            pointDragged(id: id, contour: contour, index: index, to: bp)

        case .editHandle(let id, let contour, let index, let isOut):
            handleDragged(id: id, contour: contour, index: index, isOut: isOut, to: bp,
                          independent: event.modifierFlags.contains(.option))

        case .spinModel(let id, let start, let startAngles):
            spinDragged(id: id, start: start, startAngles: startAngles, to: vp)

        case .rotateGroup(let center, let startAngle, let frames, let rotations, let ends):
            var turn: CGFloat = atan2(bp.y - center.y, bp.x - center.x) - startAngle
            if event.modifierFlags.contains(.shift) {
                let step = CGFloat.pi / 4
                turn = (turn / step).rounded() * step
            }
            dragHUD = Self.angleText(turn)
            rotateGroup(by: turn, around: center, frames: frames, rotations: rotations, ends: ends)

        case .connectorEnd(let id, let isStart, _):
            guard let item = editor.item(id), let data = item.connector else { break }
            let other = isStart ? data.end : data.start
            var excluded: Set<UUID> = [id]
            if let otherID = other.itemID { excluded.insert(otherID) }
            let target = attachmentTarget(at: bp, excluding: excluded)
            connectionTarget = target
            let end: ConnectorEnd = target.map { ConnectorEnd(itemID: $0.id, side: $0.side, point: bp) } ?? .free(bp)
            editor.liveUpdate { items in
                guard let i = items.firstIndex(where: { $0.id == id }), var current = items[i].connector else { return }
                if isStart { current.start = end } else { current.end = end }
                items[i].connector = current
            }
        }
    }

    /// New frame for one item when a resize handle is dragged to `point`,
    /// keeping the opposite side fixed even when the item is rotated.
    func resizedFrame(_ frame: CGRect, rotation: CGFloat, handle: (Int, Int), to point: CGPoint,
                      keepAspect: Bool, minSize: CGFloat = 12) -> CGRect {
        let c = frame.center
        let hx = CGFloat(handle.0), hy = CGFloat(handle.1)
        let local = point.rotated(by: -rotation, around: c) - c
        var w = frame.width, h = frame.height
        if hx != 0 { w = max(minSize, hx * local.x + frame.width / 2) }
        if hy != 0 { h = max(minSize, hy * local.y + frame.height / 2) }
        if keepAspect && frame.width > 0 && frame.height > 0 {
            let ratio = frame.width / frame.height
            if hx != 0 && hy != 0 {
                let s = max(w / frame.width, h / frame.height)
                w = frame.width * s
                h = frame.height * s
            } else if hx != 0 {
                h = w / ratio
            } else {
                w = h * ratio
            }
        }
        let cx = hx != 0 ? hx * (w - frame.width) / 2 : 0
        let cy = hy != 0 ? hy * (h - frame.height) / 2 : 0
        let newCenter = c + CGPoint(x: cx, y: cy).rotated(by: rotation, around: .zero)
        return CGRect(center: newCenter, size: CGSize(width: w, height: h))
    }

    private func resizeSelection(handle: (Int, Int), frames: [UUID: CGRect], bounds: CGRect,
                                 ends: [UUID: ConnectorData], singleID: UUID?, to point: CGPoint, shift: Bool) {
        let isCorner = handle.0 != 0 && handle.1 != 0
        if let id = singleID, let original = frames[id], let item = editor.item(id) {
            let keepAspect: Bool = item.keepsAspectRatio || (shift && isCorner)
            var newFrame = resizedFrame(original, rotation: item.rotation, handle: handle, to: point,
                                        keepAspect: keepAspect)
            if item.rotation == 0 && !NSEvent.modifierFlags.contains(.command) {
                let snap = smartSnapResize(newFrame, handle: handle, excluding: id, keepAspect: keepAspect)
                newFrame = snap.frame
                guides = snap.guides
                feelSnap(snap.signature)
            } else {
                guides = []
            }
            dragHUD = Self.sizeText(newFrame)
            editor.liveUpdate { items in
                guard let i = items.firstIndex(where: { $0.id == id }) else { return }
                items[i].frame = newFrame
                if items[i].autoHeight {
                    items[i].frame.size.height = TextLayout.fittedTextBoxHeight(for: items[i])
                }
            }
            return
        }

        let newBounds = resizedFrame(bounds, rotation: 0, handle: handle, to: point,
                                     keepAspect: shift && isCorner, minSize: 20)
        dragHUD = Self.sizeText(newBounds)
        let sx = newBounds.width / max(bounds.width, 0.001)
        let sy = newBounds.height / max(bounds.height, 0.001)
        func map(_ p: CGPoint) -> CGPoint {
            CGPoint(x: newBounds.minX + (p.x - bounds.minX) * sx, y: newBounds.minY + (p.y - bounds.minY) * sy)
        }
        editor.liveUpdate { items in
            for i in items.indices {
                let id = items[i].id
                if let frame = frames[id] {
                    var size = CGSize(width: frame.width * sx, height: frame.height * sy)
                    if items[i].keepsAspectRatio {
                        let s = min(sx, sy)
                        size = CGSize(width: frame.width * s, height: frame.height * s)
                    }
                    size.width = max(4, size.width)
                    size.height = max(4, size.height)
                    items[i].frame = CGRect(center: map(frame.center), size: size)
                    if items[i].autoHeight {
                        items[i].frame.size.height = TextLayout.fittedTextBoxHeight(for: items[i])
                    }
                } else if var data = ends[id] {
                    if !data.start.isAttached { data.start.point = map(data.start.point) }
                    if !data.end.isAttached { data.end.point = map(data.end.point) }
                    items[i].connector = data
                }
            }
        }
    }

    // MARK: - Mouse up

    override func mouseUp(with event: NSEvent) {
        switch dragMode {
        case .none, .pan, .marquee:
            break

        case .ink(let points):
            finishInk(points)

        case .lasso(let points):
            finishLasso(points)

        case .erase:
            editor.endInteraction(actionName: "Erase")

        case .penPoint:
            break

        case .editPoint, .editHandle:
            finishPointDrag()

        case .spinModel:
            editor.endInteraction(actionName: "Turn 3D Model")

        case .rotateGroup:
            editor.endInteraction(actionName: "Rotate")

        case .move(_, _, _, let clicked, let moved):
            if moved {
                editor.endInteraction(actionName: dragActionName)
            } else if dragActionName == "Duplicate" {
                // Option-click without a drag: drop the copies again.
                editor.cancelInteraction()
                editor.selection = editor.expandGroups([clicked])
            } else {
                editor.endInteraction(actionName: "Move")
                let ids = editor.expandGroups([clicked])
                if editor.selection != ids { editor.selection = ids }
            }

        case .resize:
            editor.endInteraction(actionName: "Resize")

        case .rotate:
            editor.endInteraction(actionName: "Rotate")

        case .adjust:
            editor.endInteraction(actionName: "Change Shape")

        case .bend(let id):
            // Dropping the handle back on the middle makes the line straight again.
            if let item = editor.item(id), let bend = item.connector?.bend,
               hypot(bend.x, bend.y) * editor.zoom < 6 {
                editor.liveUpdate { items in
                    guard let i = items.firstIndex(where: { $0.id == id }) else { return }
                    items[i].connector?.bend = nil
                    items[i].connector?.style = .straight
                }
            }
            editor.endInteraction(actionName: "Bend Line")

        case .connectorEnd(let id, _, let isNew):
            let lookup = editor.lookup
            if isNew, let item = lookup[id], let route = ConnectorGeometry.route(for: item, items: lookup),
               route.start.distance(to: route.end) * editor.zoom < 8 {
                // Too short to be a line; treat it as a click.
                editor.cancelInteraction()
                editor.clearSelection()
            } else if isNew, let item = lookup[id], let data = item.connector,
                      data.start.isAttached, !data.end.isAttached, editor.tool == .select {
                // Dropped on empty board: offer to create something connected at the end.
                dragMode = .none
                connectionTarget = nil
                needsDisplay = true
                let newID = offerItemAtLineEnd(connector: item, at: location(of: event))
                editor.endInteraction(actionName: dragActionName)
                if let newID, let newItem = editor.item(newID), newItem.hasText || newItem.kind == .table {
                    beginTextEditing(newID)
                }
            } else {
                editor.endInteraction(actionName: dragActionName)
            }
            if isNew && editor.tool != .select {
                editor.tool = .select
            }
        }
        dragMode = .none
        guides = []
        dragHUD = nil
        dragCursor = nil
        lastSnapSignature = ""
        connectionTarget = nil
        dragActionName = ""
        refreshCursor()
        needsDisplay = true
    }

    /// Shows a menu at the end of a new line so you can add an item there, already connected.
    /// Returns the new item's id, or nil if you keep just the line.
    private func offerItemAtLineEnd(connector: BoardItem, at viewPoint: CGPoint) -> UUID? {
        guard let data = connector.connector, let sourceID = data.start.itemID, let source = editor.item(sourceID) else {
            return nil
        }
        var choice: BoardItem?
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, symbol: String, _ make: @escaping () -> BoardItem) {
            let menuItem = ActionMenuItem(title) { choice = make() }
            menuItem.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            menu.addItem(menuItem)
        }
        let same = ActionMenuItem("Same as “\(Self.kindName(source))”") { choice = Self.styledCopy(of: source) }
        same.image = Self.thumbnail(of: source, lookup: editor.lookup)
            ?? NSImage(systemSymbolName: "plus.square.on.square", accessibilityDescription: nil)
        menu.addItem(same)
        menu.addItem(.separator())
        add("Sticky Note", symbol: "note") { BoardItem.sticky(center: .zero, color: source.kind == .sticky ? (source.fill ?? self.editor.defaultStickyColor) : self.editor.defaultStickyColor) }
        add("Text", symbol: "character.textbox") { BoardItem.textBox(center: .zero) }
        add("Card", symbol: "doc.text") { BoardItem.card(center: .zero) }
        for kind in ShapeKind.allCases {
            add(kind.title, symbol: kind.symbolName) { BoardItem.shape(kind, center: .zero) }
        }
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem("Just the Line") {})
        menu.popUp(positioning: nil, at: viewPoint, in: self)

        guard var item = choice else { return nil }
        let end = boardPoint(viewPoint)
        let direction = end - ConnectorGeometry.resolve(data.start, items: editor.lookup).point
        let side: ConnectorSide
        if abs(direction.x) >= abs(direction.y) {
            side = direction.x >= 0 ? .left : .right
        } else {
            side = direction.y >= 0 ? .top : .bottom
        }
        if item.autoHeight {
            item.frame.size.height = TextLayout.fittedTextBoxHeight(for: item)
        }
        let half = CGPoint(x: item.frame.width / 2, y: item.frame.height / 2)
        let center = CGPoint(x: end.x - side.outward.x * half.x, y: end.y - side.outward.y * half.y)
        item.frame = CGRect(center: center, size: item.frame.size)
        let newItem = item
        editor.liveUpdate { items in
            items.append(newItem)
            if let i = items.firstIndex(where: { $0.id == connector.id }), var line = items[i].connector {
                line.end = ConnectorEnd(itemID: newItem.id, side: side, point: end)
                items[i].connector = line
            }
        }
        editor.selection = [newItem.id]
        return newItem.id
    }

    /// The name the line-end menu shows for the item a line starts from.
    private static func kindName(_ item: BoardItem) -> String {
        switch item.kind {
        case .sticky: return "Sticky Note"
        case .text: return "Text"
        case .card: return item.link != nil ? "Link" : "Card"
        case .shape:
            if let library = item.libraryShape {
                if library.name.hasPrefix("custom-") { return "Custom Shape" }
                return library.name.replacingOccurrences(of: "-", with: " ").capitalized
            }
            if item.outline != nil { return "Custom Shape" }
            return (item.shape ?? .rectangle).title
        case .image: return "Picture"
        case .table: return "Table"
        case .drawing: return "Drawing"
        case .pdf: return "PDF"
        case .file: return item.fileName ?? "File"
        case .connector: return "Line"
        }
    }

    /// A small picture of the item for the menu, drawn the same way as on the board.
    private static func thumbnail(of item: BoardItem, lookup: [UUID: BoardItem]) -> NSImage? {
        let side: CGFloat = 18
        let frame = item.frame
        guard frame.width > 0, frame.height > 0 else { return nil }
        var flat = item
        flat.rotation = 0
        flat.shadow = false
        let image = NSImage(size: NSSize(width: side, height: side), flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let scale = side / max(frame.width, frame.height)
            ctx.translateBy(x: (side - frame.width * scale) / 2, y: (side - frame.height * scale) / 2)
            ctx.scaleBy(x: scale, y: scale)
            ctx.translateBy(x: -frame.minX, y: -frame.minY)
            BoardRenderer.draw(flat, lookup: lookup, in: ctx, hideText: true)
            return true
        }
        return image
    }

    /// An empty copy of `source`, with the same shape, picture, size and style,
    /// for building diagrams quickly. Lines can't be copied this way, so a line
    /// gives a rectangle.
    private static func styledCopy(of source: BoardItem) -> BoardItem {
        guard !source.isConnector else { return BoardItem.shape(.rectangle, center: .zero) }
        var copy = source
        copy.id = UUID()
        copy.groupID = nil
        copy.locked = false
        copy.rotation = 0
        if copy.hasText { copy.text = "" }
        if var table = copy.table {
            table.cells = table.cells.map { $0.map { _ in "" } }
            copy.table = table
        }
        return copy
    }

    private func finishInk(_ points: [CGPoint]) {
        guard !points.isEmpty, let raw = CGRect.bounding(points) else { return }
        let brush = editor.activeBrush
        let isHighlighter = brush == .highlighter
        let width = editor.inkWidth
        let pad = width / 2 + 2
        let frame = raw.insetBy(dx: -pad, dy: -pad)
        let stroke = InkStroke(points: points.map { $0 - frame.origin },
                               color: editor.inkColor,
                               width: width, isHighlighter: isHighlighter,
                               brush: brush)
        var item = BoardItem(kind: .drawing, frame: frame)
        item.drawing = DrawingData(baseSize: frame.size, strokes: [stroke])
        editor.insert([item], actionName: isHighlighter ? "Highlight" : "Draw", select: false)
    }

    /// Selects the items whose middle is inside the loop drawn with the lasso.
    private func finishLasso(_ points: [CGPoint]) {
        guard points.count > 2 else { return }
        let loop = CGMutablePath()
        loop.addLines(between: points)
        loop.closeSubpath()
        let lookup = editor.lookup
        var picked = Set<UUID>()
        for item in editor.board.items where !item.locked {
            let center = BoardRenderer.visualBounds(of: item, items: lookup).center
            if loop.contains(center) { picked.insert(item.id) }
        }
        editor.tool = .select
        editor.selection = editor.expandGroups(picked)
    }

    private func erase(at point: CGPoint) {
        let lookup = editor.lookup
        let hits = Set(editor.board.items.filter {
            $0.kind == .drawing && !$0.locked && hitTest($0, at: point, lookup: lookup)
        }.map(\.id))
        guard !hits.isEmpty else { return }
        editor.liveUpdate { $0.removeAll { hits.contains($0.id) } }
    }

    // MARK: - Hover

    override func mouseMoved(with event: NSEvent) {
        let vp = location(of: event)
        lastMouseViewPoint = vp
        if editor.tool == .shapePen && !penPoints.isEmpty {
            needsDisplay = true
        }
        guard editor.tool == .select, case .none = dragMode else {
            if hoverItemID != nil {
                hoverItemID = nil
                needsDisplay = true
            }
            return
        }
        let bp = boardPoint(vp)
        updateHoverCursor(at: vp)
        var newHover = itemID(atBoardPoint: bp)
        if newHover == nil, let current = hoverItemID, let item = editor.item(current), !item.isConnector {
            // Keep the item hovered while the pointer heads for one of its connection dots.
            let reach = (Self.connectionDotOutset + 12) / editor.zoom
            let local = bp.rotated(by: -item.rotation, around: item.center)
            if item.frame.insetBy(dx: -reach, dy: -reach).contains(local) {
                newHover = current
            }
        }
        if newHover != hoverItemID {
            hoverItemID = newHover
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        if hoverItemID != nil {
            hoverItemID = nil
            needsDisplay = true
        }
    }

    // MARK: - Middle button pans

    override func otherMouseDown(with event: NSEvent) {
        dragMode = .pan(last: location(of: event))
        refreshCursor()
    }

    override func otherMouseDragged(with event: NSEvent) {
        if case .pan(let last) = dragMode {
            let vp = location(of: event)
            editor.pan(by: vp - last)
            dragMode = .pan(last: vp)
        }
    }

    override func otherMouseUp(with event: NSEvent) {
        dragMode = .none
        refreshCursor()
    }

    // MARK: - Scrolling and zooming

    override func scrollWheel(with event: NSEvent) {
        let flags = event.modifierFlags
        if flags.contains(.command) || flags.contains(.control) {
            let sensitivity: CGFloat = event.hasPreciseScrollingDeltas ? 0.01 : 0.1
            let factor = exp(event.scrollingDeltaY * sensitivity)
            editor.setZoom(editor.zoom * factor, anchor: location(of: event))
            return
        }
        var dx = event.scrollingDeltaX
        var dy = event.scrollingDeltaY
        if !event.hasPreciseScrollingDeltas {
            dx *= 10
            dy *= 10
            if flags.contains(.shift) && dx == 0 {
                dx = dy
                dy = 0
            }
        }
        editor.pan(by: CGPoint(x: dx, y: dy))
    }

    override func magnify(with event: NSEvent) {
        editor.setZoom(editor.zoom * (1 + event.magnification), anchor: location(of: event))
    }

    override func smartMagnify(with event: NSEvent) {
        if abs(editor.zoom - 1) < 0.01 {
            editor.zoomToFit()
        } else {
            editor.setZoom(1, anchor: location(of: event))
        }
    }
}
