import AppKit
import Foundation
import UniformTypeIdentifiers

extension UTType {
    /// A shared board file. Declared in Info.plist as an exported type.
    static let rapidboard = UTType(exportedAs: "app.rapidboard.board", conformingTo: .data)
    /// Board files saved before the app was renamed from Driftboard. Declared in
    /// Info.plist as an imported type so they still open.
    static let driftboardLegacy = UTType(importedAs: "app.driftboard.board", conformingTo: .data)
}

enum BoardFileError: LocalizedError {
    case notABoard
    case newerVersion(Int)

    var errorDescription: String? {
        switch self {
        case .notABoard:
            return "This file isn’t a Rapidboard board, or it’s damaged."
        case .newerVersion(let version):
            return "This board was made with a newer version of Rapidboard (format \(version)). Update the app to open it."
        }
    }
}

/// The JSON at the root of a board file.
private struct BoardFileEnvelope: Codable {
    var format: String
    var version: Int
    var app: String?
    var board: Board
}

/// Reads and writes `.rapidboard` files.
///
/// Version 2 (current) is an ordinary zip archive, documented in docs/FILE-FORMAT.md:
///
///     board.json       the board and its items
///     media/<id>.<ext> each embedded image, PDF or file
///     preview.png      a picture of the board, for other apps
///
/// Any program that can read zip and JSON can open, change and write a board.
/// Version 1 files (the text DRIFTBOARD1 then zlib-compressed JSON with media
/// inline as base64) are still read, so older boards keep working.
enum BoardFileFormat {
    static let fileExtension = "rapidboard"
    /// Extensions from before the rename. Files with these still open.
    static let legacyExtensions = ["driftboard"]
    /// Types the open panels accept.
    static let openableTypes: [UTType] = [.rapidboard, .driftboardLegacy]

    /// Whether a URL names a board file, new or from before the rename.
    static func isBoardFile(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return ext == fileExtension || legacyExtensions.contains(ext)
    }
    static let currentVersion = 2
    private static let formatName = "rapidboard"
    /// Format names from before the rename, still accepted when reading.
    private static let legacyFormatNames = ["driftboard"]
    private static let legacyMagic = Data("DRIFTBOARD1".utf8)

    // MARK: Writing

    static func encode(_ board: Board, includePreview: Bool = true) throws -> Data {
        var entries: [ZipArchive.Entry] = []
        var stripped = board
        for i in stripped.items.indices {
            let item = stripped.items[i]
            let prefix = "media/" + item.id.uuidString.lowercased()
            if let data = item.imageData {
                let path = prefix + "." + imageExtension(for: data)
                entries.append(ZipArchive.Entry(path: path, data: data))
                stripped.items[i].imageData = nil
                stripped.items[i].mediaFile = path
            } else if let data = item.pdfData {
                let path = prefix + "." + mediaExtension(for: item)
                entries.append(ZipArchive.Entry(path: path, data: data))
                stripped.items[i].pdfData = nil
                stripped.items[i].mediaFile = path
            }
        }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let envelope = BoardFileEnvelope(format: formatName, version: currentVersion, app: "Rapidboard", board: stripped)
        let json = try encoder.encode(envelope)
        entries.insert(ZipArchive.Entry(path: "board.json", data: json), at: 0)

        if includePreview, let preview = BoardExporter.pngData(of: board, scale: 1) {
            entries.append(ZipArchive.Entry(path: "preview.png", data: preview))
        }
        return ZipArchive.write(entries)
    }

    private static func imageExtension(for data: Data) -> String {
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "png" }
        if data.starts(with: [0xFF, 0xD8, 0xFF]) { return "jpg" }
        if data.starts(with: [0x47, 0x49, 0x46]) { return "gif" }
        if data.starts(with: [0x52, 0x49, 0x46, 0x46]) { return "webp" }
        return "img"
    }

    /// PDFs keep .pdf; attached files keep their own extension.
    private static func mediaExtension(for item: BoardItem) -> String {
        if item.kind == .file, let name = item.fileName {
            let ext = (name as NSString).pathExtension.lowercased()
            if !ext.isEmpty, ext.count <= 10, ext.allSatisfy({ $0.isLetter || $0.isNumber }) { return ext }
            return "bin"
        }
        return "pdf"
    }

    // MARK: Reading

    static func decode(_ data: Data) throws -> Board {
        if ZipArchive.isZip(data) {
            return try decodeArchive(data)
        }
        let json: Data
        if data.starts(with: legacyMagic) {
            let body = Data(data.dropFirst(legacyMagic.count))
            guard let inflated = try? (body as NSData).decompressed(using: .zlib) as Data else {
                throw BoardFileError.notABoard
            }
            json = inflated
        } else if data.first == UInt8(ascii: "{") {
            // Plain JSON (with media inline as base64) is accepted too.
            json = data
        } else {
            throw BoardFileError.notABoard
        }
        return try decodeJSON(json)
    }

    private static func decodeArchive(_ data: Data) throws -> Board {
        guard let files = try? ZipArchive.read(data), let json = files["board.json"] else {
            throw BoardFileError.notABoard
        }
        var board = try decodeJSON(json)
        for i in board.items.indices {
            guard let path = board.items[i].mediaFile, let media = files[path] else { continue }
            switch board.items[i].kind {
            case .image: board.items[i].imageData = media
            default: board.items[i].pdfData = media
            }
            board.items[i].mediaFile = nil
        }
        return board
    }

    private static func decodeJSON(_ json: Data) throws -> Board {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let envelope = try? decoder.decode(BoardFileEnvelope.self, from: json),
              envelope.format == formatName || legacyFormatNames.contains(envelope.format) else {
            throw BoardFileError.notABoard
        }
        guard envelope.version <= currentVersion else {
            throw BoardFileError.newerVersion(envelope.version)
        }
        return envelope.board
    }

    /// A file name that is safe on macOS, based on the board title.
    static func fileName(for title: String) -> String {
        let cleaned = title
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let base = cleaned.isEmpty ? "Untitled" : String(cleaned.prefix(80))
        return base + "." + fileExtension
    }
}
