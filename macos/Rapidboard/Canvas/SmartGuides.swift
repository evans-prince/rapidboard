import AppKit

/// Which alignment guides are on (View > Guides), like Freeform's guide settings.
struct GuideSettings {
    var centers: Bool
    var edges: Bool
    var sizing: Bool
    var spacing: Bool
    var haptics: Bool
    var grid: Bool

    static var current: GuideSettings {
        let d = UserDefaults.standard
        func flag(_ key: String, _ fallback: Bool) -> Bool {
            d.object(forKey: key) as? Bool ?? fallback
        }
        return GuideSettings(centers: flag(SettingsKeys.guideCenters, true),
                             edges: flag(SettingsKeys.guideEdges, true),
                             sizing: flag(SettingsKeys.guideSizing, true),
                             spacing: flag(SettingsKeys.guideSpacing, true),
                             haptics: flag(SettingsKeys.guideHaptics, true),
                             grid: flag(SettingsKeys.snapToGrid, false))
    }

    var anyGuides: Bool { centers || edges || sizing || spacing }
}

/// What a move or resize snapped to: how far to shift, the guides to draw, and a key
/// that changes when the snap target changes (for haptic feedback).
struct SnapResult {
    var delta: CGPoint = .zero
    var guides: [Guide] = []
    var signature: String = ""
}

/// Finds alignment guides along one axis. Everything here works on the x axis;
/// the y axis is handled by swapping x and y on the way in and out.
private struct AxisGuides {
    let others: [CGRect]
    let settings: GuideSettings
    let threshold: CGFloat
    /// Gap between the measuring marks and an item, for size marks.
    let markOffset: CGFloat

    /// Gaps between neighbouring items side by side: (left item, right item, gap).
    var gaps: [(CGRect, CGRect, CGFloat)] {
        var result: [(CGRect, CGRect, CGFloat)] = []
        for a in others {
            var best: CGRect?
            for b in others where b.minX >= a.maxX - 0.5 && Self.overlapsVertically(a, b) {
                if best == nil || b.minX < best!.minX { best = b }
            }
            if let b = best, b.minX - a.maxX > 0.5 {
                result.append((a, b, b.minX - a.maxX))
            }
        }
        return result
    }

    static func overlapsVertically(_ a: CGRect, _ b: CGRect) -> Bool {
        a.minY < b.maxY && a.maxY > b.minY
    }

    /// The nearest items to the left and right of `m` that share some of its height.
    func neighbours(of m: CGRect, tolerance: CGFloat) -> (left: CGRect?, right: CGRect?) {
        var left: CGRect?
        var right: CGRect?
        for r in others where Self.overlapsVertically(r, m) {
            if r.maxX <= m.minX + tolerance {
                if left == nil || r.maxX > left!.maxX { left = r }
            } else if r.minX >= m.maxX - tolerance {
                if right == nil || r.minX < right!.minX { right = r }
            }
        }
        return (left, right)
    }

    // MARK: Moving

    /// The smallest shift along x that lines `m` up with something, if any is close enough.
    func moveSnap(_ m: CGRect) -> CGFloat? {
        var best: CGFloat?
        func consider(_ d: CGFloat) {
            guard abs(d) < threshold else { return }
            if best == nil || abs(d) < abs(best!) { best = d }
        }
        for r in others {
            if settings.edges {
                consider(r.minX - m.minX)
                consider(r.maxX - m.maxX)
                consider(r.maxX - m.minX)
                consider(r.minX - m.maxX)
            }
            if settings.centers {
                consider(r.midX - m.midX)
            }
        }
        if settings.spacing {
            let near = neighbours(of: m, tolerance: threshold)
            if let l = near.left, let r = near.right, r.minX - l.maxX > m.width {
                consider((l.maxX + r.minX - m.width) / 2 - m.minX)
            }
            for (_, _, gap) in gaps {
                if let l = near.left { consider(l.maxX + gap - m.minX) }
                if let r = near.right { consider(r.minX - gap - m.maxX) }
            }
        }
        return best
    }

