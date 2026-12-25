import AppKit
import UniformTypeIdentifiers

struct RenderOptions {
    /// Text of this item is not drawn, because the text editor is on top of it.
    var hiddenTextItemID: UUID? = nil
    /// Board rect that is visible. Items outside are skipped.
    var visibleRect: CGRect? = nil
    /// The table cell whose text is being edited.
    var hiddenCell: (row: Int, column: Int)? = nil
    /// Draw for a dark board: default black text and lines turn light, fills get deeper.
    var dark = false
    /// The board color behind line labels. Nil uses the default light or dark board color.
    var boardColor: RGBA? = nil
}

/// Draws board items. Used by the canvas, thumbnails and PDF and PNG export.
///
/// The current NSGraphicsContext must be flipped (y grows downward) and its
/// CGContext already transformed into board coordinates.
enum BoardRenderer {
    static func lookup(_ items: [BoardItem]) -> [UUID: BoardItem] {
        var result: [UUID: BoardItem] = [:]
        result.reserveCapacity(items.count)
        for item in items { result[item.id] = item }
        return result
    }

    /// Axis-aligned bounds of what an item draws, in board coordinates.
    static func visualBounds(of item: BoardItem, items: [UUID: BoardItem]) -> CGRect {
        switch item.kind {
        case .connector:
            return ConnectorGeometry.bounds(for: item, items: items)
        default:
            let pad = item.stroke != nil ? item.strokeWidth : 0
            return item.frame.rotatedBounds(item.rotation).insetBy(dx: -pad, dy: -pad)
        }
    }

    static func draw(items: [BoardItem], lookup: [UUID: BoardItem], in ctx: CGContext, options: RenderOptions = RenderOptions()) {
        for item in items {
            if let visible = options.visibleRect, !visualBounds(of: item, items: lookup).intersects(visible) {
                continue
            }
            let editing = item.id == options.hiddenTextItemID
            draw(item, lookup: lookup, in: ctx, hideText: editing,
                 hiddenCell: editing ? options.hiddenCell : nil, dark: options.dark, boardColor: options.boardColor)
        }
    }

    static func draw(_ item: BoardItem, lookup: [UUID: BoardItem], in ctx: CGContext, hideText: Bool = false,
                     hiddenCell: (row: Int, column: Int)? = nil, dark: Bool = false, boardColor: RGBA? = nil) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setAlpha(item.opacity)

        if item.kind == .connector {
            let patch: RGBA = boardColor ?? (dark ? Palette.canvasDark : Palette.canvas)
            drawConnector(item, lookup: lookup, in: ctx, dark: dark, labelBackground: patch, hideLabel: hideText)
            return
        }

        if item.rotation != 0 {
            let c = item.frame.center
            ctx.translateBy(x: c.x, y: c.y)
            ctx.rotate(by: item.rotation)
            ctx.translateBy(x: -c.x, y: -c.y)
        }

