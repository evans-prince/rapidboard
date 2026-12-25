import CoreGraphics
import Foundation

/// Turns the `d` attribute of an SVG path into a CGPath. Supports every path
/// command (M L H V C S Q T A Z, absolute and relative). Used for shapes from
/// the shape library, which are stored as SVG path data so other apps can draw them too.
enum SVGPath {
    /// Writes a CGPath as SVG path data (absolute M, L, Q, C and Z commands),
    /// used to store combined and split shapes in board files.
    static func string(from path: CGPath) -> String {
        var parts: [String] = []
        func n(_ value: CGFloat) -> String {
            let rounded: Double = (Double(value) * 100).rounded() / 100
            if rounded == rounded.rounded() { return String(Int(rounded)) }
            return String(rounded)
        }
        func p(_ point: CGPoint) -> String { n(point.x) + " " + n(point.y) }
        path.applyWithBlock { element in
            let e = element.pointee
            switch e.type {
            case .moveToPoint:
                parts.append("M" + p(e.points[0]))
            case .addLineToPoint:
                parts.append("L" + p(e.points[0]))
            case .addQuadCurveToPoint:
                parts.append("Q" + p(e.points[0]) + " " + p(e.points[1]))
            case .addCurveToPoint:
                parts.append("C" + p(e.points[0]) + " " + p(e.points[1]) + " " + p(e.points[2]))
            case .closeSubpath:
                parts.append("Z")
            @unknown default:
                break
            }
        }
        return parts.joined(separator: " ")
    }

    static func cgPath(from paths: [String]) -> CGPath {
        let result = CGMutablePath()
        for d in paths {
            var parser = Parser(d)
            parser.run(into: result)
        }
        return result
    }

    private struct Parser {
        let chars: [Character]
        var index = 0

        var current = CGPoint.zero
        var subpathStart = CGPoint.zero
        /// Second control point of the last curve, for S and T.
        var lastCubicControl: CGPoint?
        var lastQuadControl: CGPoint?

        init(_ d: String) {
            chars = Array(d)
        }

        mutating func run(into path: CGMutablePath) {
            var command: Character = " "
            while true {
                skipSeparators()
                guard index < chars.count else { return }
                let c = chars[index]
                if c.isLetter {
                    command = c
                    index += 1
                } else if command == " " || command == "Z" || command == "z" {
                    return  // Numbers with no command to use them: not valid path data.
                }
                if !perform(command, into: path) { return }
                // After a move, further coordinate pairs are lines.
                if command == "M" { command = "L" }
                if command == "m" { command = "l" }
            }
        }

        /// Runs one command with its numbers. Returns false when the data is malformed.
        private mutating func perform(_ command: Character, into path: CGMutablePath) -> Bool {
            let relative = command.isLowercase
            let base: CGPoint = relative ? current : .zero
            switch command.uppercased() {
            case "M":
                guard let p = point() else { return false }
                let target = CGPoint(x: base.x + p.x, y: base.y + p.y)
                path.move(to: target)
                current = target
                subpathStart = target
                clearControls()
            case "L":
                guard let p = point() else { return false }
                let target = CGPoint(x: base.x + p.x, y: base.y + p.y)
                addLine(to: target, in: path)
            case "H":
                guard let x = number() else { return false }
                let target = CGPoint(x: relative ? current.x + x : x, y: current.y)
                addLine(to: target, in: path)
            case "V":
                guard let y = number() else { return false }
                let target = CGPoint(x: current.x, y: relative ? current.y + y : y)
                addLine(to: target, in: path)
            case "C":
                guard let a = point(), let b = point(), let p = point() else { return false }
                let c1 = CGPoint(x: base.x + a.x, y: base.y + a.y)
                let c2 = CGPoint(x: base.x + b.x, y: base.y + b.y)
                let target = CGPoint(x: base.x + p.x, y: base.y + p.y)
                addCurve(to: target, c1, c2, in: path)
            case "S":
                guard let b = point(), let p = point() else { return false }
                let c1 = reflected(lastCubicControl)
                let c2 = CGPoint(x: base.x + b.x, y: base.y + b.y)
                let target = CGPoint(x: base.x + p.x, y: base.y + p.y)
                addCurve(to: target, c1, c2, in: path)
            case "Q":
                guard let a = point(), let p = point() else { return false }
                let control = CGPoint(x: base.x + a.x, y: base.y + a.y)
                let target = CGPoint(x: base.x + p.x, y: base.y + p.y)
                addQuad(to: target, control, in: path)
            case "T":
                guard let p = point() else { return false }
                let control = reflected(lastQuadControl)
                let target = CGPoint(x: base.x + p.x, y: base.y + p.y)
                addQuad(to: target, control, in: path)
            case "A":
                guard let rx = number(), let ry = number(), let angle = number(),
                      let large = flag(), let sweep = flag(), let p = point() else { return false }
                let target = CGPoint(x: base.x + p.x, y: base.y + p.y)
                addArc(to: target, rx: rx, ry: ry, angle: angle, largeArc: large, sweep: sweep, in: path)
            case "Z":
                path.closeSubpath()
                current = subpathStart
                clearControls()
            default:
                return false
            }
            return true
        }