    /// Guides to draw for `m` where it now lines up.
    func moveGuides(_ m: CGRect) -> [Guide] {
        var lines: [CGFloat: (CGFloat, CGFloat)] = [:]
        func add(_ x: CGFloat, _ r: CGRect) {
            let key = (x * 2).rounded() / 2
            let low = min(r.minY, m.minY), high = max(r.maxY, m.maxY)
            if let existing = lines[key] {
                lines[key] = (min(existing.0, low), max(existing.1, high))
            } else {
                lines[key] = (low, high)
            }
        }
        for r in others {
            if settings.edges {
                for x in [r.minX, r.maxX] {
                    if abs(x - m.minX) < 0.5 { add(m.minX, r) }
                    if abs(x - m.maxX) < 0.5 { add(m.maxX, r) }
                }
            }
            if settings.centers && abs(r.midX - m.midX) < 0.5 {
                add(m.midX, r)
            }
        }
        var result: [Guide] = lines.map { key, span in
            Guide(isVertical: true, position: key, from: span.0, to: span.1)
        }
        if settings.spacing {
            result += spacingMarks(m)
        }
        return result
    }

    /// Measuring marks between items that are spaced the same as `m` and its neighbours.
    private func spacingMarks(_ m: CGRect) -> [Guide] {
        let near = neighbours(of: m, tolerance: 0.5)
        var pairs: [(CGRect, CGRect)] = []
        let leftGap: CGFloat? = near.left.map { m.minX - $0.maxX }
        let rightGap: CGFloat? = near.right.map { $0.minX - m.maxX }
        if let l = near.left, let r = near.right, let lg = leftGap, let rg = rightGap, abs(lg - rg) < 0.5, lg > 0.5 {
            pairs.append((l, m))
            pairs.append((m, r))
        }
        for (a, b, gap) in gaps {
            if let l = near.left, let lg = leftGap, abs(lg - gap) < 0.5 {
                pairs.append((l, m))
                pairs.append((a, b))
            }
            if let r = near.right, let rg = rightGap, abs(rg - gap) < 0.5 {
                pairs.append((m, r))
                pairs.append((a, b))
            }
            if pairs.count > 8 { break }
        }
        var seen = Set<String>()
        var marks: [Guide] = []
        for (a, b) in pairs {
            let top = max(a.minY, b.minY), bottom = min(a.maxY, b.maxY)
            let y = (top + bottom) / 2
            let key = "\(Int(a.maxX))|\(Int(b.minX))|\(Int(y))"
            guard seen.insert(key).inserted else { continue }
            marks.append(Guide(isVertical: false, position: y, from: a.maxX, to: b.minX, measure: true))
        }
        return marks
    }

    // MARK: Resizing

    /// Snaps the side of `f` that a handle moves (`h` is -1 for the left side, 1 for the right).
    func resizeSnap(_ f: CGRect, handle h: Int, minSize: CGFloat) -> CGRect {
        guard h != 0 else { return f }
        let edge: CGFloat = h > 0 ? f.maxX : f.minX
        var best: CGFloat?
        func consider(_ target: CGFloat) {
            let d = target - edge
            guard abs(d) < threshold else { return }
            if best == nil || abs(d) < abs(best!) { best = d }
        }
        for r in others {
            if settings.edges {
                consider(r.minX)
                consider(r.maxX)
            }
            if settings.centers {
                consider(r.midX)
            }
            if settings.sizing {
                consider(h > 0 ? f.minX + r.width : f.maxX - r.width)
            }
        }
        guard let d = best else { return f }
        var result = f
        if h > 0 {
            result.size.width = max(minSize, f.width + d)
        } else {
            let newMin = min(f.minX + d, f.maxX - minSize)
            result.size.width = f.maxX - newMin
            result.origin.x = newMin
        }
        return result
    }

    /// Guides for a resized frame: lines where the moved side lines up, and size marks
    /// over this item and every item of the same width.
    func resizeGuides(_ f: CGRect, handle h: Int) -> [Guide] {
        var result: [Guide] = []
        if h != 0 {
            let edge: CGFloat = h > 0 ? f.maxX : f.minX
            for r in others {
                var hit = false
                if settings.edges && (abs(r.minX - edge) < 0.5 || abs(r.maxX - edge) < 0.5) { hit = true }
                if settings.centers && abs(r.midX - edge) < 0.5 { hit = true }
                if hit {
                    result.append(Guide(isVertical: true, position: edge,
                                        from: min(r.minY, f.minY), to: max(r.maxY, f.maxY)))
                }
            }
        }
        if settings.sizing && h != 0 {
            let same = others.filter { abs($0.width - f.width) < 0.5 }
            if !same.isEmpty {
                for r in [f] + same.prefix(4) {
                    let y = r.minY - markOffset
                    result.append(Guide(isVertical: false, position: y, from: r.minX, to: r.maxX, measure: true))
                }
            }
        }
        return result
    }
}

