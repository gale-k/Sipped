import XCTest
import SwiftData
@testable import Sipped

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

@MainActor
final class ThumbnailCacheTests: XCTestCase {
    func testGeneratedThumbnailBoundsTheLongestSide() async throws {
        let source = makeImage(size: CGSize(width: 1_200, height: 600))
        let data = try imageData(for: source)

        let generatedValue = await ThumbnailCache.generatedThumbnail(
            for: data,
            maxPixelSize: 240
        )
        let generated = try XCTUnwrap(generatedValue)

        XCTAssertLessThanOrEqual(max(generated.image.size.width, generated.image.size.height), 240.5)
        XCTAssertEqual(generated.image.size.width / generated.image.size.height, 2, accuracy: 0.02)
    }

    func testGeneratedPortraitThumbnailPreservesAspectRatio() async throws {
        let source = makeImage(size: CGSize(width: 600, height: 1_200))
        let data = try imageData(for: source)

        let generatedValue = await ThumbnailCache.generatedThumbnail(
            for: data,
            maxPixelSize: 300
        )
        let generated = try XCTUnwrap(generatedValue)

        XCTAssertLessThanOrEqual(max(generated.image.size.width, generated.image.size.height), 300.5)
        XCTAssertEqual(generated.image.size.width / generated.image.size.height, 0.5, accuracy: 0.02)
    }

    func testImageReturnsMemoryEntryWithoutRequiringDiskPersistence() async throws {
        let source = makeImage(size: CGSize(width: 320, height: 180))
        let data = try imageData(for: source)
        let key = "thumbnail-cache-test-\(UUID().uuidString)"
        ThumbnailCache.store(source, forKey: key, persistToDisk: false)

        let cachedResult = await ThumbnailCache.imageResult(
            for: data,
            key: key,
            maxPixelSize: 100
        )
        let cached = try XCTUnwrap(cachedResult)

        // A memory hit should preserve the staged representation instead of regenerating it at
        // the requested miss-only size merely because there is intentionally no disk copy.
        XCTAssertEqual(cached.source, .memory)
        XCTAssertEqual(cached.image.size.width, source.size.width, accuracy: 0.5)
        XCTAssertEqual(cached.image.size.height, source.size.height, accuracy: 0.5)
    }

    func testImageResultReportsGenuineGeneration() async throws {
        let source = makeImage(size: CGSize(width: 240, height: 480))
        let data = try imageData(for: source)
        let key = "thumbnail-generation-source-\(UUID().uuidString)"

        let generatedResult = await ThumbnailCache.imageResult(
            for: data,
            key: key,
            maxPixelSize: 120
        )
        let generated = try XCTUnwrap(generatedResult)

        XCTAssertEqual(generated.source, .generated)
        XCTAssertLessThanOrEqual(
            max(generated.image.size.width, generated.image.size.height),
            120.5
        )
    }

    func testInvalidatingDeletedCanRemovesKnownMemoryThumbnail() throws {
        let container = try SippedStoreConfiguration.makeV4TestContainer()
        let can = Can(name: "Delete photo cache", brandIDRaw: BrandID.monsterEnergy.rawValue)
        container.mainContext.insert(can)
        try container.mainContext.save()
        let key = try XCTUnwrap(
            ThumbnailCache.key(
                for: can.persistentModelID,
                photoRevision: can.photoRevision,
                photoData: Data([1]),
                variant: "grid"
            )
        )
        let image = makeImage(size: CGSize(width: 80, height: 120))
        ThumbnailCache.store(image, forKey: key, persistToDisk: false)
        XCTAssertNotNil(ThumbnailCache.memoryImage(forKey: key))

        ThumbnailCache.invalidate(for: can.persistentModelID)

        // Memory cleanup is synchronous even though regenerable disk files are removed off-main.
        XCTAssertNil(ThumbnailCache.memoryImage(forKey: key))
    }

    private func makeImage(size: CGSize) -> PlatformImage {
        #if canImport(UIKit)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.systemGreen.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        #elseif canImport(AppKit)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.systemGreen.setFill()
        NSRect(origin: .zero, size: size).fill()
        image.unlockFocus()
        return image
        #endif
    }

    private func imageData(for image: PlatformImage) throws -> Data {
        #if canImport(UIKit)
        return try XCTUnwrap(image.pngData())
        #elseif canImport(AppKit)
        return try XCTUnwrap(image.tiffRepresentation)
        #endif
    }
}
