import CoreGraphics
import Foundation

/// One point of a shape you drew with the pen or made editable. Coordinates are
/// fractions of the item's frame (0...1), so the outline stretches with the frame.
struct OutlinePoint: Codable, Equatable {
    var point: CGPoint
    /// The curve handle arriving at this point. Nil makes the incoming side a corner.
    var inHandle: CGPoint? = nil
    /// The curve handle leaving this point. Nil makes the outgoing side a corner.
    var outHandle: CGPoint? = nil

    var isSmooth: Bool { inHandle != nil || outHandle != nil }
}

/// One closed or open run of points. A shape with a hole has two contours.
struct OutlineContour: Codable, Equatable {
    var points: [OutlinePoint]
    var closed: Bool
}

/// An outline made of points and curves that can be edited point by point.
struct ShapeOutline: Codable, Equatable {
    var contours: [OutlineContour]

    var hasClosedContour: Bool { contours.contains { $0.closed } }

    // MARK: Drawing

    /// The outline drawn into `rect`.
    func path(in rect: CGRect) -> CGPath {
        let path = CGMutablePath()
        func map(_ p: CGPoint) -> CGPoint {
            CGPoint(x: rect.minX + p.x * rect.width, y: rect.minY + p.y * rect.height)
        }
        for contour in contours where !contour.points.isEmpty {
            let pts = contour.points
            path.move(to: map(pts[0].point))
            let count = contour.closed ? pts.count : pts.count - 1
            for i in stride(from: 0, to: max(0, count), by: 1) {
                let a = pts[i]
                let b = pts[(i + 1) % pts.count]
                Self.addSegment(from: a, to: b, in: path, map: map)
            }
            if contour.closed { path.closeSubpath() }
        }
        return path
    }

    private static func addSegment(from a: OutlinePoint, to b: OutlinePoint, in path: CGMutablePath,
                                   map: (CGPoint) -> CGPoint) {
        if a.outHandle == nil && b.inHandle == nil {
            path.addLine(to: map(b.point))
        } else {
            let c1: CGPoint = a.outHandle ?? a.point
            let c2: CGPoint = b.inHandle ?? b.point
            path.addCurve(to: map(b.point), control1: map(c1), control2: map(c2))
        }
    }

    // MARK: Building

    /// Turns any CGPath (in board or local coordinates) into points relative to `rect`.
    static func from(_ path: CGPath, relativeTo rect: CGRect) -> ShapeOutline {
        let w: CGFloat = max(rect.width, 0.001)
        let h: CGFloat = max(rect.height, 0.001)
        func unit(_ p: CGPoint) -> CGPoint {
            CGPoint(x: (p.x - rect.minX) / w, y: (p.y - rect.minY) / h)
        }
        var contours: [OutlineContour] = []
        var current: [OutlinePoint] = []
        var closed = false

        func finish() {
            guard !current.isEmpty else { return }
            // A closing segment often ends exactly on the first point: merge the two.
            if current.count > 2, let last = current.last, let first = current.first,
               last.point.distance(to: first.point) < 0.0005 {
                current[0].inHandle = last.inHandle
                current.removeLast()
                closed = true
            }
            if current.count >= 2 {
                contours.append(OutlineContour(points: current, closed: closed))
            }
            current = []
            closed = false
        }

        path.applyWithBlock { element in
            let e = element.pointee
            switch e.type {
            case .moveToPoint:
                finish()
                current = [OutlinePoint(point: unit(e.points[0]))]
            case .addLineToPoint:
                current.append(OutlinePoint(point: unit(e.points[0])))
            case .addQuadCurveToPoint:
                guard let last = current.last else { break }
                let p0 = last.point
                let c = unit(e.points[0])
                let p = unit(e.points[1])
                let c1 = CGPoint(x: p0.x + (c.x - p0.x) * 2 / 3, y: p0.y + (c.y - p0.y) * 2 / 3)
                let c2 = CGPoint(x: p.x + (c.x - p.x) * 2 / 3, y: p.y + (c.y - p.y) * 2 / 3)
                current[current.count - 1].outHandle = c1
                current.append(OutlinePoint(point: p, inHandle: c2))
            case .addCurveToPoint:
                guard !current.isEmpty else { break }
                current[current.count - 1].outHandle = unit(e.points[0])
                current.append(OutlinePoint(point: unit(e.points[2]), inHandle: unit(e.points[1])))
            case .closeSubpath:
                closed = true
                finish()
            @unknown default:
                break
            }
        }
        finish()
        return ShapeOutline(contours: contours)
    }

    /// Every point and handle, for working out bounds.
    var allPoints: [CGPoint] {
        var result: [CGPoint] = []
        for contour in contours {
            for p in contour.points {
                result.append(p.point)
                if let h = p.inHandle { result.append(h) }
                if let h = p.outHandle { result.append(h) }
            }
        }
        return result
    }

    /// Re-expresses the outline relative to `newRect`, given it was relative to `oldRect`.
    func remapped(from oldRect: CGRect, to newRect: CGRect) -> ShapeOutline {
        let nw: CGFloat = max(newRect.width, 0.001)
        let nh: CGFloat = max(newRect.height, 0.001)
        func convert(_ p: CGPoint) -> CGPoint {
            let x = oldRect.minX + p.x * oldRect.width
            let y = oldRect.minY + p.y * oldRect.height
            return CGPoint(x: (x - newRect.minX) / nw, y: (y - newRect.minY) / nh)
        }
        var result = self
        for c in result.contours.indices {
            for i in result.contours[c].points.indices {
                var p = result.contours[c].points[i]
                p.point = convert(p.point)
                p.inHandle = p.inHandle.map(convert)
                p.outHandle = p.outHandle.map(convert)
                result.contours[c].points[i] = p
            }
        }
        return result
    }
}

// MARK: - Curve math

enum Bezier {
    static func point(_ p0: CGPoint, _ c1: CGPoint, _ c2: CGPoint, _ p1: CGPoint, _ t: CGFloat) -> CGPoint {
        let u: CGFloat = 1 - t
        let a: CGFloat = u * u * u
        let b: CGFloat = 3 * u * u * t
        let c: CGFloat = 3 * u * t * t
        let d: CGFloat = t * t * t
        let x: CGFloat = a * p0.x + b * c1.x + c * c2.x + d * p1.x
        let y: CGFloat = a * p0.y + b * c1.y + c * c2.y + d * p1.y
        return CGPoint(x: x, y: y)
    }

    static func lerp(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }
}
