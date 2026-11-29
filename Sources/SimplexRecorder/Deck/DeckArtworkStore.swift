import AppKit
import ImageIO
import UniformTypeIdentifiers

enum DeckArtworkStore {
    struct Import: Sendable {
        let artwork: DeckArtwork
        let data: Data
    }

    enum Failure: LocalizedError {
        case unsupported, tooLarge, unreadable

        var errorDescription: String? {
            switch self {
            case .unsupported: return "Wähle eine Bilddatei wie PNG, JPEG, HEIC, WebP oder GIF."
            case .tooLarge: return "Dieses Bild oder GIF überschreitet die Importgrenze."
            case .unreadable: return "Das Bild ließ sich nicht lesen."
            }
        }
    }

    private static let maxBytes = 10 * 1_024 * 1_024
    private static let cache: NSCache<NSUUID, NSData> = {
        let cache = NSCache<NSUUID, NSData>()
        cache.totalCostLimit = 12 * 1_024 * 1_024
        return cache
    }()
    private static let stillCache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.totalCostLimit = 14 * 1_024 * 1_024
        cache.countLimit = 48
        return cache
    }()
    private static let previewSizes = [96, 192, 320, 512, 768, 1_024]

    private static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SimplexSuite", isDirectory: true)
            .appendingPathComponent("Deck Artwork", isDirectory: true)
    }

    static func prepare(_ url: URL) throws -> Import {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true else { throw Failure.unreadable }
        guard let size = values.fileSize, size <= maxBytes else { throw Failure.tooLarge }
        let input = try Data(contentsOf: url, options: .mappedIfSafe)
        guard input.count <= maxBytes else { throw Failure.tooLarge }
        guard let source = CGImageSourceCreateWithData(input as CFData, nil),
              let sourceType = CGImageSourceGetType(source),
              let type = UTType(sourceType as String), type.conforms(to: .image),
              let size = dimensions(source, at: 0) else { throw Failure.unsupported }

        let frames = CGImageSourceGetCount(source)
        guard frames > 0 else { throw Failure.unreadable }
        if type == .gif && frames > 1 {
            guard input.count >= 10 else { throw Failure.unreadable }
            // The GIF logical screen is the canvas for all frames. Optimized frames can be smaller.
            let width = Int(input[6]) | Int(input[7]) << 8
            let height = Int(input[8]) | Int(input[9]) << 8
            guard width > 0, height > 0, frames <= 200, width <= 1_024, height <= 1_024,
                  width * height * frames <= 24_000_000 else { throw Failure.tooLarge }
            return Import(artwork: DeckArtwork(id: UUID(), format: .gif,
                                               aspect: Double(width) / Double(height)), data: input)
        }

        guard size.width <= 24_000, size.height <= 24_000, size.width * size.height <= 100_000_000 else {
            throw Failure.tooLarge
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1_024
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { throw Failure.unreadable }
        guard let png = CFDataCreateMutable(nil, 0),
              let destination = CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil) else {
            throw Failure.unreadable
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw Failure.unreadable }
        return Import(artwork: DeckArtwork(id: UUID(), format: .png,
                                           aspect: Double(image.width) / Double(image.height)), data: png as Data)
    }

    private static func dimensions(_ source: CGImageSource, at index: Int) -> (width: Int, height: Int)? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { return nil }
        return (width, height)
    }

    static func install(_ artwork: Import) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try artwork.data.write(to: folder.appendingPathComponent(artwork.artwork.fileName), options: .atomic)
        cache.setObject(artwork.data as NSData, forKey: artwork.artwork.id as NSUUID, cost: artwork.data.count)
    }

    static func data(for artwork: DeckArtwork, cacheData: Bool = true) -> Data? {
        if let data = cache.object(forKey: artwork.id as NSUUID) { return data as Data }
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(artwork.fileName), options: .mappedIfSafe),
              data.count <= maxBytes else { return nil }
        if cacheData {
            cache.setObject(data as NSData, forKey: artwork.id as NSUUID, cost: data.count)
        }
        return data
    }

    static func previewSize(_ pixels: Double) -> Int { previewSizes.first { Double($0) >= pixels } ?? 1_024 }

    static func still(for artwork: DeckArtwork, draft: Data?, pixels: Int) -> CGImage? {
        let key = previewKey(artwork, pixels: pixels)
        if draft == nil, let image = stillCache.object(forKey: key) { return image }
        guard let data = draft ?? data(for: artwork, cacheData: false),
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        if draft == nil { stillCache.setObject(image, forKey: key, cost: image.bytesPerRow * image.height) }
        return image
    }

    private static func previewKey(_ artwork: DeckArtwork, pixels: Int) -> NSString {
        "\(artwork.id.uuidString)/\(pixels)" as NSString
    }

    static func remove(_ artwork: DeckArtwork) {
        cache.removeObject(forKey: artwork.id as NSUUID)
        for pixels in previewSizes { stillCache.removeObject(forKey: previewKey(artwork, pixels: pixels)) }
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(artwork.fileName))
    }
}
