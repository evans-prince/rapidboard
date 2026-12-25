import CoreGraphics
import Foundation

/// The resolved geometry of a connector on the board.
struct ConnectorRoute {
    var start: CGPoint
    var end: CGPoint
    /// Outward direction at each end when it is attached to an item.
    var startNormal: CGPoint?
    var endNormal: CGPoint?
    var style: ConnectorStyle
    /// Offset of a curved line's middle from the straight midpoint (see `ConnectorData.bend`).
    var bend: CGPoint? = nil

    /// Where a curved line with a bend passes through at its middle.
    var bendThrough: CGPoint? {
        guard style == .curved, let bend else { return nil }
        let mid: CGPoint = (start + end) * 0.5
        return mid + bend
    }

    /// Where the green handle that bends the line sits.
    var bendHandle: CGPoint {
        bendThrough ?? midpoint
    }

    /// The drawable path.
    var path: CGPath {
        let path = CGMutablePath()
        path.move(to: start)
        switch style {
        case .straight:
            path.addLine(to: end)
        case .curved:
            let (c1, c2) = controlPoints
            path.addCurve(to: end, control1: c1, control2: c2)
        case .elbow:
            path.addLines(between: elbowPoints)
        }
        return path
    }

    private var controlPoints: (CGPoint, CGPoint) {
        if let through = bendThrough {
            // A quadratic curve through `through` at its middle, written as a cubic.
            let mid: CGPoint = (start + end) * 0.5
            let control: CGPoint = through * 2 - mid
            let c1: CGPoint = start + (control - start) * (2.0 / 3.0)
            let c2: CGPoint = end + (control - end) * (2.0 / 3.0)
            return (c1, c2)
        }
        let distance = start.distance(to: end)
        let reach = max(30, distance * 0.4)
        let n0 = startNormal ?? (end - start).normalized
        let n1 = endNormal ?? (start - end).normalized
        return (start + n0 * reach, end + n1 * reach)
    }

    private var elbowPoints: [CGPoint] {
        let horizontalFirst: Bool
        if let n = startNormal {
            horizontalFirst = abs(n.x) >= abs(n.y)
        } else {
            horizontalFirst = abs(end.x - start.x) >= abs(end.y - start.y)
        }
        if horizontalFirst {
            let midX = (start.x + end.x) / 2
            return [start, CGPoint(x: midX, y: start.y), CGPoint(x: midX, y: end.y), end]
        } else {
            let midY = (start.y + end.y) / 2
            return [start, CGPoint(x: start.x, y: midY), CGPoint(x: end.x, y: midY), end]
        }
    }

    /// Points along the route, for hit testing, bounds and arrowheads.
    var samples: [CGPoint] {
        switch style {
        case .straight:
            return [start, end]
        case .elbow:
            return elbowPoints
        case .curved:
            let (c1, c2) = controlPoints
            return (0...24).map { i -> CGPoint in
                let t = CGFloat(i) / 24
                let u = 1 - t
                let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
                return CGPoint(x: a * start.x + b * c1.x + c * c2.x + d * end.x,
                               y: a * start.y + b * c1.y + c * c2.y + d * end.y)
            }
        }
    }

    /// Direction the line travels as it arrives at the start (pointing out of the line).
    var startDirection: CGPoint {
        let pts = samples
        guard pts.count > 1 else { return CGPoint(x: -1, y: 0) }
        let next = pts.first(where: { $0.distance(to: start) > 2 }) ?? pts[1]
        return (start - next).normalized
    }

    var endDirection: CGPoint {
        let pts = samples
        guard pts.count > 1 else { return CGPoint(x: 1, y: 0) }
        let previous = pts.last(where: { $0.distance(to: end) > 2 }) ?? pts[pts.count - 2]
        return (end - previous).normalized
    }

    /// The point halfway along the line, where its label sits.
    var midpoint: CGPoint {
        let pts = samples
        guard pts.count > 1 else { return start }
        var lengths: [CGFloat] = []
        var total: CGFloat = 0
        for i in 1..<pts.count {
            let d = pts[i - 1].distance(to: pts[i])
            lengths.append(d)
            total += d
        }
        var remaining = total / 2
        for i in 1..<pts.count {
            let d = lengths[i - 1]
            if remaining <= d, d > 0 {
                let t = remaining / d
                return CGPoint(x: pts[i - 1].x + (pts[i].x - pts[i - 1].x) * t,
                               y: pts[i - 1].y + (pts[i].y - pts[i - 1].y) * t)
            }
            remaining -= d
        }
        return pts[pts.count - 1]
    }

    var bounds: CGRect {
        CGRect.bounding(samples) ?? CGRect(origin: start, size: .zero)
    }
}

