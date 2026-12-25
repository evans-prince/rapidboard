import AppKit

/// Draws ink strokes with the look of each drawing tool. Mice and trackpads give
/// no pressure, so the looks come from the stroke's shape and a little texture.
/// Texture uses a random generator seeded from the stroke itself, so a stroke
/// looks the same every time it is drawn and in exports.
enum InkRenderer {
    static func draw(points: [CGPoint], color: RGBA, width: CGFloat, brush: InkBrush, in ctx: CGContext) {
        guard let first = points.first else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        if points.count == 1 {
            let dot = CGRect(center: first, size: CGSize(width: width, height: width))
            let alpha: Double = brush == .highlighter ? 0.45 : color.a
            ctx.setFillColor(color.withAlpha(alpha).cgColor)
            ctx.fillEllipse(in: dot)
            return
        }
        switch brush {
        case .highlighter:
            ctx.setBlendMode(.multiply)
            stroke(smoothPath(points), color: color.withAlpha(0.45), width: width, cap: .square, in: ctx)
        case .monoline:
            stroke(smoothPath(points), color: color, width: width, cap: .round, in: ctx)
        case .pen:
            drawTapered(points, color: color, width: width, in: ctx)
        case .marker:
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            stroke(smoothPath(points), color: color, width: width, cap: .round, in: ctx)
            ctx.endTransparencyLayer()
        case .pencil:
            drawPencil(points, color: color, width: width, in: ctx)
        case .crayon:
            drawCrayon(points, color: color, width: width, in: ctx)
        case .fountainPen:
            drawFountainPen(points, color: color, width: width, in: ctx)
        case .watercolor:
            drawWatercolor(points, color: color, width: width, in: ctx)
        }
    }

    // MARK: Paths