private extension CGRect {
    /// The rect with x and y swapped, so y-axis guides can reuse the x-axis code.
    var transposed: CGRect { CGRect(x: minY, y: minX, width: height, height: width) }
}

private extension Guide {
    var transposed: Guide {
        Guide(isVertical: !isVertical, position: position, from: from, to: to, measure: measure)
    }
}

extension CanvasView {
    static let gridSpacing: CGFloat = 40

    /// Bounds of the items that guides line up with: on screen, not moving, not lines.
    private func guideTargets(excluding ids: Set<UUID>) -> [CGRect] {
        let visible = editor.visibleBoardRect.insetBy(dx: -300, dy: -300)
        var result: [CGRect] = []
        for item in editor.board.items where !ids.contains(item.id) && !item.isConnector {
            let r = item.frame.rotatedBounds(item.rotation)
            if r.intersects(visible) { result.append(r) }
            if result.count > 400 { break }
        }
        return result
    }

    /// The guide settings. Guides always show; Snap to Guides only decides whether items
    /// also jump into line.
    private func currentGuideSettings() -> GuideSettings {
        GuideSettings.current
    }

    /// How close, in screen points, an edge or center has to be for a guide to show.
    static let guideReach: CGFloat = 8

    private func snapToGrid(_ value: CGFloat) -> CGFloat {
        (value / Self.gridSpacing).rounded() * Self.gridSpacing
    }

    /// Where a moving selection with bounds `moving` should snap to, and the guides to show.
    func smartSnapMove(_ moving: CGRect, excluding ids: Set<UUID>) -> SnapResult {
        let settings = currentGuideSettings()
        guard settings.anyGuides || settings.grid else { return SnapResult() }
        let others = guideTargets(excluding: ids)
        let threshold: CGFloat = Self.guideReach / editor.zoom
        let offset: CGFloat = 12 / editor.zoom
        let xAxis = AxisGuides(others: others, settings: settings, threshold: threshold, markOffset: offset)
        let yAxis = AxisGuides(others: others.map(\.transposed), settings: settings,
                               threshold: threshold, markOffset: offset)
        var dx: CGFloat? = settings.anyGuides ? xAxis.moveSnap(moving) : nil
        var dy: CGFloat? = settings.anyGuides ? yAxis.moveSnap(moving.transposed) : nil
        var signature = ""
        if let dx { signature += "x\(Int((moving.minX + dx).rounded()))" }
        if let dy { signature += "y\(Int((moving.minY + dy).rounded()))" }
        if settings.grid {
            if dx == nil { dx = snapToGrid(moving.minX) - moving.minX }
            if dy == nil { dy = snapToGrid(moving.minY) - moving.minY }
        }
        let delta = CGPoint(x: dx ?? 0, y: dy ?? 0)
        let snapped = moving.offsetBy(dx: delta.x, dy: delta.y)
        var guides: [Guide] = []
        if settings.anyGuides {
            guides += xAxis.moveGuides(snapped)
            guides += yAxis.moveGuides(snapped.transposed).map(\.transposed)
        }
        if !editor.snapToGuides {
            // Show where things line up without pulling the items there (grid snapping still applies).
            var gridOnly = CGPoint.zero
            if settings.grid {
                gridOnly = CGPoint(x: snapToGrid(moving.minX) - moving.minX, y: snapToGrid(moving.minY) - moving.minY)
            }
            return SnapResult(delta: gridOnly, guides: guides, signature: signature)
        }
        return SnapResult(delta: delta, guides: guides, signature: signature)
    }