        // MARK: Drawing

        private mutating func clearControls() {
            lastCubicControl = nil
            lastQuadControl = nil
        }

        private func reflected(_ control: CGPoint?) -> CGPoint {
            guard let control else { return current }
            return CGPoint(x: 2 * current.x - control.x, y: 2 * current.y - control.y)
        }

        private mutating func addLine(to target: CGPoint, in path: CGMutablePath) {
            path.addLine(to: target)
            current = target
            clearControls()
        }

        private mutating func addCurve(to target: CGPoint, _ c1: CGPoint, _ c2: CGPoint, in path: CGMutablePath) {
            path.addCurve(to: target, control1: c1, control2: c2)
            current = target
            lastCubicControl = c2
            lastQuadControl = nil
        }

        private mutating func addQuad(to target: CGPoint, _ control: CGPoint, in path: CGMutablePath) {
            path.addQuadCurve(to: target, control: control)
            current = target
            lastQuadControl = control
            lastCubicControl = nil
        }

        /// SVG's endpoint arc, converted to cubic curves (see the SVG spec, appendix B.2.4).
        private mutating func addArc(to target: CGPoint, rx rxIn: CGFloat, ry ryIn: CGFloat, angle: CGFloat,
                                     largeArc: Bool, sweep: Bool, in path: CGMutablePath) {
            let start = current
            var rx = abs(rxIn)
            var ry = abs(ryIn)
            if rx == 0 || ry == 0 || start == target {
                addLine(to: target, in: path)
                return
            }
            let phi: CGFloat = angle * .pi / 180
            let cosPhi: CGFloat = cos(phi)
            let sinPhi: CGFloat = sin(phi)
            let dx: CGFloat = (start.x - target.x) / 2
            let dy: CGFloat = (start.y - target.y) / 2
            let x1: CGFloat = cosPhi * dx + sinPhi * dy
            let y1: CGFloat = -sinPhi * dx + cosPhi * dy

            let lambda: CGFloat = (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry)
            if lambda > 1 {
                let scale: CGFloat = lambda.squareRoot()
                rx *= scale
                ry *= scale
            }
            let rx2: CGFloat = rx * rx
            let ry2: CGFloat = ry * ry
            let numerator: CGFloat = rx2 * ry2 - rx2 * y1 * y1 - ry2 * x1 * x1
            let denominator: CGFloat = rx2 * y1 * y1 + ry2 * x1 * x1
            var factor: CGFloat = denominator == 0 ? 0 : max(0, numerator / denominator).squareRoot()
            if largeArc == sweep { factor = -factor }
            let cxp: CGFloat = factor * rx * y1 / ry
            let cyp: CGFloat = -factor * ry * x1 / rx
            let midX: CGFloat = (start.x + target.x) / 2
            let midY: CGFloat = (start.y + target.y) / 2
            let cx: CGFloat = cosPhi * cxp - sinPhi * cyp + midX
            let cy: CGFloat = sinPhi * cxp + cosPhi * cyp + midY

            let ux: CGFloat = (x1 - cxp) / rx
            let uy: CGFloat = (y1 - cyp) / ry
            let vx: CGFloat = (-x1 - cxp) / rx
            let vy: CGFloat = (-y1 - cyp) / ry
            let theta1: CGFloat = atan2(uy, ux)
            var delta: CGFloat = atan2(vy, vx) - theta1
            if sweep && delta < 0 { delta += 2 * .pi }
            if !sweep && delta > 0 { delta -= 2 * .pi }

            let segments = max(1, Int((abs(delta) / (.pi / 2)).rounded(.up)))
            let step: CGFloat = delta / CGFloat(segments)
            let k: CGFloat = 4 / 3 * tan(step / 4)
            var theta = theta1
            for _ in 0..<segments {
                let next: CGFloat = theta + step
                let cos1: CGFloat = cos(theta), sin1: CGFloat = sin(theta)
                let cos2: CGFloat = cos(next), sin2: CGFloat = sin(next)
                // Points on the unit circle, then scaled, rotated and moved to the ellipse.
                let p1 = ellipsePoint(cos1 - k * sin1, sin1 + k * cos1, rx, ry, cosPhi, sinPhi, cx, cy)
                let p2 = ellipsePoint(cos2 + k * sin2, sin2 - k * cos2, rx, ry, cosPhi, sinPhi, cx, cy)
                let p3 = ellipsePoint(cos2, sin2, rx, ry, cosPhi, sinPhi, cx, cy)
                path.addCurve(to: p3, control1: p1, control2: p2)
                theta = next
            }
            current = target
            clearControls()
        }

