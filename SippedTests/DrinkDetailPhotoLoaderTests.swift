import XCTest
@testable import Sipped

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

@MainActor
final class DrinkDetailPhotoLoaderTests: XCTestCase {
    func testNewRequestImmediatelyStopsPresentingPreviousPhoto() async throws {
        let loader = DrinkDetailPhotoLoader()
        let first = request(key: "first")
        let second = request(key: "second")
        let firstImage = makeImage(color: .first)

        await loader.load(first) { _ in firstImage }

        XCTAssertEqual(loader.displayedPhoto(for: first)?.cacheKey, first.cacheKey)
        XCTAssertNil(loader.displayedPhoto(for: second))
    }

    func testLatePreviousResultCannotReplaceCurrentPhoto() async throws {
        let loader = DrinkDetailPhotoLoader()
        let first = request(key: "late-first")
        let second = request(key: "current-second")
        let firstImage = makeImage(color: .first)
        let secondImage = makeImage(color: .second)

        let firstTask = Task {
            await loader.load(first) { _ in
                try? await Task.sleep(for: .milliseconds(90))
                return firstImage
            }
        }
        try await Task.sleep(for: .milliseconds(10))
        let secondTask = Task {
            await loader.load(second) { _ in
                try? await Task.sleep(for: .milliseconds(10))
                return secondImage
            }
        }

        await secondTask.value
        await firstTask.value

        XCTAssertEqual(loader.loadedPhoto?.cacheKey, second.cacheKey)
        XCTAssertTrue(loader.loadedPhoto?.image === secondImage)
    }

    func testCancelledRequestCannotPublishItsDecodedImage() async {
        let loader = DrinkDetailPhotoLoader()
        let cancelled = request(key: "cancelled")
        let cancelledImage = makeImage(color: .first)

        let task = Task {
            await loader.load(cancelled) { _ in
                // Swallowing sleep cancellation deliberately simulates a platform decode that was
                // already underway and still returns a value after its view task was cancelled.
                try? await Task.sleep(for: .milliseconds(100))
                return cancelledImage
            }
        }
        await Task.yield()
        task.cancel()
        await task.value

        XCTAssertNil(loader.loadedPhoto)
    }

    func testMemoryHitCanRenderWithoutAwaitingLoadTask() {
        let loader = DrinkDetailPhotoLoader()
        let cached = request(key: "memory-\(UUID().uuidString)")
        let image = makeImage(color: .second)
        ThumbnailCache.store(image, forKey: cached.cacheKey, persistToDisk: false)

        XCTAssertTrue(loader.displayedPhoto(for: cached)?.image === image)
    }

    func testUnavailableAssetCanBeRetriedAfterHydration() async {
        let loader = DrinkDetailPhotoLoader()
        let delayed = request(key: "delayed-hydration")
        let hydratedImage = makeImage(color: .second)

        await loader.load(delayed) { _ in nil }
        XCTAssertTrue(loader.isUnavailable(for: delayed))
        XCTAssertNil(loader.loadedPhoto)

        await loader.load(delayed) { _ in hydratedImage }

        XCTAssertFalse(loader.isUnavailable(for: delayed))
        XCTAssertTrue(loader.loadedPhoto?.image === hydratedImage)
    }

    func testPrefetchPlannerReturnsOnlyImmediateNeighbours() {
        XCTAssertEqual(
            DrinkDetailPhotoPrefetchPlanner.adjacentIndices(currentIndex: 2, count: 5),
            [1, 3]
        )
        XCTAssertEqual(
            DrinkDetailPhotoPrefetchPlanner.adjacentIndices(currentIndex: 0, count: 5),
            [1]
        )
        XCTAssertEqual(
            DrinkDetailPhotoPrefetchPlanner.adjacentIndices(currentIndex: 4, count: 5),
            [3]
        )
        XCTAssertTrue(
            DrinkDetailPhotoPrefetchPlanner.adjacentIndices(currentIndex: nil, count: 5).isEmpty
        )
    }

    private func request(key: String) -> DrinkDetailPhotoRequest {
        DrinkDetailPhotoRequest(
            photoData: Data([0x53, 0x49, 0x50, 0x50, 0x45, 0x44]),
            cacheKey: key,
            maxPixelSize: 320,
            accessibilityLabel: "Photo for \(key)"
        )
    }

    private enum TestImageColor: Equatable {
        case first
        case second
    }

    private func makeImage(color: TestImageColor) -> PlatformImage {
        let size = CGSize(width: 40, height: 60)
        #if canImport(UIKit)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            (color == .first ? UIColor.systemRed : UIColor.systemBlue).setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        #elseif canImport(AppKit)
        let image = NSImage(size: size)
        image.lockFocus()
        (color == .first ? NSColor.systemRed : NSColor.systemBlue).setFill()
        NSRect(origin: .zero, size: size).fill()
        image.unlockFocus()
        return image
        #endif
    }
}