    /// Snaps a frame being resized by `handle` (rotation 0 only), and the guides to show.
    func smartSnapResize(_ frame: CGRect, handle: (Int, Int), excluding id: UUID,
                         keepAspect: Bool) -> (frame: CGRect, guides: [Guide], signature: String) {
        let settings = currentGuideSettings()
        guard settings.anyGuides || settings.grid else { return (frame, [], "") }
        let others = guideTargets(excluding: [id])
        let threshold: CGFloat = Self.guideReach / editor.zoom
        let offset: CGFloat = 12 / editor.zoom
        let xAxis = AxisGuides(others: others, settings: settings, threshold: threshold, markOffset: offset)
        let yAxis = AxisGuides(others: others.map(\.transposed), settings: settings,
                               threshold: threshold, markOffset: offset)
        var result = frame
        if settings.anyGuides && !keepAspect {
            result = xAxis.resizeSnap(result, handle: handle.0, minSize: 12)
            result = yAxis.resizeSnap(result.transposed, handle: handle.1, minSize: 12).transposed
        }
        if settings.grid && !keepAspect {
            if handle.0 > 0 && result.maxX == frame.maxX {
                result.size.width = max(12, snapToGrid(result.maxX) - result.minX)
            } else if handle.0 < 0 && result.minX == frame.minX {
                let x = min(snapToGrid(result.minX), result.maxX - 12)
                result.size.width = result.maxX - x
                result.origin.x = x
            }
            if handle.1 > 0 && result.maxY == frame.maxY {
                result.size.height = max(12, snapToGrid(result.maxY) - result.minY)
            } else if handle.1 < 0 && result.minY == frame.minY {
                let y = min(snapToGrid(result.minY), result.maxY - 12)
                result.size.height = result.maxY - y
                result.origin.y = y
            }
        }
        var guides: [Guide] = []
        if settings.anyGuides {
            guides += xAxis.resizeGuides(result, handle: handle.0)
            guides += yAxis.resizeGuides(result.transposed, handle: handle.1).map(\.transposed)
        }
        let signature = guides.isEmpty ? "" : "\(Int(result.width))x\(Int(result.height))|\(guides.count)"
        if !editor.snapToGuides {
            return (frame, guides, signature)
        }
        return (result, guides, signature)
    }

    /// Plays the trackpad's alignment tap when a new snap starts (View > Guides > Haptic Feedback).
    func feelSnap(_ signature: String) {
        defer { lastSnapSignature = signature }
        guard !signature.isEmpty, signature != lastSnapSignature, GuideSettings.current.haptics else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    /// Draws the small dark label near the pointer that shows position, size or angle.
    func drawDragHUD(in ctx: CGContext) {
        guard let text = dragHUD, let anchor = lastMouseViewPoint else { return }
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
        let string = NSAttributedString(string: text, attributes: attributes)
        let size = string.size()
        var box = CGRect(x: anchor.x + 18, y: anchor.y + 18, width: size.width + 14, height: size.height + 8)
        if box.maxX > bounds.maxX - 4 { box.origin.x = anchor.x - box.width - 12 }
        if box.maxY > bounds.maxY - 4 { box.origin.y = anchor.y - box.height - 12 }
        ctx.saveGState()
        let path = CGPath(roundedRect: box, cornerWidth: 5, cornerHeight: 5, transform: nil)
        ctx.addPath(path)
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.82).cgColor)
        ctx.fillPath()
        ctx.restoreGState()
        NSGraphicsContext.saveGraphicsState()
        string.draw(at: CGPoint(x: box.minX + 7, y: box.minY + 4))
        NSGraphicsContext.restoreGraphicsState()
    }

    /// "x: 120 pt   y: -40 pt" for a moved selection.
    static func positionText(_ rect: CGRect) -> String {
        "x: \(Int(rect.minX.rounded())) pt   y: \(Int(rect.minY.rounded())) pt"
    }

    static func sizeText(_ rect: CGRect) -> String {
        "w: \(Int(rect.width.rounded())) pt   h: \(Int(rect.height.rounded())) pt"
    }

    static func angleText(_ rotation: CGFloat) -> String {
        var degrees: CGFloat = rotation * 180 / .pi
        if degrees < 0 { degrees += 360 }
        return "\(Int(degrees.rounded()) % 360)°"
    }
}
