import Foundation
import ImageIO
import SwiftUI
import SwiftData
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

enum ThumbnailCache {
    // NSCache and FileManager are thread-safe for these independent cache operations. Marking the
    // shared handles nonisolated keeps disk and bitmap work off the app's default MainActor.
    nonisolated(unsafe) private static let memoryCache: NSCache<NSString, PlatformImage> = {
        let cache = NSCache<NSString, PlatformImage>()
        // Decoded hero images are several megabytes each. A byte-cost ceiling keeps nearby and
        // recently viewed photos fast without allowing a large collection to remain resident.
        cache.totalCostLimit = 64 * 1_024 * 1_024
        cache.countLimit = 64
        return cache
    }()
    nonisolated private static let stagedImageLock = NSLock()
    nonisolated(unsafe) private static var stagedImages: [String: PlatformImage] = [:]
    nonisolated(unsafe) private static var stagedImageOrder: [String] = []
    nonisolated private static let knownKeyLock = NSLock()
    nonisolated(unsafe) private static var knownKeysByModelID: [String: Set<String>] = [:]
    nonisolated(unsafe) private static let fileManager = FileManager.default
    nonisolated private static let diskFolderName = "DrinkThumbnails"

    nonisolated static func memoryImage(forKey key: String) -> PlatformImage? {
        // NSCache may evict an unpersisted form preview immediately under test-host or system
        // pressure. A tiny bounded strong tier preserves only those staged images until their key
        // is replaced, while normal persisted thumbnails retain NSCache's automatic eviction.
        if let staged = stagedImageLock.withLock({ stagedImages[key] }) {
            return staged
        }
        // NSCache lookups are thread-safe and do no file or bitmap work, so an existing thumbnail
        // can be returned immediately without scheduling and awaiting a detached utility task.
        return memoryCache.object(forKey: key as NSString)
    }

    nonisolated static func cachedImage(forKey key: String) -> PlatformImage? {
        if let image = memoryImage(forKey: key) {
            return image
        }
        return diskImage(forKey: key)
    }

    nonisolated private static func diskImage(forKey key: String) -> PlatformImage? {
        guard let diskURL = diskURL(forKey: key),
              let data = try? Data(contentsOf: diskURL),
              let image = decodedPersistedImage(from: data) else {
            return nil
        }
        memoryCache.setObject(image, forKey: key as NSString, cost: decodedByteCost(of: image))
        return image
    }

    // The typed result keeps cache provenance beside the bitmap so Can Detail can distinguish a
    // synchronous memory hit, a detached disk hit, and a genuine generation pass in its timings.
    nonisolated static func imageResult(
        for data: Data,
        key: String,
        maxPixelSize: CGFloat
    ) async -> LoadResult? {
        // Preserve an exact in-memory representation before crossing an async boundary. This is
        // especially important for staged previews that intentionally have no disk copy yet.
        if let memoryImage = memoryImage(forKey: key) {
            return LoadResult(image: memoryImage, source: .memory)
        }

        // Only the remaining disk read and bitmap decoding need a utility task; keeping those off
        // MainActor prevents the first visible persisted thumbnail from stalling scrolling.
        let lookupWorker = Task.detached(priority: .utility) { () -> LoadResult? in
            // A bounded neighbour prefetch can populate memory after the caller's first lookup.
            if let racedMemoryImage = memoryImage(forKey: key) {
                return LoadResult(image: racedMemoryImage, source: .memory)
            }
            return diskImage(forKey: key).map { LoadResult(image: $0, source: .disk) }
        }
        let cached = await withTaskCancellationHandler {
            await lookupWorker.value
        } onCancel: {
            lookupWorker.cancel()
        }
        guard !Task.isCancelled else { return nil }
        if let cached {
            return cached
        }

        let generated = await generatedThumbnail(for: data, maxPixelSize: maxPixelSize)

        // A replaced image cancels its view task; do not write that obsolete thumbnail after
        // invalidation has already removed the old cache entry.
        guard !Task.isCancelled, let generated else { return nil }
        let storeWorker = Task.detached(priority: .utility) {
            guard !Task.isCancelled else { return nil as ThumbnailStoreResult? }
            let diskWriteMs = store(generated.image, forKey: key)
            return ThumbnailStoreResult(image: generated.image, diskWriteMs: diskWriteMs)
        }
        let stored = await withTaskCancellationHandler {
            await storeWorker.value
        } onCancel: {
            storeWorker.cancel()
        }
        guard !Task.isCancelled, let stored else { return nil }

        #if DEBUG
        logGenerationTimings(
            key: key,
            decodeMs: generated.decodeMs,
            resizeMs: generated.resizeMs,
            diskWriteMs: stored.diskWriteMs,
            totalMs: generated.decodeMs + generated.resizeMs + stored.diskWriteMs
        )
        #endif

        return LoadResult(image: stored.image, source: .generated)
    }

