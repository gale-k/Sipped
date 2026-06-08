import Foundation
import SwiftUI
import SwiftData
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

enum ThumbnailCache {
    private static let memoryCache = NSCache<NSString, PlatformImage>()
    private static let fileManager = FileManager.default
    private static let diskFolderName = "DrinkThumbnails"
    private static var rollingChecksumCache: [String: UInt64] = [:]

    static func cachedImage(forKey key: String) -> PlatformImage? {
        let cacheKey = key as NSString
        if let image = memoryCache.object(forKey: cacheKey) {
            return image
        }

        guard let diskURL = diskURL(forKey: key),
              let data = try? Data(contentsOf: diskURL),
              let image = PlatformImage(data: data) else {
            return nil
        }
        memoryCache.setObject(image, forKey: cacheKey)
        return image
    }

    static func image(for data: Data, key: String, maxPixelSize: CGFloat) async -> PlatformImage? {
        if let image = cachedImage(forKey: key) {
            return image
        }

        let generated = await generatedThumbnail(for: data, maxPixelSize: maxPixelSize)

        guard let generated else { return nil }
        let diskWriteMs = store(generated.image, forKey: key)

        #if DEBUG
        logGenerationTimings(
            key: key,
            decodeMs: generated.decodeMs,
            resizeMs: generated.resizeMs,
            diskWriteMs: diskWriteMs,
            totalMs: generated.decodeMs + generated.resizeMs + diskWriteMs
        )
        #endif

        return generated.image
    }

    static func generatedThumbnail(for data: Data, maxPixelSize: CGFloat) async -> ThumbnailGenerationResult? {
        await Task.detached(priority: .utility) {
            makeThumbnail(from: data, maxPixelSize: maxPixelSize)
        }.value
    }

    @discardableResult
    static func store(_ image: PlatformImage, forKey key: String, persistToDisk: Bool = true) -> Double {
        memoryCache.setObject(image, forKey: key as NSString)
        let diskWriteMs = persistToDisk ? persist(image, forKey: key) : 0

        #if DEBUG
        if persistToDisk {
            logDiskWriteTiming(key: key, diskWriteMs: diskWriteMs)
        }
        #endif

        return diskWriteMs
    }

    static func warmImageIfNeeded(for data: Data, key: String, maxPixelSize: CGFloat) {
        guard cachedImage(forKey: key) == nil else { return }
        guard let generated = makeThumbnail(from: data, maxPixelSize: maxPixelSize) else { return }

        _ = store(generated.image, forKey: key)
    }

    static func key(for id: PersistentIdentifier, photoData: Data?, variant: String = "default") -> String? {
        guard let photoData else { return nil }
        // The key combines stable model identity with cheap image fingerprints so edited photos invalidate naturally.
        let idPart = String(describing: id).filter { $0.isLetter || $0.isNumber }
        let fingerprintSeed = "\(idPart)-\(photoData.count)"
        let checksum = cachedRollingChecksum(for: photoData, seed: fingerprintSeed)
        return "\(variant)-\(fingerprintSeed)-\(checksum)"
    }

    static func invalidate(for id: PersistentIdentifier) {
        let idPart = String(describing: id).filter { $0.isLetter || $0.isNumber }
        guard let directory = thumbnailDirectoryURL(),
              let urls = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            return
        }