    /// Quadratic curves through the midpoints give a smooth line.
    static func smoothPath(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }
        path.move(to: first)
        if points.count == 2 {
            path.addLine(to: points[1])
        } else if points.count > 2 {
            for i in 1..<(points.count - 1) {
                let next = points[i + 1]
                let mid = CGPoint(x: (points[i].x + next.x) / 2, y: (points[i].y + next.y) / 2)
                path.addQuadCurve(to: mid, control: points[i])
            }
            path.addLine(to: points[points.count - 1])
        }
        return path
    }

    private static func stroke(_ path: CGPath, color: RGBA, width: CGFloat, cap: CGLineCap, in ctx: CGContext) {
        ctx.addPath(path)
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(width)
        ctx.setLineCap(cap)
        ctx.setLineJoin(.round)
        ctx.strokePath()
    }

    /// Draws each segment with its own width, inside one layer so overlaps don't darken.
    private static func drawVariable(_ points: [CGPoint], color: RGBA, in ctx: CGContext,
                                     width: (Int) -> CGFloat) {
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        ctx.setStrokeColor(color.withAlpha(1).cgColor)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        for i in 0..<(points.count - 1) {
            ctx.setLineWidth(max(0.4, width(i)))
            ctx.move(to: points[i])
            ctx.addLine(to: points[i + 1])
            ctx.strokePath()
        }
        ctx.endTransparencyLayer()
    }

    /// Distance along the stroke at each point.
    private static func distances(_ points: [CGPoint]) -> [CGFloat] {
        var result: [CGFloat] = [0]
        result.reserveCapacity(points.count)
        var total: CGFloat = 0
        for i in 1..<points.count {
            total += points[i - 1].distance(to: points[i])
            result.append(total)
        }
        return result
    }

    // MARK: Tools

    /// Pen: full width in the middle, thinning at both ends.
    private static func drawTapered(_ points: [CGPoint], color: RGBA, width: CGFloat, in ctx: CGContext) {
        let along = distances(points)
        let total: CGFloat = along.last ?? 0
        let taper: CGFloat = min(total / 3, width * 6)
        ctx.setAlpha(CGFloat(color.a))
        drawVariable(points, color: color, in: ctx) { i in
            guard taper > 0 else { return width }
            let d: CGFloat = min(along[i], total - along[i])
            let t: CGFloat = min(1, d / taper)
            return width * (0.35 + 0.65 * t)
        }
    }

    /// Fountain pen: a flat nib held at an angle, so the line is thick one way and thin the other.
    private static func drawFountainPen(_ points: [CGPoint], color: RGBA, width: CGFloat, in ctx: CGContext) {
        let nib: CGFloat = .pi / 4
        ctx.setAlpha(CGFloat(color.a))
        drawVariable(points, color: color, in: ctx) { i in
            let a = points[i]
            let b = points[i + 1]
            let direction: CGFloat = atan2(b.y - a.y, b.x - a.x)
            let factor: CGFloat = abs(sin(direction - nib))
            return width * (0.25 + 0.9 * factor)
        }
    }

    /// Pencil: a thin, slightly grainy gray-ish line made of a few faint passes.
    private static func drawPencil(_ points: [CGPoint], color: RGBA, width: CGFloat, in ctx: CGContext) {
        var random = SeededRandom(seed: seed(for: points))
        let path = smoothPath(points)
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        stroke(path, color: color.withAlpha(0.55), width: width, cap: .round, in: ctx)
        for _ in 0..<3 {
            let dx: CGFloat = random.next(in: -0.35...0.35) * width
            let dy: CGFloat = random.next(in: -0.35...0.35) * width
            var shift = CGAffineTransform(translationX: dx, y: dy)
            if let moved = path.copy(using: &shift) {
                stroke(moved, color: color.withAlpha(0.25), width: width * 0.6, cap: .round, in: ctx)
            }
        }
        ctx.endTransparencyLayer()
    }

    /// Crayon: a broad, waxy line with speckles where the paper shows through.
    private static func drawCrayon(_ points: [CGPoint], color: RGBA, width: CGFloat, in ctx: CGContext) {
        var random = SeededRandom(seed: seed(for: points))
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        stroke(smoothPath(points), color: color.withAlpha(0.55), width: width * 0.8, cap: .round, in: ctx)
        let step: CGFloat = max(1, width / 5)
        let samples = resample(points, step: step)
        let speck: CGFloat = max(0.8, width / 9)
        for p in samples {
            for _ in 0..<5 {
                let ox: CGFloat = random.next(in: -0.5...0.5) * width
                let oy: CGFloat = random.next(in: -0.5...0.5) * width
                let alpha: CGFloat = random.next(in: 0.25...0.9)
                ctx.setFillColor(color.withAlpha(Double(alpha)).cgColor)
                let size: CGFloat = speck * random.next(in: 0.6...1.6)
                ctx.fill(CGRect(x: p.x + ox - size / 2, y: p.y + oy - size / 2, width: size, height: size))
            }
        }
        ctx.endTransparencyLayer()
    }

    /// Watercolor: soft, see-through and a little darker at the edges.
    private static func drawWatercolor(_ points: [CGPoint], color: RGBA, width: CGFloat, in ctx: CGContext) {
        let path = smoothPath(points)
        ctx.setAlpha(0.55)
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        ctx.setShadow(offset: .zero, blur: width * 0.35, color: color.withAlpha(0.9).cgColor)
        stroke(path, color: color.withAlpha(0.8), width: width, cap: .round, in: ctx)
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        stroke(path, color: color.withAlpha(0.35), width: width * 0.55, cap: .round, in: ctx)
        ctx.endTransparencyLayer()
    }

    // MARK: Helpers

    /// Points spaced `step` apart along the stroke.
    private static func resample(_ points: [CGPoint], step: CGFloat) -> [CGPoint] {
        guard var previous = points.first else { return [] }
        var result: [CGPoint] = [previous]
        var carry: CGFloat = 0
        for point in points.dropFirst() {
            var segment: CGFloat = previous.distance(to: point)
            var start = previous
            while carry + segment >= step, segment > 0 {
                let t: CGFloat = (step - carry) / segment
                let next = CGPoint(x: start.x + (point.x - start.x) * t, y: start.y + (point.y - start.y) * t)
                result.append(next)
                segment -= (step - carry)
                start = next
                carry = 0
            }
            carry += segment
            previous = point
        }
        return result
    }

    private static func seed(for points: [CGPoint]) -> UInt64 {
        var value: UInt64 = 0x9E37_79B9_7F4A_7C15
        for p in points.prefix(8) {
            let x = UInt64(bitPattern: Int64(p.x * 100))
            let y = UInt64(bitPattern: Int64(p.y * 100))
            value = (value ^ x &* 0xBF58_476D_1CE4_E5B9) &+ (y &* 0x94D0_49BB_1331_11EB)
        }
        return value | 1
    }
}

/// A small, repeatable random number generator (SplitMix64).
private struct SeededRandom {
    var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func nextUInt64() -> UInt64 {
        state = state &+ 0x9E37_79B9_7F4A_7C15
        var z: UInt64 = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func next(in range: ClosedRange<CGFloat>) -> CGFloat {
        let unit: CGFloat = CGFloat(nextUInt64() >> 11) / CGFloat(UInt64(1) << 53)
        return range.lowerBound + (range.upperBound - range.lowerBound) * unit
    }
}
