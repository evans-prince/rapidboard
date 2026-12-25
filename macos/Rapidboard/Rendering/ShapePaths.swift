import AppKit

/// Outlines for the shape library, drawn to fill a rect.
enum ShapePaths {
    /// The outline of a shape item, including library shapes, custom corner radii and bubble tails.
    static func path(for item: BoardItem) -> CGPath {
        let rect = item.frame
        if let outline = item.outline {
            return outline.path(in: rect)
        }
        if let library = item.libraryShape {
            return ShapeLibrary.path(for: library, in: rect)
        }
        let kind = item.shape ?? .rectangle
        if kind == .roundedRectangle, let fraction = item.cornerRadius {
            let radius: CGFloat = max(0, min(1, fraction)) * min(rect.width, rect.height) / 2
            return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        }
        if kind == .speechBubble, let tail = item.tail {
            return speechBubble(in: rect, tail: tail)
        }
        if let count = item.points, item.hasAdjustablePoints {
            let n: Int = max(3, min(40, count))
            if kind == .star {
                return star(in: rect, points: n, innerRatio: 0.42)
            }
            var start: CGFloat = 0
            if n % 2 == 1 {
                start = -CGFloat.pi / 2
            } else if n % 4 == 0 {
                start = CGFloat.pi / CGFloat(n)
            }
            return regularPolygon(in: rect, sides: n, startAngle: start)
        }
        return path(for: kind, in: rect)
    }

    /// Default corner radius of a rounded rectangle, as a fraction of half its shorter side.
    static let defaultCornerFraction: CGFloat = 0.36

    /// Default tail tip of a speech bubble, in fractions of the frame.
    static let defaultTail = CGPoint(x: 0.18, y: 1.0)

    /// A speech bubble whose body fills the frame and whose tail points at `tail`
    /// (fractions of the frame, usually outside it).
    static func speechBubble(in rect: CGRect, tail: CGPoint) -> CGPath {
        let tip = CGPoint(x: rect.minX + tail.x * rect.width, y: rect.minY + tail.y * rect.height)
        let center = rect.center
        let rx: CGFloat = max(1, rect.width / 2)
        let ry: CGFloat = max(1, rect.height / 2)
        // The tail leaves the body around the direction of the tip (as an angle on the ellipse).
        let angle: CGFloat = atan2((tip.y - center.y) / ry, (tip.x - center.x) / rx)
        let spread: CGFloat = 0.3
        let start: CGFloat = angle + spread
        let end: CGFloat = angle - spread + 2 * .pi
        let transform = CGAffineTransform(translationX: center.x, y: center.y).scaledBy(x: rx, y: ry)
        let path = CGMutablePath()
        let first = CGPoint(x: center.x + cos(start) * rx, y: center.y + sin(start) * ry)
        path.move(to: first)
        path.addArc(center: .zero, radius: 1, startAngle: start, endAngle: end, clockwise: false, transform: transform)
        path.addLine(to: tip)
        path.closeSubpath()
        return path
    }

