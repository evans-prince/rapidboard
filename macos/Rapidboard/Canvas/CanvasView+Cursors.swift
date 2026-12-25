import AppKit

/// Pointers that show what a drag will do, like Freeform: resize arrows over the dots and
/// edges of a selection, a turning arrow over the rotate knob, and a hand over connection arrows.
extension CanvasView {
    // MARK: - Choosing the pointer

    func updateHoverCursor(at vp: CGPoint) {
        var cursor: NSCursor = .arrow
        if spinModelID != nil {
            cursor = .openHand
        } else if let handle = handle(atViewPoint: vp) {
            cursor = cursorFor(handle)
        } else if connectionPoint(atViewPoint: vp) != nil {
            cursor = .pointingHand
        }
        if cursor !== hoverCursor {
            hoverCursor = cursor
        }
        if dragCursor == nil {
            cursor.set()
        }
    }

    private func cursorFor(_ handle: CanvasHandle) -> NSCursor {
        switch handle {
        case .resize(let hx, let hy):
            let rotation: CGFloat = selectionFrame()?.rotation ?? 0
            return Self.resizeCursor(handle: (hx, hy), rotation: rotation)
        case .rotate:
            return Self.rotateCursor
        case .connectorStart, .connectorEnd:
            return .crosshair
        case .connectorBend, .shapeAdjust:
            return .pointingHand
        }
    }

    /// The resize pointer for a handle, turned with the item.
    static func resizeCursor(handle: (Int, Int), rotation: CGFloat) -> NSCursor {
        let dir = CGPoint(x: CGFloat(handle.0), y: CGFloat(handle.1)).rotated(by: rotation, around: .zero)
        var angle: CGFloat = atan2(dir.y, dir.x)
        if angle < 0 { angle += .pi }
        if angle >= .pi { angle -= .pi }
        let eighth: CGFloat = .pi / 8
        if angle < eighth || angle > 7 * eighth { return .resizeLeftRight }
        if abs(angle - .pi / 2) < eighth { return .resizeUpDown }
        // In the board, y grows downward, so an angle near 45° points to the lower right.
        return angle < .pi / 2 ? diagonalDownCursor : diagonalUpCursor
    }

    /// ↖↘ resize pointer.
    static let diagonalDownCursor: NSCursor = makeDoubleArrowCursor(angle: .pi / 4)
    /// ↙↗ resize pointer.
    static let diagonalUpCursor: NSCursor = makeDoubleArrowCursor(angle: -.pi / 4)

    static let rotateCursor: NSCursor = {
        let size = NSSize(width: 22, height: 22)
        let image = NSImage(size: size, flipped: false) { rect in
            let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .bold)
            guard let symbol = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: nil)?
                .withSymbolConfiguration(config) else { return false }
            let box = CGRect(x: (rect.width - symbol.size.width) / 2, y: (rect.height - symbol.size.height) / 2,
                             width: symbol.size.width, height: symbol.size.height)
            // A white outline around a black arrow, so it shows on any board.
            for dx in [-1.0, 1.0, 0.0] {
                for dy in [-1.0, 1.0, 0.0] where !(dx == 0 && dy == 0) {
                    tinted(symbol, .white).draw(in: box.offsetBy(dx: dx, dy: dy))
                }
            }
            tinted(symbol, .black).draw(in: box)
            return true
        }
        return NSCursor(image: image, hotSpot: NSPoint(x: 11, y: 11))
    }()

    private static func tinted(_ image: NSImage, _ color: NSColor) -> NSImage {
        let result = NSImage(size: image.size, flipped: false) { rect in
            image.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        return result
    }

    /// A black double-headed arrow with a white outline, turned to `angle`.
    private static func makeDoubleArrowCursor(angle: CGFloat) -> NSCursor {
        let size = NSSize(width: 22, height: 22)
        let image = NSImage(size: size, flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.translateBy(x: 11, y: 11)
            ctx.rotate(by: angle)
            let arrow = CGMutablePath()
            let half: CGFloat = 8
            let head: CGFloat = 4
            arrow.move(to: CGPoint(x: -half, y: 0))
            arrow.addLine(to: CGPoint(x: -half + head, y: -head))
            arrow.addLine(to: CGPoint(x: -half + head, y: -1.2))
            arrow.addLine(to: CGPoint(x: half - head, y: -1.2))
            arrow.addLine(to: CGPoint(x: half - head, y: -head))
            arrow.addLine(to: CGPoint(x: half, y: 0))
            arrow.addLine(to: CGPoint(x: half - head, y: head))
            arrow.addLine(to: CGPoint(x: half - head, y: 1.2))
            arrow.addLine(to: CGPoint(x: -half + head, y: 1.2))
            arrow.addLine(to: CGPoint(x: -half + head, y: head))
            arrow.closeSubpath()
            ctx.addPath(arrow)
            ctx.setStrokeColor(NSColor.white.cgColor)
            ctx.setLineWidth(2.5)
            ctx.setLineJoin(.round)
            ctx.strokePath()
            ctx.addPath(arrow)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fillPath()
            return true
        }
        return NSCursor(image: image, hotSpot: NSPoint(x: 11, y: 11))
    }

    // MARK: - Turning several items at once

    func startGroupRotation(frame: SelectionFrame, at bp: CGPoint) {
        editor.beginInteraction()
        let center = frame.rect.center
        var frames: [UUID: CGRect] = [:]
        var rotations: [UUID: CGFloat] = [:]
        var ends: [UUID: ConnectorData] = [:]
        for item in editor.selectedItems where !item.locked {
            if let data = item.connector {
                ends[item.id] = data
            } else {
                frames[item.id] = item.frame
                rotations[item.id] = item.rotation
            }
        }
        dragMode = .rotateGroup(center: center, startAngle: atan2(bp.y - center.y, bp.x - center.x),
                                frames: frames, rotations: rotations, freeEnds: ends)
        dragActionName = "Rotate"
    }

    func rotateGroup(by turn: CGFloat, around center: CGPoint, frames: [UUID: CGRect],
                     rotations: [UUID: CGFloat], ends: [UUID: ConnectorData]) {
        editor.liveUpdate { items in
            for i in items.indices {
                let id = items[i].id
                if let frame = frames[id] {
                    let newCenter = frame.center.rotated(by: turn, around: center)
                    items[i].frame = CGRect(center: newCenter, size: frame.size)
                    var r: CGFloat = (rotations[id] ?? 0) + turn
                    r = atan2(sin(r), cos(r))
                    items[i].rotation = abs(r) < 0.000_1 ? 0 : r
                } else if var data = ends[id] {
                    if !data.start.isAttached { data.start.point = data.start.point.rotated(by: turn, around: center) }
                    if !data.end.isAttached { data.end.point = data.end.point.rotated(by: turn, around: center) }
                    items[i].connector = data
                }
            }
        }
    }
}
