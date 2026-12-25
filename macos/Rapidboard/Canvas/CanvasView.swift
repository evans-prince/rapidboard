import AppKit
import Combine
import SwiftUI

/// A snapping guide drawn while moving or resizing items, in board coordinates.
struct Guide {
    var isVertical: Bool
    var position: CGFloat
    var from: CGFloat
    var to: CGFloat
    /// A measuring mark with short end caps (equal spacing or equal size), instead of a long line.
    var measure = false
}

/// Handles on the selection that can be dragged.
enum CanvasHandle: Equatable {
    case resize(Int, Int)
    case rotate
    case connectorStart
    case connectorEnd
    /// The green handle in the middle of a selected line, which bends it.
    case connectorBend
    /// The green handle on a shape: a rounded rectangle's corners or a speech bubble's tail.
    case shapeAdjust
}

/// The frame drawn around the selection and the handles it offers.
struct SelectionFrame {
    var rect: CGRect
    var rotation: CGFloat
    /// Set when one item is selected.
    var itemID: UUID?
    var allowsRotation: Bool
    var handles: [(Int, Int)]
}

/// The infinite board. Draws the items with Core Graphics and turns mouse,
/// trackpad and keyboard input into edits on the `BoardEditor`.
final class CanvasView: NSView {
    let editor: BoardEditor
    private var cancellables = Set<AnyCancellable>()

    enum DragMode {
        case none
        case pan(last: CGPoint)
        case marquee(start: CGPoint, current: CGPoint, base: Set<UUID>)
        case move(start: CGPoint, frames: [UUID: CGRect], freeEnds: [UUID: ConnectorData], clicked: UUID, moved: Bool)
        case resize(handle: (Int, Int), frames: [UUID: CGRect], bounds: CGRect, freeEnds: [UUID: ConnectorData], singleID: UUID?)
        case rotate(id: UUID, startAngle: CGFloat, startRotation: CGFloat)
        case connectorEnd(id: UUID, isStart: Bool, isNew: Bool)
        case bend(id: UUID)
        case adjust(id: UUID)
        case lasso(points: [CGPoint])
        case ink(points: [CGPoint])
        case erase
        /// Placing a pen point; dragging pulls out its curve handles.
        case penPoint(index: Int)
        case editPoint(id: UUID, contour: Int, index: Int)
        case editHandle(id: UUID, contour: Int, index: Int, isOut: Bool)
        /// Turning several items together around the selection's center.
        case rotateGroup(center: CGPoint, startAngle: CGFloat, frames: [UUID: CGRect], rotations: [UUID: CGFloat],
                         freeEnds: [UUID: ConnectorData])
        /// Turning a 3D model in place.
        case spinModel(id: UUID, start: CGPoint, startAngles: CGPoint)
    }

    var dragMode: DragMode = .none
    var hoverItemID: UUID?
    /// The item side a connector end will attach to if released now.
    var connectionTarget: (id: UUID, side: ConnectorSide)?
    var guides: [Guide] = []
    /// The label near the pointer while dragging: position, size or angle.
    var dragHUD: String?
    /// The last snap target, so the trackpad taps once per new alignment.
    var lastSnapSignature = ""
    /// Points placed so far with the pen, in board coordinates.
    var penPoints: [OutlinePoint] = []
    /// The shape whose outline points are being edited.
    var pointEditID: UUID?
    var selectedPoint: (contour: Int, index: Int)?
    /// Players for audio and video items that are playing, by item.
    var mediaPlayers: [UUID: NSView] = [:]
    /// Views that play animated GIFs on top of their image items.
    var gifViews: [UUID: NSImageView] = [:]
    /// The 3D model being turned by dragging (double-click a model to start).
    var spinModelID: UUID?
    /// The pointer shown over what's under it: resize arrows over handles and edges, and so on.
    var hoverCursor: NSCursor = .arrow
    /// The pointer kept for the whole of a resize or rotate drag.
    var dragCursor: NSCursor?
    var lastMouseViewPoint: CGPoint?
    var spaceHeld = false
    /// The / command field, while it is open.
    var quickInsert: QuickInsertView?
    /// The floating bar under a selected line (see ConnectorPill.swift).
    var connectorPill: NSHostingView<ConnectorPillView>?
    /// The format bar above the selection (see CanvasView+FloatingBars.swift).
    var formatBar: NSHostingView<FormatBar>?
    var formatBarShowsTextOnly = false
    /// The round button under a multiple selection (see ArrangeButton.swift).
    var arrangeButton: NSHostingView<ArrangeButtonView>?
    /// Undo name for the drag in progress.
    var dragActionName = ""
    private var trackingArea: NSTrackingArea?