        if item.shadow && item.kind != .sticky {
            ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 12,
                          color: NSColor.black.withAlphaComponent(dark ? 0.55 : 0.25).cgColor)
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        }
        switch item.kind {
        case .sticky:
            drawSticky(item, in: ctx, dark: dark)
        case .text:
            drawTextBox(item, in: ctx, dark: dark)
        case .shape:
            drawShape(item, in: ctx, dark: dark)
        case .card:
            drawCard(item, in: ctx, dark: dark)
        case .table:
            TableLayout.draw(item, in: ctx, hiddenCell: hiddenCell, dark: dark)
        case .file:
            drawFile(item, in: ctx, dark: dark)
        case .image:
            drawImage(item, in: ctx)
        case .pdf:
            drawPDF(item, in: ctx)
        case .drawing:
            drawDrawing(item, in: ctx, dark: dark)
        case .connector:
            break
        }
        if item.shadow && item.kind != .sticky {
            ctx.endTransparencyLayer()
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
        }

        if item.hasText && !hideText && !LinkPreviews.hasPreview(item) {
            TextLayout.drawText(of: item, dark: dark)
        }
        if item.link != nil {
            drawLinkBadge(in: item.frame, dark: dark)
        }
    }

    // MARK: Items

    private static func drawSticky(_ item: BoardItem, in ctx: CGContext, dark: Bool) {
        let rect = item.frame
        let fill = (item.fill ?? Palette.stickyColors[0]).adaptedFill(dark: dark)
        // A shadow that is deeper under the bottom corners, as if the note's corners curl up a little.
        let lift: CGFloat = min(8, rect.height * 0.04)
        let curl = CGMutablePath()
        curl.move(to: CGPoint(x: rect.minX + 2, y: rect.minY + 4))
        curl.addLine(to: CGPoint(x: rect.maxX - 2, y: rect.minY + 4))
        curl.addLine(to: CGPoint(x: rect.maxX - 1, y: rect.maxY + lift * 0.6))
        curl.addQuadCurve(to: CGPoint(x: rect.minX + 1, y: rect.maxY + lift * 0.6),
                          control: CGPoint(x: rect.midX, y: rect.maxY - lift))
        curl.closeSubpath()
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 7,
                      color: NSColor.black.withAlphaComponent(dark ? 0.5 : 0.28).cgColor)
        ctx.setFillColor(fill.cgColor)
        ctx.addPath(curl)
        ctx.fillPath()
        ctx.restoreGState()
        ctx.setFillColor(fill.cgColor)
        ctx.fill(rect)
    }

    private static func drawTextBox(_ item: BoardItem, in ctx: CGContext, dark: Bool) {
        let path = CGPath(rect: item.frame, transform: nil)
        fillAndStroke(path, item: item, in: ctx, dark: dark)
    }

    private static func drawShape(_ item: BoardItem, in ctx: CGContext, dark: Bool) {
        fillAndStroke(ShapePaths.path(for: item), item: item, in: ctx, dark: dark)
    }

    private static func drawCard(_ item: BoardItem, in ctx: CGContext, dark: Bool) {
        if LinkPreviews.hasPreview(item) {
            drawLinkPreview(item, in: ctx, dark: dark)
            return
        }
        let rect = item.frame
        let radius = min(12, rect.width / 2, rect.height / 2)
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: 10,
                      color: NSColor.black.withAlphaComponent(dark ? 0.5 : 0.16).cgColor)
        ctx.addPath(path)
        ctx.setFillColor((item.fill ?? Palette.white).adaptedFill(dark: dark).cgColor)
        ctx.fillPath()
        ctx.restoreGState()
        if let stroke = item.stroke, item.strokeWidth > 0 {
            ctx.addPath(path)
            applyStroke(stroke.adapted(dark: dark), width: item.strokeWidth, item: item, in: ctx)
            ctx.strokePath()
        }
    }

    /// A link card with its page's picture, title and site, like Freeform's link previews.
    private static func drawLinkPreview(_ item: BoardItem, in ctx: CGContext, dark: Bool) {
        let rect = item.frame
        let radius: CGFloat = min(12, rect.width / 2, rect.height / 2)
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: 10,
                      color: NSColor.black.withAlphaComponent(dark ? 0.5 : 0.16).cgColor)
        ctx.addPath(path)
        ctx.setFillColor((dark ? RGBA(hex: 0x2C2C2E) : Palette.white).cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        let caption: CGFloat = min(LinkPreviews.captionHeight, rect.height)
        let pictureRect = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: max(0, rect.height - caption))
        if pictureRect.height > 4, let image = ImageCache.shared.image(for: item) {
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            ctx.clip(to: pictureRect)
            let size = image.size
            let scale: CGFloat = max(pictureRect.width / max(size.width, 1), pictureRect.height / max(size.height, 1))
            let filled = CGRect(center: pictureRect.center, size: CGSize(width: size.width * scale, height: size.height * scale))
            image.draw(in: filled, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            ctx.restoreGState()
        }
        let textColor = dark ? Palette.inkOnDark.nsColor : Palette.black.nsColor
        let host: String = item.link.flatMap { URL(string: $0)?.host }?.replacingOccurrences(of: "www.", with: "") ?? ""
        let titleText: String = item.linkTitle ?? host
        let title = NSAttributedString(string: titleText, attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: textColor
        ])
        let site = NSAttributedString(string: host, attributes: [
            .font: NSFont.systemFont(ofSize: 11), .foregroundColor: textColor.withAlphaComponent(0.55)
        ])
        let textTop: CGFloat = rect.maxY - caption + 9
        title.draw(with: CGRect(x: rect.minX + 12, y: textTop, width: rect.width - 24, height: 34),
                   options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
        site.draw(with: CGRect(x: rect.minX + 12, y: rect.maxY - 20, width: rect.width - 24, height: 14),
                  options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
    }

    /// An attached file: its icon, name and size on a small card.
    private static func drawFile(_ item: BoardItem, in ctx: CGContext, dark: Bool) {
        switch AttachmentKind.of(item) {
        case .video:
            if drawVideo(item, in: ctx) { return }
        case .audio:
            drawAudio(item, in: ctx, dark: dark)
            return
        case .model:
            if drawModel(item, in: ctx, dark: dark) { return }
        case .other:
            break
        }
        drawFileCard(item, in: ctx, dark: dark)
    }

    /// A video's first frame with a play button, like Freeform. Double-click plays it.
    private static func drawVideo(_ item: BoardItem, in ctx: CGContext) -> Bool {
        guard let poster = AttachmentPreviews.shared.poster(for: item) else { return false }
        let rect = item.frame
        let path = CGPath(roundedRect: rect, cornerWidth: 10, cornerHeight: 10, transform: nil)
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setFillColor(NSColor.black.cgColor)
        ctx.fillPath()
        ctx.addPath(path)
        ctx.clip()
        let size = poster.size
        let scale: CGFloat = min(rect.width / max(size.width, 1), rect.height / max(size.height, 1))
        let fitted = CGRect(center: rect.center, size: CGSize(width: size.width * scale, height: size.height * scale))
        poster.draw(in: fitted, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        ctx.restoreGState()
        drawPlayButton(at: rect.center, diameter: min(56, min(rect.width, rect.height) * 0.4), in: ctx)
        return true
    }

    static func drawPlayButton(at center: CGPoint, diameter: CGFloat, in ctx: CGContext) {
        let circle = CGRect(center: center, size: CGSize(width: diameter, height: diameter))
        ctx.saveGState()
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.55).cgColor)
        ctx.fillEllipse(in: circle)
        let r: CGFloat = diameter * 0.22
        let triangle = CGMutablePath()
        triangle.move(to: CGPoint(x: center.x - r * 0.7, y: center.y - r))
        triangle.addLine(to: CGPoint(x: center.x + r, y: center.y))
        triangle.addLine(to: CGPoint(x: center.x - r * 0.7, y: center.y + r))
        triangle.closeSubpath()
        ctx.addPath(triangle)
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fillPath()
        ctx.restoreGState()
    }

    /// An audio clip: a card with a play button and the file's name.
    private static func drawAudio(_ item: BoardItem, in ctx: CGContext, dark: Bool) {
        let rect = item.frame
        let path = CGPath(roundedRect: rect, cornerWidth: min(18, rect.height / 2), cornerHeight: min(18, rect.height / 2),
                          transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: 8,
                      color: NSColor.black.withAlphaComponent(dark ? 0.5 : 0.15).cgColor)
        ctx.addPath(path)
        ctx.setFillColor((dark ? RGBA(hex: 0x2C2C2E) : Palette.white).cgColor)
        ctx.fillPath()
        ctx.restoreGState()
        let diameter: CGFloat = min(rect.height - 16, 44)
        let button = CGPoint(x: rect.minX + 10 + diameter / 2, y: rect.midY)
        drawPlayButton(at: button, diameter: diameter, in: ctx)

        // A few bars like a sound wave.
        let waveX: CGFloat = rect.minX + 20 + diameter
        let waveWidth: CGFloat = max(0, rect.maxX - waveX - 12)
        let bars = Int(waveWidth / 6)
        let color = (dark ? Palette.inkOnDark : Palette.black).nsColor.withAlphaComponent(0.35)
        ctx.setFillColor(color.cgColor)
        for i in 0..<max(0, bars) {
            let wave: CGFloat = abs(sin(CGFloat(i) * 0.9) * cos(CGFloat(i) * 0.37))
            let h: CGFloat = max(3, (rect.height * 0.28) * (0.25 + wave))
            let bar = CGRect(x: waveX + CGFloat(i) * 6, y: rect.midY + 6 - h / 2, width: 3, height: h)
            ctx.fill(bar)
        }
        let name = item.fileName ?? "Audio"
        let title = NSAttributedString(string: name, attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: (dark ? Palette.inkOnDark : Palette.black).nsColor
        ])
        title.draw(with: CGRect(x: waveX, y: rect.minY + 6, width: waveWidth, height: 15),
                   options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
    }

    /// A 3D model, drawn turned to its angles. Double-click it to turn it by dragging.
    private static func drawModel(_ item: BoardItem, in ctx: CGContext, dark: Bool) -> Bool {
        guard let image = AttachmentPreviews.shared.modelImage(for: item, pixels: item.frame.width * 2) else { return false }
        image.draw(in: item.frame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        let badge = CGRect(x: item.frame.maxX - 30, y: item.frame.maxY - 20, width: 26, height: 16)
        let path = CGPath(roundedRect: badge, cornerWidth: 5, cornerHeight: 5, transform: nil)
        ctx.addPath(path)
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.45).cgColor)
        ctx.fillPath()
        let label = NSAttributedString(string: "3D", attributes: [
            .font: NSFont.systemFont(ofSize: 10, weight: .bold), .foregroundColor: NSColor.white
        ])
        label.draw(at: CGPoint(x: badge.minX + 6, y: badge.minY + 2))
        return true
    }

    private static func drawFileCard(_ item: BoardItem, in ctx: CGContext, dark: Bool) {
        let rect = item.frame
        let path = CGPath(roundedRect: rect, cornerWidth: 10, cornerHeight: 10, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: 8,
                      color: NSColor.black.withAlphaComponent(dark ? 0.5 : 0.15).cgColor)
        ctx.addPath(path)
        ctx.setFillColor((dark ? RGBA(hex: 0x2C2C2E) : Palette.white).cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        let name = item.fileName ?? "File"
        let ext = (name as NSString).pathExtension
        let icon: NSImage
        if let type = UTType(filenameExtension: ext) {
            icon = NSWorkspace.shared.icon(for: type)
        } else {
            icon = NSWorkspace.shared.icon(for: .data)
        }
        let iconSize = min(rect.height - 16, 48)
        icon.draw(in: CGRect(x: rect.minX + 10, y: rect.midY - iconSize / 2, width: iconSize, height: iconSize),
                  from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)

        let textColor = dark ? Palette.inkOnDark.nsColor : Palette.black.nsColor
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingMiddle
        let title = NSAttributedString(string: name, attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: textColor, .paragraphStyle: paragraph
        ])
        let size = ByteCountFormatter.string(fromByteCount: Int64(item.pdfData?.count ?? 0), countStyle: .file)
        let detail = NSAttributedString(string: (ext.isEmpty ? "File" : ext.uppercased()) + " · " + size, attributes: [
            .font: NSFont.systemFont(ofSize: 11), .foregroundColor: textColor.withAlphaComponent(0.6)
        ])
        let textX = rect.minX + 18 + iconSize
        let textWidth = max(10, rect.maxX - textX - 10)
        title.draw(with: CGRect(x: textX, y: rect.midY - 17, width: textWidth, height: 17),
                   options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
        detail.draw(with: CGRect(x: textX, y: rect.midY + 2, width: textWidth, height: 15),
                    options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
    }

    private static func fillAndStroke(_ path: CGPath, item: BoardItem, in ctx: CGContext, dark: Bool) {
        let fillable: Bool = item.outline?.hasClosedContour ?? true
        if let fill = item.fill, fillable {
            ctx.addPath(path)
            ctx.setFillColor(fill.adaptedFill(dark: dark).cgColor)
            let evenOdd: Bool = item.libraryShape?.evenOdd ?? false
            ctx.fillPath(using: evenOdd ? .evenOdd : .winding)
        }
        if let stroke = item.stroke, item.strokeWidth > 0 {
            ctx.addPath(path)
            applyStroke(stroke.adapted(dark: dark), width: item.strokeWidth, item: item, in: ctx)
            ctx.strokePath()
        }
    }

    static func applyStroke(_ color: RGBA, width: CGFloat, item: BoardItem, in ctx: CGContext) {
        applyStroke(color, width: width, dashed: item.dashed, dotted: item.dotted, in: ctx)
    }

    static func applyStroke(_ color: RGBA, width: CGFloat, dashed: Bool, dotted: Bool = false, in ctx: CGContext) {
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(width)
        ctx.setLineJoin(.round)
        if dotted {
            ctx.setLineCap(.round)
            ctx.setLineDash(phase: 0, lengths: [0.01, width * 2.2])
            return
        }
        ctx.setLineCap(dashed ? .butt : .round)
        if dashed {
            ctx.setLineDash(phase: 0, lengths: [width * 3, width * 2.2])
        } else {
            ctx.setLineDash(phase: 0, lengths: [])
        }
    }

    private static func drawImage(_ item: BoardItem, in ctx: CGContext) {
        var mask: CGPath? = item.maskShape.map { ShapePaths.path(for: $0, in: item.frame) }
        if mask == nil, let fraction = item.cornerRadius, fraction > 0 {
            // Rounded corners, which photos have by default as in Freeform.
            let radius: CGFloat = min(1, fraction) * min(item.frame.width, item.frame.height) / 2
            mask = CGPath(roundedRect: item.frame, cornerWidth: radius, cornerHeight: radius, transform: nil)
        }
        ctx.saveGState()
        if let mask {
            ctx.addPath(mask)
            ctx.clip()
        }
        defer { ctx.restoreGState() }
        if let image = ImageCache.shared.image(for: item) {
            var source: CGRect = .zero
            if let crop = item.imageCrop {
                // NSImage counts from the bottom left, the crop from the top left.
                let size = image.size
                source = CGRect(x: crop.minX * size.width, y: (1 - crop.maxY) * size.height,
                                width: crop.width * size.width, height: crop.height * size.height)
            }
            image.draw(in: item.frame, from: source, operation: .sourceOver, fraction: 1,
                       respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
        } else {
            drawMissingMedia(item.frame, in: ctx)
        }
        if let stroke = item.stroke, item.strokeWidth > 0 {
            ctx.resetClip()
            ctx.addPath(mask ?? CGPath(rect: item.frame, transform: nil))
            applyStroke(stroke, width: item.strokeWidth, item: item, in: ctx)
            ctx.strokePath()
        }
    }

    private static func drawPDF(_ item: BoardItem, in ctx: CGContext) {
        let rect = item.frame
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: 6, color: NSColor.black.withAlphaComponent(0.2).cgColor)
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fill(rect)
        ctx.restoreGState()
        if let image = ImageCache.shared.pdfImage(for: item) {
            image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        } else {
            drawMissingMedia(rect, in: ctx)
        }
        ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.15).cgColor)
        ctx.setLineWidth(1)
        ctx.stroke(rect)

        // Page count badge.
        let pages = ImageCache.shared.pdfPageCount(for: item)
        let label = pages > 1 ? "PDF · \(pages) pages" : "PDF"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let text = NSAttributedString(string: label, attributes: attrs)
        let size = text.size()
        let badge = CGRect(x: rect.minX + 8, y: rect.maxY - size.height - 14, width: size.width + 12, height: size.height + 6)
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.55).cgColor)
        ctx.addPath(CGPath(roundedRect: badge, cornerWidth: 5, cornerHeight: 5, transform: nil))
        ctx.fillPath()
        text.draw(at: CGPoint(x: badge.minX + 6, y: badge.minY + 3))
    }

    private static func drawLinkBadge(in rect: CGRect, dark: Bool) {
        guard let symbol = NSImage(systemSymbolName: "link", accessibilityDescription: "Link") else { return }
        let config = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [Palette.accent.nsColor]))
        (symbol.withSymbolConfiguration(config) ?? symbol)
            .draw(in: CGRect(x: rect.maxX - 22, y: rect.minY + 8, width: 14, height: 14), from: .zero,
                  operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    private static func drawMissingMedia(_ rect: CGRect, in ctx: CGContext) {
        ctx.setFillColor(NSColor(white: 0.92, alpha: 1).cgColor)
        ctx.fill(rect)
        ctx.setStrokeColor(NSColor(white: 0.7, alpha: 1).cgColor)
        ctx.setLineWidth(1)
        ctx.stroke(rect)
    }

    private static func drawDrawing(_ item: BoardItem, in ctx: CGContext, dark: Bool) {
        guard let drawing = item.drawing else { return }
        let sx: CGFloat = item.frame.width / max(drawing.baseSize.width, 0.001)
        let sy: CGFloat = item.frame.height / max(drawing.baseSize.height, 0.001)
        let scale: CGFloat = sqrt(abs(sx * sy))
        let origin = item.frame.origin
        for stroke in drawing.strokes {
            let points = stroke.points.map { (p: CGPoint) -> CGPoint in
                CGPoint(x: origin.x + p.x * sx, y: origin.y + p.y * sy)
            }
            let brush: InkBrush = stroke.brush ?? (stroke.isHighlighter ? .highlighter : .pen)
            let color: RGBA = brush == .highlighter ? stroke.color : stroke.color.adapted(dark: dark)
            InkRenderer.draw(points: points, color: color, width: stroke.width * scale, brush: brush, in: ctx)
        }
    }

    /// Draws an ink stroke. Also used for the stroke being drawn.
    static func drawInk(points: [CGPoint], color: RGBA, width: CGFloat, brush: InkBrush, in ctx: CGContext) {
        InkRenderer.draw(points: points, color: color, width: width, brush: brush, in: ctx)
    }

    // MARK: Connectors

    private static func drawConnector(_ item: BoardItem, lookup: [UUID: BoardItem], in ctx: CGContext, dark: Bool,
                                      labelBackground: RGBA, hideLabel: Bool = false) {
        guard let route = ConnectorGeometry.route(for: item, items: lookup), let data = item.connector else { return }
        let color = (item.stroke ?? Palette.defaultLine).adapted(dark: dark)
        let width = max(item.strokeWidth, 0.5)
        ctx.addPath(route.path)
        applyStroke(color, width: width, item: item, in: ctx)
        ctx.strokePath()
        ctx.setLineDash(phase: 0, lengths: [])
        drawHead(data.startHead, at: route.start, direction: route.startDirection, color: color, width: width, in: ctx)
        drawHead(data.endHead, at: route.end, direction: route.endDirection, color: color, width: width, in: ctx)
        if !hideLabel, let rect = ConnectorGeometry.labelRect(for: item, items: lookup) {
            // The label sits on a small patch of board color so the line doesn't run through it.
            let patch = rect.insetBy(dx: -6, dy: -3)
            ctx.setFillColor(labelBackground.cgColor)
            ctx.addPath(CGPath(roundedRect: patch, cornerWidth: 5, cornerHeight: 5, transform: nil))
            ctx.fillPath()
            var style = item.textStyle
            style.color = style.color.adapted(dark: dark)
            TextLayout.attributedString(item.text, style: style, fontSize: style.fontSize)
                .draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        }
    }

    private static func drawHead(_ head: ArrowHead, at tip: CGPoint, direction: CGPoint, color: RGBA,
                                 width: CGFloat, in ctx: CGContext) {
        guard head != .none else { return }
        let length = 10 + width * 2.5
        let back = tip - direction * length
        let perpendicular = CGPoint(x: -direction.y, y: direction.x)
        let spread = length * 0.5
        let left = back + perpendicular * spread
        let right = back - perpendicular * spread
        ctx.setStrokeColor(color.cgColor)
        ctx.setFillColor(color.cgColor)
        ctx.setLineWidth(width)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        switch head {
        case .none:
            break
        case .arrow:
            ctx.move(to: left)
            ctx.addLine(to: tip)
            ctx.addLine(to: right)
            ctx.strokePath()
        case .triangle:
            ctx.move(to: tip)
            ctx.addLine(to: left)
            ctx.addLine(to: right)
            ctx.closePath()
            ctx.fillPath()
        case .circle:
            let r = 3 + width
            ctx.fillEllipse(in: CGRect(center: tip, size: CGSize(width: r * 2, height: r * 2)))
        }
    }
}