        private func ellipsePoint(_ ux: CGFloat, _ uy: CGFloat, _ rx: CGFloat, _ ry: CGFloat,
                                  _ cosPhi: CGFloat, _ sinPhi: CGFloat, _ cx: CGFloat, _ cy: CGFloat) -> CGPoint {
            let x: CGFloat = ux * rx
            let y: CGFloat = uy * ry
            let px: CGFloat = cosPhi * x - sinPhi * y
            let py: CGFloat = sinPhi * x + cosPhi * y
            return CGPoint(x: px + cx, y: py + cy)
        }

        // MARK: Reading numbers

        private mutating func skipSeparators() {
            while index < chars.count, Self.isSeparator(chars[index]) {
                index += 1
            }
        }

        private static func isSeparator(_ c: Character) -> Bool {
            switch c {
            case " ", ",", "\t", "\n", "\r": return true
            default: return false
            }
        }

        private mutating func point() -> CGPoint? {
            guard let x = number(), let y = number() else { return nil }
            return CGPoint(x: x, y: y)
        }

        /// Arc flags are a single 0 or 1 and may be written with no separator ("a8 8 0 018 8").
        private mutating func flag() -> Bool? {
            skipSeparators()
            guard index < chars.count else { return nil }
            let c = chars[index]
            guard c == "0" || c == "1" else { return nil }
            index += 1
            return c == "1"
        }

        private mutating func number() -> CGFloat? {
            skipSeparators()
            guard index < chars.count else { return nil }
            var text = ""
            if chars[index] == "-" || chars[index] == "+" {
                text.append(chars[index])
                index += 1
            }
            var seenDot = false
            var seenDigit = false
            while index < chars.count {
                let c = chars[index]
                if c.isASCII && c.isNumber {
                    text.append(c)
                    seenDigit = true
                } else if c == "." && !seenDot {
                    text.append(c)
                    seenDot = true
                } else {
                    break
                }
                index += 1
            }
            if index < chars.count, chars[index] == "e" || chars[index] == "E", seenDigit {
                var exponent = "e"
                var j = index + 1
                if j < chars.count, chars[j] == "-" || chars[j] == "+" {
                    exponent.append(chars[j])
                    j += 1
                }
                var digits = false
                while j < chars.count, chars[j].isASCII, chars[j].isNumber {
                    exponent.append(chars[j])
                    j += 1
                    digits = true
                }
                if digits {
                    text += exponent
                    index = j
                }
            }
            guard seenDigit, let value = Double(text) else { return nil }
            return CGFloat(value)
        }
    }
}
