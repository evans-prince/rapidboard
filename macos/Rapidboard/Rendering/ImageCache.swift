import AppKit
import PDFKit

/// Decoded images and rendered PDF pages, so the canvas does not decode
/// embedded files on every redraw.
final class ImageCache {
    static let shared = ImageCache()

    private let cache = NSCache<NSString, NSImage>()
    private let pageCounts = NSCache<NSString, NSNumber>()

    private init() {
        cache.countLimit = 300
    }

    private func key(_ item: BoardItem, _ data: Data, _ suffix: String) -> NSString {
        "\(item.id.uuidString)-\(data.count)-\(suffix)" as NSString
    }

    func image(for item: BoardItem) -> NSImage? {
        guard let data = item.imageData else { return nil }
        let k = key(item, data, "img")
        if let cached = cache.object(forKey: k) { return cached }
        guard let image = NSImage(data: data) else { return nil }
        cache.setObject(image, forKey: k)
        return image
    }

    /// The first page of an embedded PDF, rendered at a size that stays sharp
    /// when zoomed in a little.
    func pdfImage(for item: BoardItem) -> NSImage? {
        guard let data = item.pdfData else { return nil }
        let k = key(item, data, "pdf")
        if let cached = cache.object(forKey: k) { return cached }
        guard let document = PDFDocument(data: data), let page = document.page(at: 0) else { return nil }
        let bounds = page.bounds(for: .mediaBox)
        let scale = 1600 / max(bounds.width, bounds.height, 1)
        let image = page.thumbnail(of: CGSize(width: bounds.width * scale, height: bounds.height * scale), for: .mediaBox)
        cache.setObject(image, forKey: k)
        pageCounts.setObject(NSNumber(value: document.pageCount), forKey: k)
        return image
    }

    func pdfPageCount(for item: BoardItem) -> Int {
        guard let data = item.pdfData else { return 0 }
        let k = key(item, data, "pdf")
        if let count = pageCounts.object(forKey: k) { return count.intValue }
        _ = pdfImage(for: item)
        return pageCounts.object(forKey: k)?.intValue ?? 1
    }
}

/// Prepares dropped or pasted media for embedding in a board.
enum MediaImport {
    /// Longest side, in pixels, kept for embedded photos.
    static let maxPixelSize: CGFloat = 2400

    /// Returns image data to embed and the size to show it at on the board.
    /// Very large photos are scaled down so shared boards stay a sensible size.
    static func prepareImage(_ data: Data) -> (data: Data, displaySize: CGSize)? {
        guard let rep = NSBitmapImageRep(data: data) ?? NSImage(data: data).flatMap({ image in
            image.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0) }
        }) else { return nil }

        let pixelSize = CGSize(width: rep.pixelsWide, height: rep.pixelsHigh)
        guard pixelSize.width > 0, pixelSize.height > 0 else { return nil }

        var output = data
        let longest = max(pixelSize.width, pixelSize.height)
        if isGIF(data) {
            // Keep GIFs as they are so they stay animated.
            return (data, displaySize(for: pixelSize))
        }
        if longest > maxPixelSize {
            let scale = maxPixelSize / longest
            let target = CGSize(width: floor(pixelSize.width * scale), height: floor(pixelSize.height * scale))
            if let resized = resize(rep, to: target),
               let jpeg = resized.representation(using: .jpeg, properties: [.compressionFactor: 0.85]) {
                output = jpeg
            }
        } else if NSImage(data: data) == nil || isTIFF(data) {
            // TIFF from the clipboard is huge; store PNG instead.
            if let png = rep.representation(using: .png, properties: [:]) { output = png }
        }
        return (output, displaySize(for: pixelSize))
    }

    static func displaySize(for size: CGSize, maxSide: CGFloat = 420) -> CGSize {
        let longest = max(size.width, size.height, 1)
        let scale = min(1, maxSide / longest)
        return CGSize(width: max(20, size.width * scale), height: max(20, size.height * scale))
    }

    static func isGIF(_ data: Data) -> Bool {
        data.starts(with: [0x47, 0x49, 0x46, 0x38])
    }

    private static func isTIFF(_ data: Data) -> Bool {
        data.starts(with: [0x49, 0x49, 0x2A, 0x00]) || data.starts(with: [0x4D, 0x4D, 0x00, 0x2A])
    }

    private static func resize(_ rep: NSBitmapImageRep, to size: CGSize) -> NSBitmapImageRep? {
        guard let output = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: output) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        rep.draw(in: CGRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        return output
    }
}
