import Compression
import Foundation

enum ZipError: LocalizedError {
    case notAZip
    case unsupported(String)
    case damaged(String)

    var errorDescription: String? {
        switch self {
        case .notAZip: return "The file isn’t a zip archive."
        case .unsupported(let detail): return "The archive uses a feature Rapidboard can’t read (\(detail))."
        case .damaged(let detail): return "The archive is damaged (\(detail))."
        }
    }
}

/// A small, dependency-free zip reader and writer, enough for board files.
///
/// Writing: JSON entries are deflate-compressed, everything else (images and
/// PDFs, which are already compressed) is stored. Reading: stored and deflate
/// entries, as written by Rapidboard, macOS Finder, `zip`, Python and most
/// other tools. Zip64 archives (over 4 GB) and encrypted entries are not supported.
enum ZipArchive {
    struct Entry {
        var path: String
        var data: Data
    }

    // MARK: - Writing

    static func write(_ entries: [Entry]) -> Data {
        var out = Data()
        var central = Data()
        let (dosTime, dosDate) = dosDateTime(Date())

        for entry in entries {
            let name = Data(entry.path.utf8)
            let crc = crc32(entry.data)
            var method: UInt16 = 0
            var payload = entry.data
            if entry.path.hasSuffix(".json"), let deflated = deflate(entry.data), deflated.count < entry.data.count {
                method = 8
                payload = deflated
            }
            let offset = UInt32(out.count)

            // Local file header
            out.appendLE(UInt32(0x0403_4B50))
            out.appendLE(UInt16(20))          // version needed
            out.appendLE(UInt16(0x0800))      // flags: names are UTF-8
            out.appendLE(method)
            out.appendLE(dosTime)
            out.appendLE(dosDate)
            out.appendLE(crc)
            out.appendLE(UInt32(payload.count))
            out.appendLE(UInt32(entry.data.count))
            out.appendLE(UInt16(name.count))
            out.appendLE(UInt16(0))           // extra length
            out.append(name)
            out.append(payload)

            // Central directory record
            central.appendLE(UInt32(0x0201_4B50))
            central.appendLE(UInt16(20))      // version made by
            central.appendLE(UInt16(20))      // version needed
            central.appendLE(UInt16(0x0800))
            central.appendLE(method)
            central.appendLE(dosTime)
            central.appendLE(dosDate)
            central.appendLE(crc)
            central.appendLE(UInt32(payload.count))
            central.appendLE(UInt32(entry.data.count))
            central.appendLE(UInt16(name.count))
            central.appendLE(UInt16(0))       // extra length
            central.appendLE(UInt16(0))       // comment length
            central.appendLE(UInt16(0))       // disk number
            central.appendLE(UInt16(0))       // internal attributes
            central.appendLE(UInt32(0))       // external attributes
            central.appendLE(offset)
            central.append(name)
        }

        let centralOffset = UInt32(out.count)
        out.append(central)
        // End of central directory
        out.appendLE(UInt32(0x0605_4B50))
        out.appendLE(UInt16(0))
        out.appendLE(UInt16(0))
        out.appendLE(UInt16(entries.count))
        out.appendLE(UInt16(entries.count))
        out.appendLE(UInt32(central.count))
        out.appendLE(centralOffset)
        out.appendLE(UInt16(0))
        return out
    }

    // MARK: - Reading

    static func isZip(_ data: Data) -> Bool {
        data.starts(with: [0x50, 0x4B, 0x03, 0x04])
    }

