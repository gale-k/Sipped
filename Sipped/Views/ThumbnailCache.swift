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

        let startedAt = CFAbsoluteTimeGetCurrent()
        let generated = await Task.detached(priority: .utility) {
            makeThumbnail(from: data, maxPixelSize: maxPixelSize)
        }.value

        guard let generated else { return nil }
        memoryCache.setObject(generated, forKey: key as NSString)
        persist(generated, forKey: key)

        #if DEBUG
        let duration = (CFAbsoluteTimeGetCurrent() - startedAt) * 1000
        if duration > 8 {
            print("ThumbnailCache generated \(key) in \(String(format: "%.1f", duration))ms")
        }
        #endif

        return generated
    }

    static func store(_ image: PlatformImage, forKey key: String) {
        memoryCache.setObject(image, forKey: key as NSString)
        persist(image, forKey: key)
    }

    static func warmImageIfNeeded(for data: Data, key: String, maxPixelSize: CGFloat) {
        guard cachedImage(forKey: key) == nil else { return }
        guard let generated = makeThumbnail(from: data, maxPixelSize: maxPixelSize) else { return }

        memoryCache.setObject(generated, forKey: key as NSString)
        persist(generated, forKey: key)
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

    private static func persist(_ image: PlatformImage, forKey key: String) {
        guard let url = diskURL(forKey: key) else { return }
        try? fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)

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

    nonisolated private static func makeThumbnail(from data: Data, maxPixelSize: CGFloat) -> PlatformImage? {
        #if canImport(UIKit)
        guard let source = UIImage(data: data) else { return nil }
        let longestSide = max(source.size.width, source.size.height)
        guard longestSide > 0 else { return source }
        let scale = min(maxPixelSize / longestSide, 1)
        let size = CGSize(width: source.size.width * scale, height: source.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            source.draw(in: CGRect(origin: .zero, size: size))
        }
        #elseif canImport(AppKit)
        guard let source = NSImage(data: data), source.size.width > 0, source.size.height > 0 else { return nil }
        let longestSide = max(source.size.width, source.size.height)
        let scale = min(maxPixelSize / longestSide, 1)
        let size = NSSize(width: source.size.width * scale, height: source.size.height * scale)
        let thumbnail = NSImage(size: size)
        thumbnail.lockFocus()
        source.draw(in: NSRect(origin: .zero, size: size), from: .zero, operation: .copy, fraction: 1)
        thumbnail.unlockFocus()
        return thumbnail
        #else
        return nil
        #endif
    }
}

struct CachedDrinkThumbnail: View {
    let photoData: Data?
    let cacheKey: String?
    var maxPixelSize: CGFloat = 360
    @ViewBuilder var placeholder: () -> AnyView

    @AppStorage(SippedAppTheme.storageKey) private var appThemeRaw: String = SippedAppTheme.classic.rawValue
    @AppStorage(SippedImageTintPreference.enabledStorageKey) private var imageTintEnabled: Bool = false
    @AppStorage(SippedImageTintPreference.intensityStorageKey) private var imageTintIntensity: Double = 0.25
    @State private var image: PlatformImage?

    private var appTheme: SippedAppTheme {
        SippedAppTheme(rawValue: appThemeRaw) ?? .classic
    }

    private var tintCacheSignature: String? {
        SippedImageTintPreference.cacheSignature(
            theme: appTheme,
            isEnabled: imageTintEnabled,
            intensity: imageTintIntensity
        )
    }

    private var resolvedCacheKey: String? {
        guard let cacheKey else { return nil }
        guard let tintCacheSignature else { return cacheKey }

        // Tinted thumbnails need their own cache namespace so theme or intensity changes do not
        // accidentally reuse the untinted bitmap that was generated for the same source photo.
        return "\(cacheKey)-tint-\(tintCacheSignature)"
    }

    var body: some View {
        Group {
            if let image {
                Image(platformImage: image)
                    .resizable()
                    .scaledToFill()
                    .clipped()
            } else {
                placeholder()
            }
        }
        .task(id: resolvedCacheKey) {
            guard let photoData, let cacheKey else {
                image = nil
                return
            }

            if let resolvedCacheKey,
               let cached = ThumbnailCache.cachedImage(forKey: resolvedCacheKey) {
                image = cached
                return
            }

            let baseImage = await ThumbnailCache.image(for: photoData, key: cacheKey, maxPixelSize: maxPixelSize)

            guard let baseImage else {
                image = nil
                return
            }

            guard imageTintEnabled, let resolvedCacheKey else {
                image = baseImage
                return
            }

            let tintScale = SippedImageTintPreference.tintScale(for: imageTintIntensity)
            if let tintedImage = await MainActor.run(body: {
                SippedTintedImageRenderer.render(baseImage, accentColor: appTheme.accent, tintScale: tintScale)
            }) {
                ThumbnailCache.store(tintedImage, forKey: resolvedCacheKey)
                image = tintedImage
            } else {
                image = baseImage
            }
        }
    }
}