    static func path(for kind: ShapeKind, in rect: CGRect) -> CGPath {
        switch kind {
        case .rectangle:
            return CGPath(rect: rect, transform: nil)
        case .roundedRectangle:
            let radius = min(rect.width, rect.height) * 0.18
            return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        case .oval:
            return CGPath(ellipseIn: rect, transform: nil)
        case .diamond:
            return polygon([
                CGPoint(x: rect.midX, y: rect.minY),
                CGPoint(x: rect.maxX, y: rect.midY),
                CGPoint(x: rect.midX, y: rect.maxY),
                CGPoint(x: rect.minX, y: rect.midY)
            ])
        case .triangle:
            return polygon([
                CGPoint(x: rect.midX, y: rect.minY),
                CGPoint(x: rect.maxX, y: rect.maxY),
                CGPoint(x: rect.minX, y: rect.maxY)
            ])
        case .star:
            return star(in: rect, points: 5, innerRatio: 0.42)
        case .pentagon:
            return regularPolygon(in: rect, sides: 5, startAngle: -.pi / 2)
        case .hexagon:
            return regularPolygon(in: rect, sides: 6, startAngle: 0)
        case .speechBubble:
            return speechBubble(in: rect)
        case .rightTriangle:
            return polygon([CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY),
                            CGPoint(x: rect.minX, y: rect.maxY)])
        case .parallelogram:
            let o = rect.width * 0.2
            return polygon([CGPoint(x: rect.minX + o, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
                            CGPoint(x: rect.maxX - o, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)])
        case .trapezoid:
            let o = rect.width * 0.2
            return polygon([CGPoint(x: rect.minX + o, y: rect.minY), CGPoint(x: rect.maxX - o, y: rect.minY),
                            CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)])
        case .octagon:
            return regularPolygon(in: rect, sides: 8, startAngle: .pi / 8)
        case .capsule:
            let radius = min(rect.width, rect.height) / 2
            return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        case .arrowLeft:
            return mirrored(path(for: .blockArrow, in: rect), in: rect, horizontally: true)
        case .arrowUp:
            return normalized([(0.3, 1), (0.3, 0.4), (0, 0.4), (0.5, 0), (1, 0.4), (0.7, 0.4), (0.7, 1)], in: rect)
        case .arrowDown:
            return mirrored(path(for: .arrowUp, in: rect), in: rect, horizontally: false)
        case .doubleArrow:
            return normalized([(0, 0.5), (0.25, 0), (0.25, 0.3), (0.75, 0.3), (0.75, 0), (1, 0.5),
                               (0.75, 1), (0.75, 0.7), (0.25, 0.7), (0.25, 1)], in: rect)
        case .chevron:
            return normalized([(0, 0), (0.65, 0), (1, 0.5), (0.65, 1), (0, 1), (0.35, 0.5)], in: rect)
        case .plus:
            let a: CGFloat = 1.0 / 3, b: CGFloat = 2.0 / 3
            return normalized([(a, 0), (b, 0), (b, a), (1, a), (1, b), (b, b), (b, 1), (a, 1), (a, b), (0, b), (0, a), (a, a)],
                              in: rect)
        case .lightning:
            return normalized([(0.6, 0), (0.15, 0.56), (0.45, 0.56), (0.35, 1), (0.85, 0.42), (0.55, 0.42), (0.75, 0)],
                              in: rect)
        case .heart:
            return curves(start: (0.5, 0.3), [
                ((0.5, 0.05), (0.0, 0.0), (0.0, 0.35)),
                ((0.0, 0.6), (0.35, 0.75), (0.5, 1.0)),
                ((0.65, 0.75), (1.0, 0.6), (1.0, 0.35)),
                ((1.0, 0.0), (0.5, 0.05), (0.5, 0.3))
            ], in: rect)
        case .cloud:
            return curves(start: (0.25, 0.9), [
                ((0.03, 0.9), (-0.02, 0.6), (0.16, 0.52)),
                ((0.06, 0.28), (0.28, 0.14), (0.42, 0.26)),
                ((0.48, 0.02), (0.8, 0.04), (0.78, 0.32)),
                ((0.98, 0.28), (1.06, 0.6), (0.86, 0.68)),
                ((0.96, 0.9), (0.8, 0.94), (0.72, 0.9))
            ], in: rect)
        case .document:
            let path = CGMutablePath()
            let wave = rect.height * 0.12
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - wave))
            path.addCurve(to: CGPoint(x: rect.minX, y: rect.maxY - wave),
                          control1: CGPoint(x: rect.maxX - rect.width * 0.3, y: rect.maxY + wave),
                          control2: CGPoint(x: rect.minX + rect.width * 0.3, y: rect.maxY - wave * 3))
            path.closeSubpath()
            return path
        case .cylinder:
            return cylinder(in: rect)
        case .blockArrow:
            let w = rect.width, h = rect.height
            return polygon([
                CGPoint(x: rect.minX, y: rect.minY + h * 0.3),
                CGPoint(x: rect.minX + w * 0.6, y: rect.minY + h * 0.3),
                CGPoint(x: rect.minX + w * 0.6, y: rect.minY),
                CGPoint(x: rect.maxX, y: rect.midY),
                CGPoint(x: rect.minX + w * 0.6, y: rect.maxY),
                CGPoint(x: rect.minX + w * 0.6, y: rect.minY + h * 0.7),
                CGPoint(x: rect.minX, y: rect.minY + h * 0.7)
            ])
        }
    }

    /// The area inside a shape where its text sits.
    static func textRect(for kind: ShapeKind, in rect: CGRect) -> CGRect {
        let w = rect.width, h = rect.height
        switch kind {
        case .rectangle, .roundedRectangle:
            return rect.insetBy(dx: 10, dy: 8)
        case .oval, .diamond:
            return rect.insetBy(dx: w * 0.17, dy: h * 0.17)
        case .triangle:
            return CGRect(x: rect.minX + w * 0.25, y: rect.minY + h * 0.45, width: w * 0.5, height: h * 0.5)
        case .star:
            return rect.insetBy(dx: w * 0.3, dy: h * 0.3)
        case .pentagon, .hexagon:
            return rect.insetBy(dx: w * 0.16, dy: h * 0.16)
        case .speechBubble:
            return CGRect(x: rect.minX + 10, y: rect.minY + 8, width: w - 20, height: h * 0.78 - 16)
        case .blockArrow:
            return CGRect(x: rect.minX + 8, y: rect.minY + h * 0.3, width: w * 0.6, height: h * 0.4)
        case .arrowLeft:
            return CGRect(x: rect.minX + w * 0.4, y: rect.minY + h * 0.3, width: w * 0.6 - 8, height: h * 0.4)
        case .arrowUp, .arrowDown:
            return CGRect(x: rect.minX + w * 0.3, y: rect.minY + h * 0.3, width: w * 0.4, height: h * 0.4)
        case .doubleArrow:
            return CGRect(x: rect.minX + w * 0.25, y: rect.minY + h * 0.3, width: w * 0.5, height: h * 0.4)
        case .rightTriangle:
            return CGRect(x: rect.minX + 6, y: rect.minY + h * 0.5, width: w * 0.5, height: h * 0.45)
        case .parallelogram, .trapezoid:
            return rect.insetBy(dx: w * 0.22, dy: 8)
        case .octagon, .heart, .cloud:
            return rect.insetBy(dx: w * 0.2, dy: h * 0.22)
        case .capsule:
            return rect.insetBy(dx: min(w, h) * 0.4, dy: 6)
        case .chevron:
            return rect.insetBy(dx: w * 0.3, dy: h * 0.2)
        case .plus:
            return rect.insetBy(dx: w / 3, dy: h / 3)
        case .lightning:
            return rect.insetBy(dx: w * 0.3, dy: h * 0.35)
        case .document:
            return CGRect(x: rect.minX + 10, y: rect.minY + 8, width: w - 20, height: h * 0.8 - 12)
        case .cylinder:
            let rim = min(rect.height * 0.25, rect.width * 0.3)
            return CGRect(x: rect.minX + 8, y: rect.minY + rim + 4, width: w - 16, height: h - rim * 1.5 - 8)
        }
    }

    /// A polygon from points given as fractions (0...1) of the rect.
    private static func normalized(_ points: [(CGFloat, CGFloat)], in rect: CGRect) -> CGPath {
        polygon(points.map { CGPoint(x: rect.minX + $0.0 * rect.width, y: rect.minY + $0.1 * rect.height) })
    }

    /// A closed path of cubic curves, with points given as fractions of the rect.
    private static func curves(start: (CGFloat, CGFloat),
                               _ segments: [((CGFloat, CGFloat), (CGFloat, CGFloat), (CGFloat, CGFloat))],
                               in rect: CGRect) -> CGPath {
        func p(_ v: (CGFloat, CGFloat)) -> CGPoint {
            CGPoint(x: rect.minX + v.0 * rect.width, y: rect.minY + v.1 * rect.height)
        }
        let path = CGMutablePath()
        path.move(to: p(start))
        for segment in segments {
            path.addCurve(to: p(segment.2), control1: p(segment.0), control2: p(segment.1))
        }
        path.closeSubpath()
        return path
    }

    private static func mirrored(_ path: CGPath, in rect: CGRect, horizontally: Bool) -> CGPath {
        var transform = horizontally
            ? CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: rect.minX + rect.maxX, ty: 0)
            : CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: rect.minY + rect.maxY)
        return path.copy(using: &transform) ?? path
    }

    private static func cylinder(in rect: CGRect) -> CGPath {
        let k: CGFloat = 0.5523
        let rx = rect.width / 2
        let ry = min(rect.height * 0.25, rect.width * 0.3) / 2
        let midX = rect.midX
        let path = CGMutablePath()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + ry))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - ry))
        path.addCurve(to: CGPoint(x: midX, y: rect.maxY),
                      control1: CGPoint(x: rect.minX, y: rect.maxY - ry + ry * k),
                      control2: CGPoint(x: midX - rx * k, y: rect.maxY))
        path.addCurve(to: CGPoint(x: rect.maxX, y: rect.maxY - ry),
                      control1: CGPoint(x: midX + rx * k, y: rect.maxY),
                      control2: CGPoint(x: rect.maxX, y: rect.maxY - ry + ry * k))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + ry))
        path.addCurve(to: CGPoint(x: midX, y: rect.minY),
                      control1: CGPoint(x: rect.maxX, y: rect.minY + ry - ry * k),
                      control2: CGPoint(x: midX + rx * k, y: rect.minY))
        path.addCurve(to: CGPoint(x: rect.minX, y: rect.minY + ry),
                      control1: CGPoint(x: midX - rx * k, y: rect.minY),
                      control2: CGPoint(x: rect.minX, y: rect.minY + ry - ry * k))
        path.closeSubpath()
        // The front rim of the top.
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + ry))
        path.addCurve(to: CGPoint(x: midX, y: rect.minY + ry * 2),
                      control1: CGPoint(x: rect.minX, y: rect.minY + ry + ry * k),
                      control2: CGPoint(x: midX - rx * k, y: rect.minY + ry * 2))
        path.addCurve(to: CGPoint(x: rect.maxX, y: rect.minY + ry),
                      control1: CGPoint(x: midX + rx * k, y: rect.minY + ry * 2),
                      control2: CGPoint(x: rect.maxX, y: rect.minY + ry + ry * k))
        return path
    }

    /// A small picture of a shape for menus and the shape picker.
    static func icon(for kind: ShapeKind, size: CGFloat = 18) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { bounds in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let rect = bounds.insetBy(dx: 1.5, dy: 1.5)
            ctx.addPath(path(for: kind, in: rect))
            ctx.setStrokeColor(NSColor.black.cgColor)
            ctx.setLineWidth(1.3)
            ctx.setLineJoin(.round)
            ctx.strokePath()
            return true
        }
        image.isTemplate = true
        return image
    }

    /// A solid picture of the shape, for the shape picker's tiles.
    static func filledIcon(for kind: ShapeKind, size: CGFloat, color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: true) { bounds in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            var rect = bounds.insetBy(dx: 2, dy: 2)
            let natural = kind.defaultSize
            if natural.width > 0, natural.height > 0 {
                // Keep the shape's usual proportions inside the square.
                let scale: CGFloat = min(rect.width / natural.width, rect.height / natural.height)
                let fitted = CGSize(width: natural.width * scale, height: natural.height * scale)
                rect = CGRect(center: bounds.center, size: fitted)
            }
            ctx.addPath(path(for: kind, in: rect))
            ctx.setFillColor(color.cgColor)
            ctx.fillPath()
            return true
        }
    }

    /// A filled square, for the shape picker's Square tile.
    static func squareIcon(size: CGFloat, color: NSColor, rounded: Bool = false) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: true) { bounds in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let side: CGFloat = bounds.width * 0.78
            let square = CGRect(center: bounds.center, size: CGSize(width: side, height: side))
            let radius: CGFloat = rounded ? side * defaultCornerFraction / 2 : 0
            ctx.addPath(CGPath(roundedRect: square, cornerWidth: radius, cornerHeight: radius, transform: nil))
            ctx.setFillColor(color.cgColor)
            ctx.fillPath()
            return true
        }
    }

    /// Pictures of a straight line, an arrow and a curve, for the shape picker.
    static func lineIcon(style: ConnectorStyle, arrow: Bool, size: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: true) { bounds in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let inset: CGFloat = size * 0.12
            let start = CGPoint(x: bounds.minX + inset, y: bounds.maxY - inset)
            let end = CGPoint(x: bounds.maxX - inset, y: bounds.minY + inset)
            let color = NSColor.labelColor.cgColor
            ctx.setStrokeColor(color)
            ctx.setFillColor(color)
            ctx.setLineWidth(1.5)
            ctx.setLineCap(.round)
            ctx.move(to: start)
            if style == .curved {
                ctx.addQuadCurve(to: end, control: CGPoint(x: start.x, y: end.y))
            } else {
                ctx.addLine(to: end)
            }
            ctx.strokePath()
            if arrow {
                let length: CGFloat = size * 0.16
                let back = CGPoint(x: end.x - length * 0.707, y: end.y + length * 0.707)
                let side1 = CGPoint(x: back.x - length * 0.3, y: back.y - length * 0.3)
                let side2 = CGPoint(x: back.x + length * 0.3, y: back.y + length * 0.3)
                ctx.move(to: end)
                ctx.addLine(to: side1)
                ctx.addLine(to: side2)
                ctx.closePath()
                ctx.fillPath()
            }
            if style == .curved {
                // The curve's handles, as on a selected line.
                let dotSize = CGSize(width: 5, height: 5)
                ctx.setFillColor(NSColor.systemBlue.cgColor)
                ctx.fillEllipse(in: CGRect(center: start, size: dotSize))
                ctx.fillEllipse(in: CGRect(center: end, size: dotSize))
            }
            return true
        }
    }

    private static func polygon(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points)
        path.closeSubpath()
        return path
    }

    private static func regularPolygon(in rect: CGRect, sides: Int, startAngle: CGFloat) -> CGPath {
        let c = rect.center
        let rx = rect.width / 2, ry = rect.height / 2
        let points = (0..<sides).map { i -> CGPoint in
            let angle = startAngle + CGFloat(i) * 2 * .pi / CGFloat(sides)
            return CGPoint(x: c.x + rx * cos(angle), y: c.y + ry * sin(angle))
        }
        return polygon(points)
    }

    private static func star(in rect: CGRect, points: Int, innerRatio: CGFloat) -> CGPath {
        let c = rect.center
        let rx = rect.width / 2, ry = rect.height / 2
        var vertices: [CGPoint] = []
        for i in 0..<(points * 2) {
            let angle = -CGFloat.pi / 2 + CGFloat(i) * .pi / CGFloat(points)
            let ratio: CGFloat = i.isMultiple(of: 2) ? 1 : innerRatio
            vertices.append(CGPoint(x: c.x + rx * ratio * cos(angle), y: c.y + ry * ratio * sin(angle)))
        }
        return polygon(vertices)
    }

    private static func speechBubble(in rect: CGRect) -> CGPath {
        let w = rect.width
        let bodyBottom = rect.minY + rect.height * 0.78
        let radius = min(w, bodyBottom - rect.minY) * 0.2
        let path = CGMutablePath()
        path.move(to: CGPoint(x: rect.minX + radius, y: rect.minY))
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY),
                    tangent2End: CGPoint(x: rect.maxX, y: bodyBottom), radius: radius)
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: bodyBottom),
                    tangent2End: CGPoint(x: rect.minX, y: bodyBottom), radius: radius)
        path.addLine(to: CGPoint(x: rect.minX + w * 0.42, y: bodyBottom))
        path.addLine(to: CGPoint(x: rect.minX + w * 0.18, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + w * 0.24, y: bodyBottom))
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: bodyBottom),
                    tangent2End: CGPoint(x: rect.minX, y: rect.minY), radius: radius)
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY),
                    tangent2End: CGPoint(x: rect.maxX, y: rect.minY), radius: radius)
        path.closeSubpath()
        return path
    }
}