    // Text editing state (see CanvasView+TextEditing.swift).
    var textView: NSTextView?
    var editingItemID: UUID?
    /// The table cell being edited, when the edited item is a table.
    var editingCell: (row: Int, column: Int)?
    var editingSnapshot: [BoardItem]?
    var editingActionName = "Edit Text"
    var editorFontSize: CGFloat = 0
    var editorTextStyle: TextStyle?
    let textUndoManager = UndoManager()

    static let handleRadius: CGFloat = 5
    static let handleHitRadius: CGFloat = 9
    static let connectionDotOutset: CGFloat = 30
    /// The blue used for selection outlines and handles.
    static let selectionBlue = RGBA(hex: 0x3D8EF0)

    init(editor: BoardEditor) {
        self.editor = editor
        super.init(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        registerForDraggedTypes([.fileURL, .png, .tiff, .string])
        editor.objectWillChange
            .sink { [weak self] _ in self?.editorWillChange() }
            .store(in: &cancellables)
        // The board appearance setting (light, dark or automatic) lives in UserDefaults.
        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.appearanceDidChange() }
            .store(in: &cancellables)
    }

    /// True when the board is drawn dark.
    /// Items are drawn in their dark-board colors: the board follows the appearance and it is dark.
    /// A board with its own color always uses the light colors.
    var isDark: Bool { editor.board.canvasColor == nil && BoardAppearance.isDark(for: effectiveAppearance) }

