import AppKit
import DayleafCore
import ImageIO
import UniformTypeIdentifiers

/// Decrypted, downsampled images for display, kept in memory only while unlocked.
@MainActor
final class AttachmentCache {
    static let shared = AttachmentCache()
    private let cache = NSCache<NSString, NSImage>()

    init() { cache.countLimit = 120 }

    func image(_ id: UUID, maxPixel: Int) -> NSImage? {
        cache.object(forKey: "\(id.uuidString)-\(maxPixel)" as NSString)
    }

    func load(_ id: UUID, maxPixel: Int, from library: Library) async -> NSImage? {
        if let cached = image(id, maxPixel: maxPixel) { return cached }
        guard let data = try? await library.loadAttachment(id: id) else { return nil }
        let image = await Task.detached(priority: .userInitiated) { Self.downsample(data, maxPixel: maxPixel) }.value
        if let image { cache.setObject(image, forKey: "\(id.uuidString)-\(maxPixel)" as NSString) }
        return image
    }

    func clear() { cache.removeAllObjects() }

    nonisolated static func downsample(_ data: Data, maxPixel: Int) -> NSImage? {
        // A small file can claim more pixels than fit in memory.
        guard let size = pixelSize(data), size.0 > 0, size.1 > 0, size.0 <= 300_000_000 / size.1,
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    /// Pixel size of image data, without decoding it.
    nonisolated static func pixelSize(_ data: Data) -> (Int, Int)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return (w, h)
    }
}

/// Decrypted copies made to open an attachment in another app. Removed on lock and quit.
enum TemporaryFiles {
    static var folder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("Dayleaf Open Files", isDirectory: true)
    }

    static func write(_ data: Data, named name: String) throws -> URL {
        let dir = folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // The name can come from an import; "../" in it would write outside this folder.
        let url = dir.appendingPathComponent(safeName(name))
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }

    static func safeName(_ name: String) -> String {
        let last = (name.replacingOccurrences(of: "\0", with: "") as NSString).lastPathComponent
        return ["", "/", ".", ".."].contains(last) ? "Attachment" : last
    }

    static func clear() {
        try? FileManager.default.removeItem(at: folder)
    }
}

/// Generated sample photos for the Debug fixture mode: soft landscapes drawn in code, no real pictures.
enum FixturePhotos {
    static func jpeg(number: Int) -> Data {
        let width = 1200, height = 800
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return Data() }
        let skies: [(UInt32, UInt32)] = [(0xC9DDE8, 0xF4E6CF), (0xF2D3B3, 0xF8EDE0), (0xB9CCD9, 0xE6EEF0), (0xE8C9A8, 0xF3E3CB), (0xCFD9C2, 0xEFF0E2)]
        let lands: [UInt32] = [0x6E8B5C, 0x8A7552, 0x5E7F78, 0x9C7B4E, 0x52734A]
        let (top, bottom) = skies[number % skies.count]
        func color(_ hex: UInt32) -> CGColor { NSColor(hex: hex).cgColor }
        let sky = CGGradient(colorsSpace: space, colors: [color(bottom), color(top)] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(sky, start: .zero, end: CGPoint(x: 0, y: height), options: [])
        ctx.setFillColor(NSColor(hex: 0xFFF6E0, alpha: 0.9).cgColor)
        ctx.fillEllipse(in: CGRect(x: 760 - number * 37 % 300, y: 520, width: 110, height: 110))
        for layer in 0..<3 {
            let path = CGMutablePath()
            let base = CGFloat(330 - layer * 110)
            path.move(to: CGPoint(x: 0, y: 0))
            path.addLine(to: CGPoint(x: 0, y: base))
            for x in stride(from: 0, through: width, by: 40) {
                let y = base + 46 * sin(CGFloat(x) / CGFloat(170 + layer * 60) + CGFloat(number + layer))
                path.addLine(to: CGPoint(x: CGFloat(x), y: y))
            }
            path.addLine(to: CGPoint(x: width, y: 0))
            path.closeSubpath()
            ctx.addPath(path)
            ctx.setFillColor(NSColor(hex: lands[(number + layer) % lands.count], alpha: 0.55 + CGFloat(layer) * 0.18).cgColor)
            ctx.fillPath()
        }
        guard let image = ctx.makeImage() else { return Data() }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return Data() }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        CGImageDestinationFinalize(dest)
        return data as Data
    }
}
