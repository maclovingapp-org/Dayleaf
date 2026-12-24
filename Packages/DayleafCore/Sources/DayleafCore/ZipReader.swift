import Compression
import Foundation

/// A small reader for ZIP archives (stored and deflated entries), enough for Day One exports.
/// It reads the central directory, so it handles archives written with data descriptors.
public struct ZipReader: Sendable {
    public struct Item: Sendable {
        public var path: String
        public var method: UInt16
        public var compressedSize: Int
        public var uncompressedSize: Int
        public var localHeaderOffset: Int
        public var isDirectory: Bool { path.hasSuffix("/") }
    }

    public enum ZipError: Error, Equatable {
        case notAZip
        case unsupported(String)
        case corrupt(String)
    }

    private let data: Data
    public let items: [Item]
    private let byPath: [String: Int]

    public init(url: URL) throws {
        try self.init(data: Data(contentsOf: url, options: .mappedIfSafe))
    }

    public init(data: Data) throws {
        self.data = data
        items = try Self.readDirectory(data)
        byPath = Dictionary(items.enumerated().map { ($1.path, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private static func u16(_ d: Data, _ at: Int) -> UInt16 {
        UInt16(d[d.startIndex + at]) | UInt16(d[d.startIndex + at + 1]) << 8
    }

    private static func u32(_ d: Data, _ at: Int) -> UInt32 {
        UInt32(u16(d, at)) | UInt32(u16(d, at + 2)) << 16
    }

    private static func readDirectory(_ data: Data) throws -> [Item] {
        guard data.count >= 22 else { throw ZipError.notAZip }
        // Find the end-of-central-directory record (it may be followed by a comment).
        var eocd = -1
        var i = data.count - 22
        let floor = max(0, data.count - 22 - 65_535)
        while i >= floor {
            if u32(data, i) == 0x0605_4B50 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw ZipError.notAZip }
        let count = Int(u16(data, eocd + 10))
        let directoryOffset = Int(u32(data, eocd + 16))
        if count == 0xFFFF || directoryOffset == 0xFFFF_FFFF { throw ZipError.unsupported("ZIP64") }
        var items: [Item] = []
        var p = directoryOffset
        for _ in 0..<count {
            guard p + 46 <= data.count, u32(data, p) == 0x0201_4B50 else { throw ZipError.corrupt("central directory") }
            let flags = u16(data, p + 8)
            let method = u16(data, p + 10)
            let compressed = Int(u32(data, p + 20))
            let uncompressed = Int(u32(data, p + 24))
            let nameLength = Int(u16(data, p + 28))
            let extraLength = Int(u16(data, p + 30))
            let commentLength = Int(u16(data, p + 32))
            let localOffset = Int(u32(data, p + 42))
            guard p + 46 + nameLength <= data.count else { throw ZipError.corrupt("name") }
            let nameData = data.subdata(in: (data.startIndex + p + 46)..<(data.startIndex + p + 46 + nameLength))
            let name = (flags & 0x0800 != 0 ? String(data: nameData, encoding: .utf8) : nil)
                ?? String(data: nameData, encoding: .utf8)
                ?? String(data: nameData, encoding: .isoLatin1) ?? ""
            if flags & 0x1 != 0 { throw ZipError.unsupported("encrypted archive") }
            items.append(Item(path: name, method: method, compressedSize: compressed, uncompressedSize: uncompressed,
                              localHeaderOffset: localOffset))
            p += 46 + nameLength + extraLength + commentLength
        }
        return items
    }

    public func item(named path: String) -> Item? {
        byPath[path].map { items[$0] }
    }

    public func contents(of item: Item) throws -> Data {
        let p = item.localHeaderOffset
        guard p + 30 <= data.count, Self.u32(data, p) == 0x0403_4B50 else { throw ZipError.corrupt("local header") }
        let nameLength = Int(Self.u16(data, p + 26))
        let extraLength = Int(Self.u16(data, p + 28))
        let start = p + 30 + nameLength + extraLength
        guard start + item.compressedSize <= data.count else { throw ZipError.corrupt("entry data") }
        let compressed = data.subdata(in: (data.startIndex + start)..<(data.startIndex + start + item.compressedSize))
        switch item.method {
        case 0:
            return compressed
        case 8:
            return try Self.inflate(compressed, expected: item.uncompressedSize)
        default:
            throw ZipError.unsupported("compression method \(item.method)")
        }
    }

    static func inflate(_ input: Data, expected: Int) throws -> Data {
        if expected == 0 { return Data() }
        // Deflate makes data at most 1,032 times smaller, so a size beyond that is made up; don't set memory aside for it.
        guard !input.isEmpty, expected <= input.count * 1032 + 1024 else { throw ZipError.corrupt("size") }
        var output = Data(count: expected)
        let written = output.withUnsafeMutableBytes { out in
            input.withUnsafeBytes { inBytes in
                compression_decode_buffer(out.bindMemory(to: UInt8.self).baseAddress!, expected,
                                          inBytes.bindMemory(to: UInt8.self).baseAddress!, input.count,
                                          nil, COMPRESSION_ZLIB)
            }
        }
        guard written == expected else { throw ZipError.corrupt("inflate") }
        return output
    }
}
