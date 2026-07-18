import XCTest
@testable import Sipped

#if canImport(AppKit)
import AppKit

@MainActor
final class ThumbnailCacheTests: XCTestCase {
    func testGeneratedThumbnailBoundsTheLongestSide() async throws {
        let source = makeImage(size: NSSize(width: 1_200, height: 600))
        let data = try XCTUnwrap(source.tiffRepresentation)

        let generatedValue = await ThumbnailCache.generatedThumbnail(
            for: data,
            maxPixelSize: 240
        )
        let generated = try XCTUnwrap(generatedValue)

        XCTAssertLessThanOrEqual(max(generated.image.size.width, generated.image.size.height), 240.5)
        XCTAssertEqual(generated.image.size.width / generated.image.size.height, 2, accuracy: 0.02)
    }

    func testImageReturnsMemoryEntryWithoutRequiringDiskPersistence() async throws {
        let source = makeImage(size: NSSize(width: 320, height: 180))
        let data = try XCTUnwrap(source.tiffRepresentation)
        let key = "thumbnail-cache-test-\(UUID().uuidString)"
        ThumbnailCache.store(source, forKey: key, persistToDisk: false)

        let cachedValue = await ThumbnailCache.image(
            for: data,
            key: key,
            maxPixelSize: 100
        )
        let cached = try XCTUnwrap(cachedValue)

        // A memory hit should preserve the stored representation instead of regenerating it at
        // the requested miss-only size. The lookup itself now executes away from MainActor.
        XCTAssertEqual(cached.size.width, source.size.width, accuracy: 0.5)
        XCTAssertEqual(cached.size.height, source.size.height, accuracy: 0.5)
    }

    private func makeImage(size: NSSize) -> NSImage {
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.systemGreen.setFill()
        NSRect(origin: .zero, size: size).fill()
        image.unlockFocus()
        return image
    }
}
#endif