        for url in urls where url.lastPathComponent.contains(idPart) {
            try? fileManager.removeItem(at: url)
        }
    }

    private static func persist(_ image: PlatformImage, forKey key: String) -> Double {
        guard let url = diskURL(forKey: key) else { return 0 }
        try? fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)

        let startedAt = CFAbsoluteTimeGetCurrent()
        #if canImport(UIKit)
        let data = image.jpegData(compressionQuality: 0.82)
        #elseif canImport(AppKit)
        let data = image.tiffRepresentation.flatMap { tiffData -> Data? in
            guard let bitmap = NSBitmapImageRep(data: tiffData) else { return nil }
            return bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.82])
        }
        #else
        let data: Data? = nil
        #endif

        if let data {
            try? data.write(to: url, options: [.atomic])
        }

        return (CFAbsoluteTimeGetCurrent() - startedAt) * 1000
    }

    private static func diskURL(forKey key: String) -> URL? {
        thumbnailDirectoryURL()?.appendingPathComponent(key).appendingPathExtension("jpg")
    }

    private static func thumbnailDirectoryURL() -> URL? {
        fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent(diskFolderName)
    }

    private static func cachedRollingChecksum(for data: Data, seed: String) -> UInt64 {
        if let cached = rollingChecksumCache[seed] {
            return cached
        }

        let checksum = rollingChecksum(data)
        rollingChecksumCache[seed] = checksum
        return checksum
    }

    private static func rollingChecksum(_ data: Data) -> UInt64 {
        data.enumerated().reduce(UInt64(1469598103934665603)) { result, pair in
            let mixed = result ^ UInt64(pair.element) ^ UInt64(pair.offset & 0xff)
            return mixed &* 1099511628211
        }
    }

    struct ThumbnailGenerationResult {
        let image: PlatformImage
        let decodeMs: Double
        let resizeMs: Double
    }

    nonisolated private static func makeThumbnail(from data: Data, maxPixelSize: CGFloat) -> ThumbnailGenerationResult? {
        #if canImport(UIKit)
        let decodeStartedAt = CFAbsoluteTimeGetCurrent()
        guard let source = UIImage(data: data) else { return nil }
        let decodeMs = (CFAbsoluteTimeGetCurrent() - decodeStartedAt) * 1000

        let longestSide = max(source.size.width, source.size.height)
        guard longestSide > 0 else {
            return ThumbnailGenerationResult(image: source, decodeMs: decodeMs, resizeMs: 0)
        }
        let scale = min(maxPixelSize / longestSide, 1)
        let size = CGSize(width: source.size.width * scale, height: source.size.height * scale)
        let resizeStartedAt = CFAbsoluteTimeGetCurrent()
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { _ in
            source.draw(in: CGRect(origin: .zero, size: size))
        }
        let resizeMs = (CFAbsoluteTimeGetCurrent() - resizeStartedAt) * 1000
        return ThumbnailGenerationResult(image: image, decodeMs: decodeMs, resizeMs: resizeMs)
        #elseif canImport(AppKit)
        let decodeStartedAt = CFAbsoluteTimeGetCurrent()
        guard let source = NSImage(data: data), source.size.width > 0, source.size.height > 0 else { return nil }
        let decodeMs = (CFAbsoluteTimeGetCurrent() - decodeStartedAt) * 1000

        let longestSide = max(source.size.width, source.size.height)
        let scale = min(maxPixelSize / longestSide, 1)
        let size = NSSize(width: source.size.width * scale, height: source.size.height * scale)
        let resizeStartedAt = CFAbsoluteTimeGetCurrent()
        let thumbnail = NSImage(size: size)
        thumbnail.lockFocus()
        source.draw(in: NSRect(origin: .zero, size: size), from: .zero, operation: .copy, fraction: 1)
        thumbnail.unlockFocus()
        let resizeMs = (CFAbsoluteTimeGetCurrent() - resizeStartedAt) * 1000
        return ThumbnailGenerationResult(image: thumbnail, decodeMs: decodeMs, resizeMs: resizeMs)
        #else
        return nil
        #endif
    }

    #if DEBUG
    private static func logGenerationTimings(
        key: String,
        decodeMs: Double,
        resizeMs: Double,
        diskWriteMs: Double,
        totalMs: Double
    ) {
        let decode = String(format: "%.1f", decodeMs)
        let resize = String(format: "%.1f", resizeMs)
        let write = String(format: "%.1f", diskWriteMs)
        let total = String(format: "%.1f", totalMs)
        print("ThumbnailCache generated \(key) decode=\(decode)ms resize=\(resize)ms diskWrite=\(write)ms total=\(total)ms")
    }

    private static func logDiskWriteTiming(key: String, diskWriteMs: Double) {
        let write = String(format: "%.1f", diskWriteMs)
        print("ThumbnailCache stored \(key) diskWrite=\(write)ms")
    }
    #endif
}

struct CachedDrinkThumbnail: View {
    let photoData: Data?
    let cacheKey: String?
    var maxPixelSize: CGFloat = 360
    @ViewBuilder var placeholder: () -> AnyView

    @State private var image: PlatformImage?

    var body: some View {
        Group {
            if let image {
                platformImage(image)
                    .resizable()
                    .scaledToFill()
                    .clipped()
                    .themedImageTint()
            } else {
                placeholder()
            }
        }
        .task(id: cacheKey) {
            guard let photoData, let cacheKey else {
                image = nil
                return
            }

            if let cached = ThumbnailCache.cachedImage(forKey: cacheKey) {
                image = cached
                return
            }

            image = await ThumbnailCache.image(for: photoData, key: cacheKey, maxPixelSize: maxPixelSize)
        }
    }

    private func platformImage(_ image: PlatformImage) -> Image {
        #if canImport(UIKit)
        return Image(uiImage: image)
        #elseif canImport(AppKit)
        return Image(nsImage: image)
        #endif
    }
}