    nonisolated static func image(
        for data: Data,
        key: String,
        maxPixelSize: CGFloat
    ) async -> PlatformImage? {
        await imageResult(for: data, key: key, maxPixelSize: maxPixelSize)?.image
    }

    nonisolated static func generatedThumbnail(for data: Data, maxPixelSize: CGFloat) async -> ThumbnailGenerationResult? {
        let worker = Task.detached(priority: .utility) {
            makeThumbnail(from: data, maxPixelSize: maxPixelSize)
        }
        return await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    nonisolated static func prefetch(_ requests: [Request]) async {
        // Detail navigation supplies at most the immediate previous and next photos. Keeping the
        // bound here as well prevents future callers from turning prefetch into collection-wide work.
        await withTaskGroup(of: Void.self) { group in
            for request in requests.prefix(2) {
                group.addTask {
                    guard !Task.isCancelled else { return }
                    _ = await image(
                        for: request.photoData,
                        key: request.key,
                        maxPixelSize: CGFloat(request.maxPixelSize)
                    )
                }
            }
            await group.waitForAll()
        }
    }

    @discardableResult
    nonisolated static func store(_ image: PlatformImage, forKey key: String, persistToDisk: Bool = true) -> Double {
        memoryCache.setObject(image, forKey: key as NSString, cost: decodedByteCost(of: image))
        stagedImageLock.withLock {
            stagedImages[key] = persistToDisk ? nil : image
            stagedImageOrder.removeAll { $0 == key }
            if !persistToDisk { stagedImageOrder.append(key) }
            while stagedImageOrder.count > 16 {
                stagedImages[stagedImageOrder.removeFirst()] = nil
            }
        }
        let diskWriteMs = persistToDisk ? persist(image, forKey: key) : 0

        #if DEBUG
        if persistToDisk {
            logDiskWriteTiming(key: key, diskWriteMs: diskWriteMs)
        }
        #endif

        return diskWriteMs
    }

    nonisolated static func key(
        for id: PersistentIdentifier,
        photoRevision: UUID,
        photoData: Data?,
        variant: String = "default"
    ) -> String? {
        guard photoData != nil else { return nil }
        // The persisted revision changes only during a photo mutation, avoiding a full Data scan
        // whenever SwiftUI reevaluates a thumbnail-bearing view.
        let idPart = String(describing: id).filter { $0.isLetter || $0.isNumber }
        let key = "\(variant)-\(idPart)-\(photoRevision.uuidString)"
        _ = knownKeyLock.withLock {
            knownKeysByModelID[idPart, default: []].insert(key)
        }
        return key
    }

    nonisolated static func invalidate(for id: PersistentIdentifier) {
        let idPart = String(describing: id).filter { $0.isLetter || $0.isNumber }
        let knownKeys = knownKeyLock.withLock {
            knownKeysByModelID.removeValue(forKey: idPart) ?? []
        }
        // Remove known decoded and staged variants synchronously. A deleted can must not leave its
        // photo retained in the process merely because disk cleanup happens on a utility task.
        for key in knownKeys {
            memoryCache.removeObject(forKey: key as NSString)
        }
        stagedImageLock.withLock {
            for key in knownKeys {
                stagedImages[key] = nil
            }
            stagedImageOrder.removeAll { knownKeys.contains($0) }
        }
        Task.detached(priority: .utility) {
            removeDiskThumbnails(matching: idPart)
        }
    }

    nonisolated private static func removeDiskThumbnails(matching idPart: String) {
        guard let directory = thumbnailDirectoryURL(),
              let urls = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            return
        }

        for url in urls where url.lastPathComponent.contains(idPart) {
            try? fileManager.removeItem(at: url)
        }
    }

    nonisolated private static func persist(_ image: PlatformImage, forKey key: String) -> Double {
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
            guard !Task.isCancelled else { return 0 }
            try? data.write(to: url, options: [.atomic])
            // If cancellation arrived during the atomic encode/write, remove the obsolete file so
            // it cannot reappear after a replacement invalidated the previous thumbnail key.
            if Task.isCancelled {
                try? fileManager.removeItem(at: url)
                return 0
            }
        }