enum ConnectorGeometry {
    /// The point in the middle of an item's side, after rotation.
    static func anchorPoint(of item: BoardItem, side: ConnectorSide, outset: CGFloat = 0) -> CGPoint {
        let f = item.frame
        let o = side.outward
        let local = CGPoint(x: f.midX + o.x * (f.width / 2 + outset),
                            y: f.midY + o.y * (f.height / 2 + outset))
        return local.rotated(by: item.rotation, around: f.center)
    }

    static func normal(of item: BoardItem, side: ConnectorSide) -> CGPoint {
        side.outward.rotated(by: item.rotation, around: .zero)
    }

    /// The side of `item` whose anchor is closest to `point`.
    static func nearestSide(of item: BoardItem, to point: CGPoint) -> ConnectorSide {
        ConnectorSide.allCases.min(by: {
            anchorPoint(of: item, side: $0).distance(to: point) < anchorPoint(of: item, side: $1).distance(to: point)
        }) ?? .right
    }

    static func resolve(_ end: ConnectorEnd, items: [UUID: BoardItem]) -> (point: CGPoint, normal: CGPoint?) {
        if let id = end.itemID, let side = end.side, let item = items[id] {
            return (anchorPoint(of: item, side: side), normal(of: item, side: side))
        }
        return (end.point, nil)
    }

    static func route(for item: BoardItem, items: [UUID: BoardItem]) -> ConnectorRoute? {
        guard let data = item.connector else { return nil }
        let ends = endpoints(of: data, items: items, lineWidth: item.strokeWidth)
        return ConnectorRoute(start: ends.start, end: ends.end, startNormal: ends.startNormal,
                              endNormal: ends.endNormal, style: data.style, bend: data.bend)
    }

    /// Where both ends of a connector sit right now. An end attached to an item
    /// slides around that item's outline to face the other end, the way Freeform's
    /// lines do, so the line never cuts through the shape it leaves from.
    static func endpoints(of data: ConnectorData, items: [UUID: BoardItem], lineWidth: CGFloat)
        -> (start: CGPoint, startNormal: CGPoint?, end: CGPoint, endNormal: CGPoint?) {
        let startItem = data.start.itemID.flatMap { items[$0] }
        let endItem = data.end.itemID.flatMap { items[$0] }
        let startRef = startItem?.frame.center ?? data.start.point
        let endRef = endItem?.frame.center ?? data.end.point
        // A bent curve aims both ends at its bend; otherwise each end faces the other.
        var startAim = endRef
        var endAim = startRef
        if data.style == .curved, let bend = data.bend {
            let through: CGPoint = (startRef + endRef) * 0.5 + bend
            startAim = through
            endAim = through
        }
        let gap: CGFloat = 3 + max(lineWidth, 0.5) / 2
        var start = data.start.point, end = data.end.point
        var startNormal: CGPoint? = nil, endNormal: CGPoint? = nil
        if let startItem, data.start.isAttached {
            let a = attachment(of: startItem, toward: startAim, style: data.style, gap: gap)
            start = a.point
            startNormal = a.normal
        }
        if let endItem, data.end.isAttached {
            let a = attachment(of: endItem, toward: endAim, style: data.style, gap: gap)
            end = a.point
            endNormal = a.normal
        }
        return (start, startNormal, end, endNormal)
    }

    /// The point where a line heading for `target` leaves `item`'s outline, moved
    /// out by `gap`, and the outward direction there. Right-angle lines leave from
    /// the middle of the side that faces the target.
    static func attachment(of item: BoardItem, toward target: CGPoint, style: ConnectorStyle,
                           gap: CGFloat) -> (point: CGPoint, normal: CGPoint) {
        let center = item.frame.center
        let local = target.rotated(by: -item.rotation, around: center)
        var direction = local - center
        if direction.length < 0.5 { direction = CGPoint(x: 1, y: 0) }
        if style == .elbow {
            direction = abs(direction.x) >= abs(direction.y)
                ? CGPoint(x: direction.x >= 0 ? 1 : -1, y: 0)
                : CGPoint(x: 0, y: direction.y >= 0 ? 1 : -1)
        }
        direction = direction.normalized
        let hit = exit(from: center, direction: direction, polyline: outlinePolyline(of: item))
            ?? exit(from: center, direction: direction, polyline: rectPolyline(item.frame))
            ?? (point: center, normal: direction)
        var normal = hit.normal
        if style == .elbow || normal.length < 0.5 { normal = direction }
        if normal.x * (hit.point.x - center.x) + normal.y * (hit.point.y - center.y) < 0 {
            normal = normal * -1
        }
        // Straight lines step back along the line; curves step out along the outline's normal.
        let step = style == .straight ? direction : normal
        let point = hit.point + step * gap
        return (point.rotated(by: item.rotation, around: center),
                normal.rotated(by: item.rotation, around: .zero))
    }

