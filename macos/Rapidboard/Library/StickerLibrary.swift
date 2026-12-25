import AppKit

/// One picture in the image library.
struct Sticker: Identifiable, Hashable {
    let name: String
    let category: String
    let tags: [String]
    /// The PNG's path inside ImageLibrary.zip.
    let file: String

    var id: String { file }

    var title: String { name.prefix(1).uppercased() + name.dropFirst() }
}

/// The bundled image library: about 1,850 emoji pictures from Twemoji (CC-BY 4.0,
/// see ThirdPartyLicenses.txt), grouped into categories. Everything is inside the
/// app; nothing is downloaded. Loaded the first time it's needed.
final class StickerLibrary {
    static let shared = StickerLibrary()

    let stickers: [Sticker]
    let categories: [String]
    private let files: [String: Data]
    private let byFile: [String: Sticker]
    private var images: [String: NSImage] = [:]
    private let lock = NSLock()

    private init() {
        var loadedFiles: [String: Data] = [:]
        var loaded: [Sticker] = []
        if let url = Bundle.main.url(forResource: "ImageLibrary", withExtension: "zip"),
           let data = try? Data(contentsOf: url),
           let archive = try? ZipArchive.read(data) {
            loadedFiles = archive
            if let indexData = archive["index.json"],
               let index = try? JSONDecoder().decode(StickerIndex.self, from: indexData) {
                for entry in index.stickers {
                    loaded.append(Sticker(name: entry.n, category: entry.c, tags: entry.t, file: "png/" + entry.f))
                }
            }
        }
        files = loadedFiles
        stickers = loaded
        var seen = Set<String>()
        var order: [String] = []
        var lookup: [String: Sticker] = [:]
        for sticker in loaded {
            lookup[sticker.file] = sticker
            if seen.insert(sticker.category).inserted { order.append(sticker.category) }
        }
        byFile = lookup
        categories = order
    }

    func sticker(file: String) -> Sticker? {
        byFile[file]
    }

    /// The PNG for a sticker.
    func data(for sticker: Sticker) -> Data? {
        files[sticker.file]
    }

    func image(for sticker: Sticker) -> NSImage? {
        lock.lock()
        defer { lock.unlock() }
        if let cached = images[sticker.file] { return cached }
        guard let data = files[sticker.file], let image = NSImage(data: data) else { return nil }
        images[sticker.file] = image
        return image
    }

    /// Stickers whose name or keywords match `query`, best matches first.
    func search(_ query: String, in category: String? = nil, limit: Int = .max) -> [Sticker] {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        let pool: [Sticker] = category.map { name in stickers.filter { $0.category == name } } ?? stickers
        guard !q.isEmpty else { return Array(pool.prefix(limit)) }
        var ranked: [RankedSticker] = []
        for sticker in pool {
            if let score = Self.rank(sticker, q) {
                ranked.append(RankedSticker(sticker: sticker, rank: score))
            }
        }
        ranked.sort(by: RankedSticker.comesBefore)
        let best: ArraySlice<RankedSticker> = ranked.prefix(limit)
        return best.map { (entry: RankedSticker) -> Sticker in entry.sticker }
    }

    private static func rank(_ sticker: Sticker, _ q: String) -> Int? {
        let name = sticker.name.lowercased()
        if name == q { return 0 }
        if name.hasPrefix(q) { return 1 }
        let words: [Substring] = name.split(whereSeparator: { $0 == " " || $0 == ":" || $0 == "-" })
        for word in words where word.hasPrefix(q) { return 2 }
        for tag in sticker.tags where tag.lowercased().hasPrefix(q) { return 3 }
        if name.contains(q) { return 4 }
        return nil
    }
}

private struct RankedSticker {
    let sticker: Sticker
    let rank: Int

    static func comesBefore(_ a: RankedSticker, _ b: RankedSticker) -> Bool {
        if a.rank != b.rank { return a.rank < b.rank }
        return a.sticker.name < b.sticker.name
    }
}

/// The layout of index.json inside ImageLibrary.zip.
private struct StickerIndex: Decodable {
    struct Entry: Decodable {
        let n: String
        let c: String
        let t: [String]
        let f: String
    }
    let stickers: [Entry]
}
