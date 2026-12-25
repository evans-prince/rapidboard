import AppKit

/// One shape in the shape library.
struct LibraryIcon: Identifiable, Hashable {
    let name: String
    let category: String
    let tags: [String]
    let paths: [String]

    var id: String { name }

    /// "arrow-fat-right" becomes "Arrow Fat Right".
    var title: String {
        name.split(separator: "-").map { $0.capitalized }.joined(separator: " ")
    }

    /// The shape, with `bounds` set so new items fit the outline tightly.
    var shape: LibraryShape {
        var result = LibraryShape(name: name, viewBox: ShapeLibrary.viewBox, paths: paths)
        let box: CGRect = ShapeLibrary.basePath(for: result).boundingBoxOfPath
        if box.width > 1 && box.height > 1 {
            result.bounds = box
        }
        return result
    }
}

/// The bundled shape library: about 1,400 filled shapes from Phosphor Icons
/// (MIT License, see ThirdPartyLicenses.txt), grouped into categories.
/// Loaded the first time it's needed.
final class ShapeLibrary {
    static let shared = ShapeLibrary()
    static let viewBox: CGFloat = 256

    let icons: [LibraryIcon]
    /// Category names in the order the library window shows them.
    let categories: [String]
    private let byName: [String: LibraryIcon]

    private init() {
        var loaded: [LibraryIcon] = []
        if let url = Bundle.main.url(forResource: "ShapeLibrary", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let file = try? JSONDecoder().decode(LibraryFile.self, from: data) {
            for entry in file.icons {
                loaded.append(LibraryIcon(name: entry.n, category: entry.c, tags: entry.t, paths: entry.d))
            }
        }
        icons = loaded
        var names: [String: LibraryIcon] = [:]
        var seen = Set<String>()
        var order: [String] = []
        for icon in loaded {
            names[icon.name] = icon
            if seen.insert(icon.category).inserted { order.append(icon.category) }
        }
        byName = names
        categories = order.sorted()
    }

    func icon(named name: String) -> LibraryIcon? {
        byName[name]
    }

    func members(of category: String?) -> [LibraryIcon] {
        guard let category else { return icons }
        return icons.filter { $0.category == category }
    }

    /// Shapes whose name or tags match `query`, best matches first.
    func search(_ query: String, in category: String? = nil, limit: Int = .max) -> [LibraryIcon] {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        let pool = members(of: category)
        guard !q.isEmpty else { return Array(pool.prefix(limit)) }
        let dashed = q.replacingOccurrences(of: " ", with: "-")
        var ranked: [RankedIcon] = []
        for icon in pool {
            if let score = Self.rank(icon, dashed) {
                ranked.append(RankedIcon(icon: icon, rank: score))
            }
        }
        ranked.sort(by: RankedIcon.comesBefore)
        let best: ArraySlice<RankedIcon> = ranked.prefix(limit)
        return best.map { (entry: RankedIcon) -> LibraryIcon in entry.icon }
    }

    private static func rank(_ icon: LibraryIcon, _ q: String) -> Int? {
        if icon.name == q { return 0 }
        if icon.name.hasPrefix(q) { return 1 }
        let words: [Substring] = icon.name.split(separator: "-")
        for word in words where word.hasPrefix(q) { return 2 }
        for tag in icon.tags where tag.hasPrefix(q) { return 3 }
        if icon.name.contains(q) { return 4 }
        return nil
    }

    // MARK: Drawing

    private static var pathCache: [String: CGPath] = [:]
    /// Boards can be drawn off the main thread (thumbnails, exports), so the cache is locked.
    private static let cacheLock = NSLock()

    /// The shape's outline in its viewBox coordinates, cached.
    static func basePath(for shape: LibraryShape) -> CGPath {
        let key = shape.name + "|" + String(shape.paths.count) + "|" + String(shape.paths.first?.count ?? 0)
        cacheLock.lock()
        let cached = pathCache[key]
        cacheLock.unlock()
        if let cached { return cached }
        let path = SVGPath.cgPath(from: shape.paths)
        cacheLock.lock()
        pathCache[key] = path
        cacheLock.unlock()
        return path
    }

    /// The shape stretched to fill `rect`.
    static func path(for shape: LibraryShape, in rect: CGRect) -> CGPath {
        let base = basePath(for: shape)
        let box: CGFloat = shape.viewBox > 0 ? shape.viewBox : 256
        var source = CGRect(x: 0, y: 0, width: box, height: box)
        if let fitted = shape.bounds, fitted.width > 0, fitted.height > 0 {
            source = fitted
        }
        let sx: CGFloat = rect.width / source.width
        let sy: CGFloat = rect.height / source.height
        var transform = CGAffineTransform(translationX: rect.minX, y: rect.minY)
            .scaledBy(x: sx, y: sy)
            .translatedBy(x: -source.minX, y: -source.minY)
        return base.copy(using: &transform) ?? base
    }

    /// The frame size for a new item of this shape: its outline's own proportions,
    /// with the longer side `longSide` points.
    static func naturalSize(for shape: LibraryShape, longSide: CGFloat = 150) -> CGSize {
        guard let b = shape.bounds, b.width > 0, b.height > 0 else {
            return CGSize(width: longSide, height: longSide)
        }
        let scale: CGFloat = longSide / max(b.width, b.height)
        let w: CGFloat = max(24, (b.width * scale).rounded())
        let h: CGFloat = max(24, (b.height * scale).rounded())
        return CGSize(width: w, height: h)
    }

    /// A picture of the shape for the library window and the shape picker.
    static func image(for shape: LibraryShape, size: CGFloat, color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: true) { bounds in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.addPath(path(for: shape, in: bounds))
            ctx.setFillColor(color.cgColor)
            ctx.fillPath()
            return true
        }
    }
}

private struct RankedIcon {
    let icon: LibraryIcon
    let rank: Int

    static func comesBefore(_ a: RankedIcon, _ b: RankedIcon) -> Bool {
        if a.rank != b.rank { return a.rank < b.rank }
        return a.icon.name < b.icon.name
    }
}

/// The layout of ShapeLibrary.json, kept short to keep the file small.
private struct LibraryFile: Decodable {
    struct Entry: Decodable {
        let n: String
        let c: String
        let t: [String]
        let d: [String]
    }
    let icons: [Entry]
}