    /// Returns every file in the archive by path. Folders are skipped.
    static func read(_ data: Data) throws -> [String: Data] {
        let bytes = [UInt8](data)
        guard bytes.count >= 22 else { throw ZipError.notAZip }

        // Find the end of central directory record, searching back over any comment.
        var eocd = -1
        let lowest = max(0, bytes.count - 22 - 65_535)
        var i = bytes.count - 22
        while i >= lowest {
            if bytes[i] == 0x50 && bytes[i + 1] == 0x4B && bytes[i + 2] == 0x05 && bytes[i + 3] == 0x06 {
                eocd = i
                break
            }
            i -= 1
        }
        guard eocd >= 0 else { throw ZipError.notAZip }

        let count = Int(u16(bytes, eocd + 10))
        var pos = Int(u32(bytes, eocd + 16))
        if count == 0xFFFF || pos == 0xFFFF_FFFF { throw ZipError.unsupported("zip64") }

        var files: [String: Data] = [:]
        for _ in 0..<count {
            guard pos + 46 <= bytes.count, u32(bytes, pos) == 0x0201_4B50 else {
                throw ZipError.damaged("central directory")
            }
            let flags = u16(bytes, pos + 8)
            let method = u16(bytes, pos + 10)
            let crc = u32(bytes, pos + 16)
            let compressedSize = Int(u32(bytes, pos + 20))
            let size = Int(u32(bytes, pos + 24))
            let nameLength = Int(u16(bytes, pos + 28))
            let extraLength = Int(u16(bytes, pos + 30))
            let commentLength = Int(u16(bytes, pos + 32))
            let localOffset = Int(u32(bytes, pos + 42))
            guard pos + 46 + nameLength <= bytes.count else { throw ZipError.damaged("file name") }
            let name = String(decoding: bytes[(pos + 46)..<(pos + 46 + nameLength)], as: UTF8.self)
            pos += 46 + nameLength + extraLength + commentLength

            if name.hasSuffix("/") { continue }
            if flags & 0x0001 != 0 { throw ZipError.unsupported("encryption") }

            guard localOffset + 30 <= bytes.count, u32(bytes, localOffset) == 0x0403_4B50 else {
                throw ZipError.damaged("local header for \(name)")
            }
            let start = localOffset + 30 + Int(u16(bytes, localOffset + 26)) + Int(u16(bytes, localOffset + 28))
            guard start + compressedSize <= bytes.count else { throw ZipError.damaged("data for \(name)") }

            let content: Data
            switch method {
            case 0:
                content = Data(bytes[start..<(start + compressedSize)])
            case 8:
                guard let inflated = inflate(bytes, from: start, count: compressedSize, size: size) else {
                    throw ZipError.damaged("compressed data for \(name)")
                }
                content = inflated
            default:
                throw ZipError.unsupported("compression method \(method)")
            }
            if crc32(content) != crc { throw ZipError.damaged("checksum for \(name)") }
            files[name] = content
        }
        return files
    }

    // MARK: - Helpers

    private static func u16(_ b: [UInt8], _ i: Int) -> UInt16 {
        UInt16(b[i]) | UInt16(b[i + 1]) << 8
    }

    private static func u32(_ b: [UInt8], _ i: Int) -> UInt32 {
        UInt32(b[i]) | UInt32(b[i + 1]) << 8 | UInt32(b[i + 2]) << 16 | UInt32(b[i + 3]) << 24
    }

    /// Raw DEFLATE, as zip uses it. Apple's Compression framework calls this COMPRESSION_ZLIB.
    private static func deflate(_ data: Data) -> Data? {
        guard !data.isEmpty else { return nil }
        let source = [UInt8](data)
        let capacity = source.count + 1024
        var destination = [UInt8](repeating: 0, count: capacity)
        let written = source.withUnsafeBufferPointer { src -> Int in
            destination.withUnsafeMutableBufferPointer { dst -> Int in
                guard let s = src.baseAddress, let d = dst.baseAddress else { return 0 }
                return compression_encode_buffer(d, capacity, s, source.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written > 0 else { return nil }
        return Data(destination[0..<written])
    }

    private static func inflate(_ bytes: [UInt8], from start: Int, count: Int, size: Int) -> Data? {
        if size == 0 { return Data() }
        var destination = [UInt8](repeating: 0, count: size)
        let written = bytes.withUnsafeBufferPointer { src -> Int in
            destination.withUnsafeMutableBufferPointer { dst -> Int in
                guard let s = src.baseAddress, let d = dst.baseAddress else { return 0 }
                return compression_decode_buffer(d, size, s + start, count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written == size else { return nil }
        return Data(destination)
    }

    private static let crcTable: [UInt32] = (0..<256).map { n -> UInt32 in
        var c = UInt32(n)
        for _ in 0..<8 {
            c = (c & 1) != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1
        }
        return c
    }

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            for byte in buffer {
                crc = crcTable[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
            }
        }
        return crc ^ 0xFFFF_FFFF
    }

    private static func dosDateTime(_ date: Date) -> (UInt16, UInt16) {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year = max(1980, c.year ?? 1980)
        let time = UInt16(((c.hour ?? 0) << 11) | ((c.minute ?? 0) << 5) | ((c.second ?? 0) / 2))
        let day = UInt16(((year - 1980) << 9) | ((c.month ?? 1) << 5) | (c.day ?? 1))
        return (time, day)
    }
}

private extension Data {
    mutating func appendLE(_ value: UInt16) {
        append(UInt8(value & 0xFF))
        append(UInt8(value >> 8))
    }

    mutating func appendLE(_ value: UInt32) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8(value >> 24))
    }
}
