import AppKit

/// Renders boards, or parts of them, to PNG, PDF and thumbnails.
enum BoardExporter {
    static let exportMargin: CGFloat = 40

    /// Bounds of everything drawn, or nil for an empty board.
    static func contentBounds(of items: [BoardItem], lookup: [UUID: BoardItem]) -> CGRect? {
        items.map { BoardRenderer.visualBounds(of: $0, items: lookup) }.unionRect
    }

    /// Draws `items` so that `boardRect` fills a canvas of `pixelSize`.
    private static func render(items: [BoardItem], lookup: [UUID: BoardItem], boardRect: CGRect,
                               pixelSize: CGSize, background: RGBA?, dark: Bool = false, in cg: CGContext) {
        // Flip so y grows downward, like the canvas.
        cg.translateBy(x: 0, y: pixelSize.height)
        cg.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        if let background {
            cg.setFillColor(background.cgColor)
            cg.fill(CGRect(origin: .zero, size: pixelSize))
        }
        let scale = pixelSize.width / max(boardRect.width, 1)
        cg.scaleBy(x: scale, y: scale)
        cg.translateBy(x: -boardRect.minX, y: -boardRect.minY)
        var options = RenderOptions()
        options.dark = dark
        options.boardColor = background
        BoardRenderer.draw(items: items, lookup: lookup, in: cg, options: options)
        NSGraphicsContext.restoreGraphicsState()
    }

    /// Makes link cards and web addresses in text clickable in the PDF, like Freeform's export.
    /// Call right after `render`, while the context is still in board coordinates.
    private static func addLinks(for items: [BoardItem], visible: CGRect, in cg: CGContext) {
        for item in items where !item.isConnector {
            var url: URL? = item.link.flatMap { URL(string: $0) }
            if url == nil, item.hasText {
                url = TextLayout.links(in: item.text).first?.url
            }
            guard let target = url else { continue }
            let bounds = item.frame.rotatedBounds(item.rotation)
            guard bounds.intersects(visible) else { continue }
            cg.setURL(target as CFURL, for: bounds)
        }
    }

    private static func bitmap(items: [BoardItem], lookup: [UUID: BoardItem], boardRect: CGRect,
                               scale: CGFloat, background: RGBA?, dark: Bool = false) -> NSBitmapImageRep? {
        // Keep the image within limits macOS handles comfortably.
        let maxPixels: CGFloat = 12_000
        var s = scale
        let longest = max(boardRect.width, boardRect.height) * s
        if longest > maxPixels { s *= maxPixels / longest }
        let width = max(1, Int(ceil(boardRect.width * s)))
        let height = max(1, Int(ceil(boardRect.height * s)))
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        let pixelSize = CGSize(width: width, height: height)
        let fittedRect = CGRect(x: boardRect.minX, y: boardRect.minY,
                                width: CGFloat(width) / s, height: CGFloat(height) / s)
        render(items: items, lookup: lookup, boardRect: fittedRect, pixelSize: pixelSize,
               background: background, dark: dark, in: context.cgContext)
        return rep
    }

    // MARK: Public

    /// PNG of the whole board (or just `items`), at 2x for sharp text.
    static func pngData(of board: Board, items: [BoardItem]? = nil, transparent: Bool = false, scale: CGFloat = 2) -> Data? {
        let lookup = BoardRenderer.lookup(board.items)
        let drawn = items ?? board.items
        guard let bounds = contentBounds(of: drawn, lookup: lookup) else { return nil }
        let rect = bounds.insetBy(dx: -exportMargin, dy: -exportMargin)
        guard let rep = bitmap(items: drawn, lookup: lookup, boardRect: rect, scale: scale,
                               background: transparent ? nil : (board.canvasColor ?? Palette.white)) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }

    /// A one-page vector PDF of the whole board.
    static func pdfData(of board: Board) -> Data? {
        let lookup = BoardRenderer.lookup(board.items)
        guard let bounds = contentBounds(of: board.items, lookup: lookup) else { return nil }
        let rect = bounds.insetBy(dx: -exportMargin, dy: -exportMargin)
        let data = NSMutableData()
        var mediaBox = CGRect(origin: .zero, size: rect.size)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let cg = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else { return nil }
        cg.beginPDFPage(nil)
        render(items: board.items, lookup: lookup, boardRect: rect, pixelSize: rect.size,
               background: board.canvasColor ?? Palette.white, in: cg)
        addLinks(for: board.items, visible: rect, in: cg)
        cg.endPDFPage()
        cg.closePDF()
        return data as Data
    }

    /// A PDF with one page per scene, in scene order. Nil when the board has no scenes.
    static func scenesPDFData(of board: Board) -> Data? {
        guard !board.scenes.isEmpty else { return nil }
        let lookup = BoardRenderer.lookup(board.items)
        let data = NSMutableData()
        var mediaBox = CGRect(x: 0, y: 0, width: 1024, height: 768)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let cg = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else { return nil }
        for scene in board.scenes {
            let rect = scene.rect
            var pageBox = CGRect(origin: .zero, size: rect.size)
            let pageInfo: [CFString: Any] = [kCGPDFContextMediaBox: NSData(bytes: &pageBox, length: MemoryLayout<CGRect>.size)]
            cg.beginPDFPage(pageInfo as CFDictionary)
            cg.saveGState()
            render(items: board.items, lookup: lookup, boardRect: rect, pixelSize: rect.size,
                   background: board.canvasColor ?? Palette.white, in: cg)
            addLinks(for: board.items, visible: rect, in: cg)
            cg.restoreGState()
            cg.endPDFPage()
        }
        cg.closePDF()
        return data as Data
    }

    /// A small preview for the gallery.
    static func thumbnail(of board: Board, size: CGSize = CGSize(width: 480, height: 320), dark: Bool = false) -> NSImage? {
        let lookup = BoardRenderer.lookup(board.items)
        let scale: CGFloat = 2
        var rect: CGRect
        if let bounds = contentBounds(of: board.items, lookup: lookup) {
            rect = bounds.insetBy(dx: -30, dy: -30)
        } else {
            rect = CGRect(center: .zero, size: size)
        }
        // Match the thumbnail's aspect ratio by growing the shorter side.
        let aspect = size.width / size.height
        if rect.width / rect.height > aspect {
            let h = rect.width / aspect
            rect = CGRect(x: rect.minX, y: rect.midY - h / 2, width: rect.width, height: h)
        } else {
            let w = rect.height * aspect
            rect = CGRect(x: rect.midX - w / 2, y: rect.minY, width: w, height: rect.height)
        }
        let pixelScale = size.width * scale / rect.width
        guard let rep = bitmap(items: board.items, lookup: lookup, boardRect: rect, scale: pixelScale,
                               background: board.canvasColor ?? (dark ? Palette.canvasDark : Palette.canvas),
                               dark: dark && board.canvasColor == nil) else { return nil }
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        return image
    }
}