        return (CFAbsoluteTimeGetCurrent() - startedAt) * 1000
    }

    nonisolated private static func diskURL(forKey key: String) -> URL? {
        thumbnailDirectoryURL()?.appendingPathComponent(key).appendingPathExtension("jpg")
    }

    nonisolated private static func thumbnailDirectoryURL() -> URL? {
        fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent(diskFolderName)
    }

    struct ThumbnailGenerationResult: @unchecked Sendable {
        let image: PlatformImage
        let decodeMs: Double
        let resizeMs: Double
    }

    nonisolated enum LoadSource: String, Sendable {
        case memory
        case disk
        case generated
    }

    // Platform image classes do not declare Sendable. The decode has completed before this
    // immutable reference crosses back from the utility worker to its requesting actor.
    nonisolated struct LoadResult: @unchecked Sendable {
        let image: PlatformImage
        let source: LoadSource
    }

    struct Request: Sendable {
        let photoData: Data
        let key: String
        let maxPixelSize: Double
    }

    // Platform image classes are reference types without Sendable declarations. This private
    // wrapper documents the controlled hand-off from the utility task back to the requesting view.
    private struct ThumbnailStoreResult: @unchecked Sendable {
        let image: PlatformImage
        let diskWriteMs: Double
    }

    nonisolated private static func makeThumbnail(from data: Data, maxPixelSize: CGFloat) -> ThumbnailGenerationResult? {
        guard !Task.isCancelled else { return nil }
        let decodeStartedAt = CFAbsoluteTimeGetCurrent()
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
        let decodeMs = (CFAbsoluteTimeGetCurrent() - decodeStartedAt) * 1000

        let thumbnailOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(Int(maxPixelSize.rounded(.up)), 1),
        ] as CFDictionary
        guard !Task.isCancelled else { return nil }
        let resizeStartedAt = CFAbsoluteTimeGetCurrent()
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions) else { return nil }
        let resizeMs = (CFAbsoluteTimeGetCurrent() - resizeStartedAt) * 1000
        return ThumbnailGenerationResult(
            image: platformImage(from: cgImage),
            decodeMs: decodeMs,
            resizeMs: resizeMs
        )
    }

    nonisolated private static func decodedPersistedImage(from data: Data) -> PlatformImage? {
        // Disk thumbnails are already bounded. Creating the CGImage with immediate caching forces
        // JPEG decode to finish inside the detached lookup task instead of on SwiftUI's main thread.
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
        let decodeOptions = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        guard let cgImage = CGImageSourceCreateImageAtIndex(source, 0, decodeOptions) else { return nil }
        return platformImage(from: cgImage)
    }

    nonisolated private static func platformImage(from cgImage: CGImage) -> PlatformImage {
        #if canImport(UIKit)
        UIImage(cgImage: cgImage, scale: 1, orientation: .up)
        #elseif canImport(AppKit)
        NSImage(
            cgImage: cgImage,
            size: NSSize(width: CGFloat(cgImage.width), height: CGFloat(cgImage.height))
        )
        #endif
    }

    nonisolated private static func decodedByteCost(of image: PlatformImage) -> Int {
        #if canImport(UIKit)
        if let cgImage = image.cgImage {
            return cgImage.bytesPerRow * cgImage.height
        }
        return Int(image.size.width * image.scale * image.size.height * image.scale * 4)
        #elseif canImport(AppKit)
        var proposedRect = NSRect(origin: .zero, size: image.size)
        if let cgImage = image.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil) {
            return cgImage.bytesPerRow * cgImage.height
        }
        return Int(image.size.width * image.size.height * 4)
        #endif
    }

    #if DEBUG
    nonisolated private static func logGenerationTimings(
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

    nonisolated private static func logDiskWriteTiming(key: String, diskWriteMs: Double) {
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
    @State private var loadedKey: String?

    // Resolve a warmed image synchronously for the very first body. State alone starts nil even
    // on a cache hit, which otherwise flashes the placeholder until SwiftUI starts its task.
    private var displayedImage: PlatformImage? {
        if let cacheKey, let cached = ThumbnailCache.memoryImage(forKey: cacheKey) { return cached }
        return loadedKey == cacheKey ? image : nil
    }

    var body: some View {
        Group {
            if let image = displayedImage {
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
            // Never leave the previous key's artwork on screen while a replacement is loading.
            image = nil
            loadedKey = nil
            guard let photoData, let cacheKey else {
                return
            }

            // `image` performs the single cache lookup and only generates on a genuine miss.
            let generated = await ThumbnailCache.image(for: photoData, key: cacheKey, maxPixelSize: maxPixelSize)
            // `.task(id:)` cancels the previous load when a photo changes, but decoding may finish
            // after cancellation. Do not let that older task overwrite the current thumbnail.
            guard !Task.isCancelled else { return }
            loadedKey = cacheKey
            image = generated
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