    /// The farthest place a ray from `origin` crosses the polyline, with that segment's normal.
    private static func exit(from origin: CGPoint, direction: CGPoint,
                             polyline: [[CGPoint]]) -> (point: CGPoint, normal: CGPoint)? {
        var best: (t: CGFloat, point: CGPoint, normal: CGPoint)? = nil
        for contour in polyline where contour.count > 1 {
            for i in 1..<contour.count {
                let a = contour[i - 1], b = contour[i]
                let edge = b - a
                let denom = direction.x * edge.y - direction.y * edge.x
                if abs(denom) < 1e-9 { continue }
                let ao = a - origin
                let t = (ao.x * edge.y - ao.y * edge.x) / denom
                let s = (ao.x * direction.y - ao.y * direction.x) / denom
                guard t > 0, s >= -1e-6, s <= 1 + 1e-6 else { continue }
                if best == nil || t > best!.t {
                    let normal = CGPoint(x: edge.y, y: -edge.x).normalized
                    best = (t, origin + direction * t, normal)
                }
            }
        }
        return best.map { ($0.point, $0.normal) }
    }

    /// An item's outline as closed point lists, in its unrotated frame.
    private static func outlinePolyline(of item: BoardItem) -> [[CGPoint]] {
        guard item.kind == .shape else { return rectPolyline(item.frame) }
        return flatten(ShapePaths.path(for: item))
    }

    private static func rectPolyline(_ r: CGRect) -> [[CGPoint]] {
        [[CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY),
          CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.minX, y: r.minY)]]
    }

    /// Turns a path into straight segments, splitting curves into short pieces.
    static func flatten(_ path: CGPath, steps: Int = 12) -> [[CGPoint]] {
        var contours: [[CGPoint]] = []
        var current: [CGPoint] = []
        var last = CGPoint.zero
        var first = CGPoint.zero
        path.applyWithBlock { pointer in
            let element = pointer.pointee
            let pts = element.points
            switch element.type {
            case .moveToPoint:
                if current.count > 1 { contours.append(current) }
                current = [pts[0]]
                last = pts[0]
                first = pts[0]
            case .addLineToPoint:
                current.append(pts[0])
                last = pts[0]
            case .addQuadCurveToPoint:
                let c = pts[0], to = pts[1]
                for i in 1...steps {
                    let t = CGFloat(i) / CGFloat(steps), u = 1 - t
                    current.append(CGPoint(x: u * u * last.x + 2 * u * t * c.x + t * t * to.x,
                                           y: u * u * last.y + 2 * u * t * c.y + t * t * to.y))
                }
                last = to
            case .addCurveToPoint:
                let c1 = pts[0], c2 = pts[1], to = pts[2]
                for i in 1...steps {
                    let t = CGFloat(i) / CGFloat(steps), u = 1 - t
                    let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
                    current.append(CGPoint(x: a * last.x + b * c1.x + c * c2.x + d * to.x,
                                           y: a * last.y + b * c1.y + c * c2.y + d * to.y))
                }
                last = to
            case .closeSubpath:
                current.append(first)
                last = first
            @unknown default:
                break
            }
        }
        if current.count > 1 { contours.append(current) }
        return contours
    }

    static let labelMaxWidth: CGFloat = 200

    /// Where a connector's label is drawn, or nil when it has none.
    static func labelRect(for item: BoardItem, items: [UUID: BoardItem], text: String? = nil) -> CGRect? {
        let label = text ?? item.text
        guard let route = route(for: item, items: items) else { return nil }
        let style = item.textStyle
        let measured = TextLayout.attributedString(label.isEmpty ? " " : label, style: style, fontSize: style.fontSize)
            .boundingRect(with: CGSize(width: labelMaxWidth, height: .greatestFiniteMagnitude),
                          options: [.usesLineFragmentOrigin, .usesFontLeading])
        guard !label.isEmpty || text != nil else { return nil }
        let size = CGSize(width: max(24, ceil(measured.width)), height: ceil(measured.height))
        return CGRect(center: route.midpoint, size: size)
    }

    /// Visual bounds of a connector, including its line width.
    static func bounds(for item: BoardItem, items: [UUID: BoardItem]) -> CGRect {
        guard let route = route(for: item, items: items) else { return item.frame }
        let pad = item.strokeWidth * 2 + 12
        return route.bounds.insetBy(dx: -pad, dy: -pad)
    }

    /// Copies each attached end's current position into its `point`, so the
    /// connector still has sensible ends if it is detached later.
    static func bakePoints(_ item: inout BoardItem, items: [UUID: BoardItem]) {
        guard var data = item.connector else { return }
        let ends = endpoints(of: data, items: items, lineWidth: item.strokeWidth)
        data.start.point = ends.start
        data.end.point = ends.end
        item.connector = data
        item.frame = CGRect.spanning(data.start.point, data.end.point)
    }
}
