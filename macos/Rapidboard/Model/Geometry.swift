import CoreGraphics
import Foundation

// MARK: - Point math

extension CGPoint {
    static func + (lhs: CGPoint, rhs: CGPoint) -> CGPoint {
        CGPoint(x: lhs.x + rhs.x, y: lhs.y + rhs.y)
    }

    static func - (lhs: CGPoint, rhs: CGPoint) -> CGPoint {
        CGPoint(x: lhs.x - rhs.x, y: lhs.y - rhs.y)
    }

    static func * (lhs: CGPoint, rhs: CGFloat) -> CGPoint {
        CGPoint(x: lhs.x * rhs, y: lhs.y * rhs)
    }

    static func / (lhs: CGPoint, rhs: CGFloat) -> CGPoint {
        CGPoint(x: lhs.x / rhs, y: lhs.y / rhs)
    }

    var length: CGFloat { hypot(x, y) }

    func distance(to other: CGPoint) -> CGFloat {
        hypot(other.x - x, other.y - y)
    }

    /// Unit vector in the same direction, or zero when the point is the origin.
    var normalized: CGPoint {
        let len = length
        guard len > 0.000_1 else { return .zero }
        return CGPoint(x: x / len, y: y / len)
    }

    /// Rotates the point around `center`. With the board's y-down coordinates a
    /// positive angle turns clockwise on screen.
    func rotated(by angle: CGFloat, around center: CGPoint) -> CGPoint {
        guard angle != 0 else { return self }
        let dx = x - center.x
        let dy = y - center.y
        let c = cos(angle)
        let s = sin(angle)
        return CGPoint(x: center.x + dx * c - dy * s, y: center.y + dx * s + dy * c)
    }
}

// MARK: - Rect helpers

extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }

    init(center: CGPoint, size: CGSize) {
        self.init(x: center.x - size.width / 2, y: center.y - size.height / 2,
                  width: size.width, height: size.height)
    }

    /// Rectangle spanning two points in any order.
    static func spanning(_ a: CGPoint, _ b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    /// The four corners after rotating the rect around its center
    /// (top-left, top-right, bottom-right, bottom-left).
    func rotatedCorners(_ angle: CGFloat) -> [CGPoint] {
        let c = center
        return [
            CGPoint(x: minX, y: minY),
            CGPoint(x: maxX, y: minY),
            CGPoint(x: maxX, y: maxY),
            CGPoint(x: minX, y: maxY)
        ].map { $0.rotated(by: angle, around: c) }
    }

    /// Axis-aligned bounds of the rect after rotation around its center.
    func rotatedBounds(_ angle: CGFloat) -> CGRect {
        guard angle != 0 else { return self }
        return CGRect.bounding(rotatedCorners(angle)) ?? self
    }

    /// Smallest rect containing all points, or nil for an empty list.
    static func bounding(_ points: [CGPoint]) -> CGRect? {
        guard let first = points.first else { return nil }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for p in points.dropFirst() {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

extension Sequence where Element == CGRect {
    /// Union of all rects, or nil for an empty sequence.
    var unionRect: CGRect? {
        var result: CGRect?
        for r in self {
            result = result.map { $0.union(r) } ?? r
        }
        return result
    }
}

/// Shortest distance from `p` to the segment `a`–`b`.
func distance(from p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
    let ab = b - a
    let lengthSquared = ab.x * ab.x + ab.y * ab.y
    guard lengthSquared > 0.000_1 else { return p.distance(to: a) }
    var t = ((p.x - a.x) * ab.x + (p.y - a.y) * ab.y) / lengthSquared
    t = max(0, min(1, t))
    let projection = CGPoint(x: a.x + ab.x * t, y: a.y + ab.y * t)
    return p.distance(to: projection)
}

/// Shortest distance from `p` to a polyline.
func distance(from p: CGPoint, toPolyline points: [CGPoint]) -> CGFloat {
    guard points.count > 1 else { return points.first.map { p.distance(to: $0) } ?? .greatestFiniteMagnitude }
    var best = CGFloat.greatestFiniteMagnitude
    for i in 1..<points.count {
        best = min(best, distance(from: p, toSegment: points[i - 1], points[i]))
    }
    return best
}