    /// The color behind everything.
    var boardColor: RGBA { editor.board.canvasColor ?? (isDark ? Palette.canvasDark : Palette.canvas) }
    private var lastDrawnDark: Bool?

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        appearanceDidChange()
    }

    private func appearanceDidChange() {
        let dark = isDark
        guard dark != lastDrawnDark else { return }
        lastDrawnDark = dark
        editorTextStyle = nil
        positionTextEditor()
        needsDisplay = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    private func editorWillChange() {
        needsDisplay = true
        DispatchQueue.main.async { [weak self] in
            self?.editorDidChange()
        }
    }

    private func editorDidChange() {
        positionTextEditor()
        if editor.tool != .select { hoverItemID = nil }
        if let id = editingItemID, editor.item(id) == nil {
            endTextEditing(commit: false)
        }
        window?.invalidateCursorRects(for: self)
    }

    // MARK: - View setup

    override var undoManager: UndoManager? { editor.undoManager }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.window?.makeFirstResponder(self)
            }
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        viewportSizeChanged()
    }

    private func viewportSizeChanged() {
        guard bounds.width > 10, bounds.height > 10 else { return }
        editor.viewportSize = bounds.size
        if !editor.hasInitialViewport {
            editor.hasInitialViewport = true
            DispatchQueue.main.async { [weak self] in
                self?.editor.zoomToFit()
            }
        }
        positionTextEditor()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero,
                                  options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect, .cursorUpdate],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    var currentCursor: NSCursor {
        if case .pan = dragMode { return .closedHand }
        if spaceHeld || editor.tool == .hand { return .openHand }
        switch editor.tool {
        case .pen, .highlighter, .eraser, .line, .arrow, .lasso, .shapePen: return .crosshair
        default: return dragCursor ?? hoverCursor
        }
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: currentCursor)
    }

    override func cursorUpdate(with event: NSEvent) {
        currentCursor.set()
    }

    func refreshCursor() {
        window?.invalidateCursorRects(for: self)
        currentCursor.set()
    }

    // MARK: - Coordinates

    func boardPoint(_ viewPoint: CGPoint) -> CGPoint {
        CGPoint(x: (viewPoint.x - editor.offset.x) / editor.zoom, y: (viewPoint.y - editor.offset.y) / editor.zoom)
    }

    func viewPoint(_ boardPoint: CGPoint) -> CGPoint {
        CGPoint(x: boardPoint.x * editor.zoom + editor.offset.x, y: boardPoint.y * editor.zoom + editor.offset.y)
    }

    func viewRect(_ boardRect: CGRect) -> CGRect {
        CGRect(x: boardRect.minX * editor.zoom + editor.offset.x, y: boardRect.minY * editor.zoom + editor.offset.y,
               width: boardRect.width * editor.zoom, height: boardRect.height * editor.zoom)
    }

    func boardRect(for viewRect: CGRect) -> CGRect {
        let origin = boardPoint(viewRect.origin)
        return CGRect(x: origin.x, y: origin.y, width: viewRect.width / editor.zoom, height: viewRect.height / editor.zoom)
    }

    func location(of event: NSEvent) -> CGPoint {
        convert(event.locationInWindow, from: nil)
    }

    /// Where the pointer is on the board, if it is over the canvas.
    var pointerBoardLocation: CGPoint? {
        guard let window else { return nil }
        let p = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        return bounds.contains(p) ? boardPoint(p) : nil
    }

    // MARK: - Drawing

    override func viewWillDraw() {
        super.viewWillDraw()
        updateFloatingBars()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let dark = isDark
        lastDrawnDark = dark
        let backdrop = boardColor
        ctx.setFillColor(backdrop.cgColor)
        ctx.fill(bounds)
        drawBackgroundPattern(in: ctx, dark: dark)

        let lookup = editor.lookup
        ctx.saveGState()
        ctx.translateBy(x: editor.offset.x, y: editor.offset.y)
        ctx.scaleBy(x: editor.zoom, y: editor.zoom)
        var options = RenderOptions()
        options.hiddenTextItemID = editingItemID
        options.hiddenCell = editingCell
        options.dark = dark
        options.boardColor = backdrop
        options.visibleRect = boardRect(for: dirtyRect).insetBy(dx: -40, dy: -40)
        BoardRenderer.draw(items: editor.board.items, lookup: lookup, in: ctx, options: options)
        if case .ink(let points) = dragMode {
            let brush = editor.activeBrush
            let color: RGBA = brush == .highlighter ? editor.inkColor : editor.inkColor.adapted(dark: dark)
            BoardRenderer.drawInk(points: points, color: color, width: editor.inkWidth, brush: brush, in: ctx)
        }
        ctx.restoreGState()

        drawOverlays(in: ctx, lookup: lookup)
    }


    private func drawBackgroundPattern(in ctx: CGContext, dark: Bool) {
        let background = editor.board.background
        guard background != .plain else { return }
        var spacing = 40 * editor.zoom
        while spacing < 14 { spacing *= 2 }
        func firstLine(_ offset: CGFloat) -> CGFloat {
            let r = offset.truncatingRemainder(dividingBy: spacing)
            return r < 0 ? r + spacing : r
        }
        let startX = firstLine(editor.offset.x)
        let startY = firstLine(editor.offset.y)
        ctx.saveGState()
        if background == .grid {
            ctx.setStrokeColor(patternColor(line: true).cgColor)
            ctx.setLineWidth(1)
            var x = startX
            while x < bounds.maxX {
                ctx.move(to: CGPoint(x: x.rounded() + 0.5, y: 0))
                ctx.addLine(to: CGPoint(x: x.rounded() + 0.5, y: bounds.maxY))
                x += spacing
            }
            var y = startY
            while y < bounds.maxY {
                ctx.move(to: CGPoint(x: 0, y: y.rounded() + 0.5))
                ctx.addLine(to: CGPoint(x: bounds.maxX, y: y.rounded() + 0.5))
                y += spacing
            }
            ctx.strokePath()
        } else {
            ctx.setFillColor(patternColor(line: false).cgColor)
            let r: CGFloat = 1.3
            var y = startY
            while y < bounds.maxY {
                var x = startX
                while x < bounds.maxX {
                    ctx.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
                    x += spacing
                }
                y += spacing
            }
            ctx.fillPath()
        }
        ctx.restoreGState()
    }

    /// Dots and grid lines that show on the board color.
    private func patternColor(line: Bool) -> RGBA {
        if let custom = editor.board.canvasColor {
            if custom.isDark {
                let alpha: Double = line ? 0.1 : 0.22
                return RGBA(hex: 0xFFFFFF, alpha: alpha)
            }
            let alpha: Double = line ? 0.07 : 0.2
            return RGBA(hex: 0x000000, alpha: alpha)
        }
        if isDark { return line ? Palette.gridLineDark : Palette.dotDark }
        return line ? Palette.gridLine : Palette.dot
    }

    // MARK: Overlays (drawn in view coordinates so they keep their size)

    private func drawOverlays(in ctx: CGContext, lookup: [UUID: BoardItem]) {
        let accent = Self.selectionBlue

        if case .none = dragMode, let id = hoverItemID, !editor.selection.contains(id), let item = lookup[id] {
            strokeOutline(of: item, lookup: lookup, color: accent.withAlpha(0.45), width: 1, in: ctx)
        }

        let oneGroup = editor.selectionIsOneGroup
        for item in editor.selectedItems {
            if oneGroup && !item.locked {
                // A group shows one box around everything, as in Freeform.
            } else if item.isConnector && editor.selection.count == 1 && !item.locked {
                // A single line shows only its dots, as the line itself is the selection.
            } else if item.locked {
                strokeOutline(of: item, lookup: lookup, color: RGBA(hex: 0x8E8E93), width: 1, in: ctx)
            } else {
                strokeOutline(of: item, lookup: lookup, color: accent, width: 1, in: ctx)
            }
            if item.locked && !item.isConnector {
                drawLockedHandles(for: item, in: ctx)
            }
        }

        if let frame = selectionFrame() {
            if frame.itemID == nil {
                let rect = viewRect(frame.rect)
                ctx.saveGState()
                ctx.setStrokeColor(accent.cgColor)
                ctx.setLineWidth(1)
                ctx.stroke(rect.insetBy(dx: -0.5, dy: -0.5))
                ctx.restoreGState()
            }
            if frame.allowsRotation {
                drawRotationKnob(at: viewPoint(rotationHandlePoint(in: frame)), in: ctx)
            }
            for handle in frame.handles {
                drawDot(at: viewPoint(handlePoint(handle, in: frame)), color: accent.cgColor, in: ctx)
            }
            if let id = frame.itemID, let item = lookup[id], let adjust = shapeAdjustPoint(for: item) {
                drawDot(at: viewPoint(adjust), color: NSColor.systemGreen.cgColor, in: ctx)
            }
        }

        if let connector = singleSelectedConnector, !connector.locked,
           let route = ConnectorGeometry.route(for: connector, items: lookup) {
            let blue = NSColor.systemBlue.cgColor
            drawDot(at: viewPoint(route.start), color: blue, in: ctx)
            drawDot(at: viewPoint(route.end), color: blue, in: ctx)
            drawDot(at: viewPoint(route.bendHandle), color: NSColor.systemGreen.cgColor, in: ctx)
        }

        for dot in connectionPoints() {
            let isTarget = connectionTarget.map { $0.id == dot.id && $0.side == dot.side } ?? false
            let rotation: CGFloat = lookup[dot.id]?.rotation ?? 0
            drawConnectionArrow(at: viewPoint(dot.point), side: dot.side, rotation: rotation,
                                highlighted: isTarget, in: ctx)
        }

        if let target = connectionTarget, let item = lookup[target.id] {
            strokeOutline(of: item, lookup: lookup, color: accent, width: 2, in: ctx)
        }

        if case .lasso(let points) = dragMode, points.count > 1 {
            ctx.saveGState()
            ctx.setStrokeColor(accent.cgColor)
            ctx.setLineWidth(1.5)
            ctx.setLineDash(phase: 0, lengths: [5, 4])
            ctx.addLines(between: points.map { viewPoint($0) })
            ctx.strokePath()
            ctx.restoreGState()
        }

        if case .marquee(let start, let current, _) = dragMode {
            let rect = viewRect(CGRect.spanning(start, current))
            ctx.setFillColor(accent.withAlpha(0.08).cgColor)
            ctx.fill(rect)
            ctx.setStrokeColor(accent.withAlpha(0.7).cgColor)
            ctx.setLineWidth(1)
            ctx.stroke(rect)
        }

        if !guides.isEmpty {
            drawGuides(in: ctx)
        }
        drawPenPreview(in: ctx)
        drawPointEditing(in: ctx)
        drawSpinHint(in: ctx)
        drawDragHUD(in: ctx)
    }

    private func drawGuides(in ctx: CGContext) {
        ctx.saveGState()
        ctx.setStrokeColor(Palette.guide.cgColor)
        ctx.setLineWidth(1.5)
        let cap: CGFloat = 4
        for guide in guides {
            if guide.isVertical {
                let a = viewPoint(CGPoint(x: guide.position, y: guide.from))
                let b = viewPoint(CGPoint(x: guide.position, y: guide.to))
                let x: CGFloat = a.x.rounded() + 0.5
                ctx.move(to: CGPoint(x: x, y: a.y))
                ctx.addLine(to: CGPoint(x: x, y: b.y))
                if guide.measure {
                    ctx.move(to: CGPoint(x: x - cap, y: a.y))
                    ctx.addLine(to: CGPoint(x: x + cap, y: a.y))
                    ctx.move(to: CGPoint(x: x - cap, y: b.y))
                    ctx.addLine(to: CGPoint(x: x + cap, y: b.y))
                }
            } else {
                let a = viewPoint(CGPoint(x: guide.from, y: guide.position))
                let b = viewPoint(CGPoint(x: guide.to, y: guide.position))
                let y: CGFloat = a.y.rounded() + 0.5
                ctx.move(to: CGPoint(x: a.x, y: y))
                ctx.addLine(to: CGPoint(x: b.x, y: y))
                if guide.measure {
                    ctx.move(to: CGPoint(x: a.x, y: y - cap))
                    ctx.addLine(to: CGPoint(x: a.x, y: y + cap))
                    ctx.move(to: CGPoint(x: b.x, y: y - cap))
                    ctx.addLine(to: CGPoint(x: b.x, y: y + cap))
                }
            }
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func strokeOutline(of item: BoardItem, lookup: [UUID: BoardItem], color: RGBA, width: CGFloat, in ctx: CGContext) {
        ctx.saveGState()
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(width)
        if item.isConnector {
            if let route = ConnectorGeometry.route(for: item, items: lookup) {
                let points = route.samples.map { viewPoint($0) }
                ctx.addLines(between: points)
                ctx.setLineWidth(max(width, item.strokeWidth * editor.zoom) + 4)
                ctx.setStrokeColor(color.withAlpha(0.25).cgColor)
                ctx.setLineCap(.round)
                ctx.setLineJoin(.round)
                ctx.strokePath()
            }
        } else {
            let corners = item.frame.rotatedCorners(item.rotation).map { viewPoint($0) }
            ctx.addLines(between: corners)
            ctx.closePath()
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    /// A small solid dot with a thin white ring, for the ends and middle of a selected line.
    private func drawDot(at point: CGPoint, color: CGColor, in ctx: CGContext) {
        let rect = CGRect(center: point, size: CGSize(width: 9, height: 9))
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -0.5), blur: 1.5,
                      color: NSColor.black.withAlphaComponent(0.3).cgColor)
        ctx.setFillColor(color)
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(1.25)
        ctx.addEllipse(in: rect)
        ctx.drawPath(using: .fillStroke)
        ctx.restoreGState()
    }

    private func drawHandle(at point: CGPoint, in ctx: CGContext, round: Bool) {
        let r = Self.handleRadius
        let rect = CGRect(center: point, size: CGSize(width: r * 2, height: r * 2))
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -1), blur: 2, color: NSColor.black.withAlphaComponent(0.25).cgColor)
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.setStrokeColor(Palette.accent.cgColor)
        ctx.setLineWidth(1.5)
        if round {
            ctx.addEllipse(in: rect)
        } else {
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 2, cornerHeight: 2, transform: nil))
        }
        ctx.drawPath(using: .fillStroke)
        ctx.restoreGState()
    }

    /// A locked item shows gray crossed dots instead of handles, and an unlock button above it.
    private func drawLockedHandles(for item: BoardItem, in ctx: CGContext) {
        let frame = SelectionFrame(rect: item.frame, rotation: item.rotation, itemID: item.id,
                                   allowsRotation: false, handles: Self.allHandles)
        for handle in Self.allHandles {
            let p = viewPoint(handlePoint(handle, in: frame))
            let rect = CGRect(center: p, size: CGSize(width: 9, height: 9))
            ctx.saveGState()
            ctx.setFillColor(NSColor(white: 0.6, alpha: 1).cgColor)
            ctx.setStrokeColor(NSColor.white.cgColor)
            ctx.setLineWidth(1)
            ctx.addEllipse(in: rect)
            ctx.drawPath(using: .fillStroke)
            ctx.setStrokeColor(NSColor(white: 0.25, alpha: 1).cgColor)
            ctx.setLineWidth(1.1)
            ctx.move(to: CGPoint(x: p.x - 2, y: p.y - 2))
            ctx.addLine(to: CGPoint(x: p.x + 2, y: p.y + 2))
            ctx.move(to: CGPoint(x: p.x + 2, y: p.y - 2))
            ctx.addLine(to: CGPoint(x: p.x - 2, y: p.y + 2))
            ctx.strokePath()
            ctx.restoreGState()
        }
        if editor.selection.count == 1 {
            drawSymbolButton("lock.open", in: lockButtonRect(for: item), context: ctx)
        }
    }

    /// Where the unlock button sits above a locked item, in view coordinates.
    func lockButtonRect(for item: BoardItem) -> CGRect {
        let bounds = viewRect(item.frame.rotatedBounds(item.rotation))
        return CGRect(x: bounds.midX - 15, y: bounds.minY - 44, width: 30, height: 30)
    }

    private func drawSymbolButton(_ name: String, in rect: CGRect, context ctx: CGContext) {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -1), blur: 4, color: NSColor.black.withAlphaComponent(0.25).cgColor)
        ctx.setFillColor(NSColor.windowBackgroundColor.cgColor)
        ctx.fillEllipse(in: rect)
        ctx.restoreGState()
        ctx.saveGState()
        ctx.setStrokeColor(NSColor.separatorColor.cgColor)
        ctx.setLineWidth(1)
        ctx.strokeEllipse(in: rect.insetBy(dx: 0.5, dy: 0.5))
        ctx.restoreGState()
        if let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil) {
            let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
                .applying(NSImage.SymbolConfiguration(paletteColors: [NSColor.labelColor]))
            let image = symbol.withSymbolConfiguration(config) ?? symbol
            let size = image.size
            let target = CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2,
                                width: size.width, height: size.height)
            image.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
    }

    /// The small blue circle with an arrow that starts a connection from one side of an item.
    private func drawConnectionArrow(at point: CGPoint, side: ConnectorSide, rotation: CGFloat,
                                     highlighted: Bool, in ctx: CGContext) {
        let radius: CGFloat = highlighted ? 10 : 8
        let blue = Self.selectionBlue
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -0.5), blur: 2, color: NSColor.black.withAlphaComponent(0.25).cgColor)
        ctx.setFillColor((highlighted ? blue : blue.withAlpha(0.9)).cgColor)
        ctx.fillEllipse(in: CGRect(center: point, size: CGSize(width: radius * 2, height: radius * 2)))
        ctx.restoreGState()
        // A short white arrow pointing away from the item.
        let out = side.outward.rotated(by: rotation, around: .zero)
        let across = CGPoint(x: -out.y, y: out.x)
        let tip: CGPoint = point + out * (radius * 0.5)
        let tail: CGPoint = point - out * (radius * 0.5)
        let wing: CGFloat = radius * 0.35
        let back: CGPoint = tip - out * wing
        ctx.saveGState()
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(1.5)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.move(to: tail)
        ctx.addLine(to: tip)
        ctx.move(to: back + across * wing)
        ctx.addLine(to: tip)
        ctx.addLine(to: back - across * wing)
        ctx.strokePath()
        ctx.restoreGState()
    }

    /// The rotation handle: a small circle with a curved arrow, off the top-right corner.
    private func drawRotationKnob(at point: CGPoint, in ctx: CGContext) {
        drawSymbolButton("arrow.clockwise", in: CGRect(center: point, size: CGSize(width: 20, height: 20)), context: ctx)
    }
}
