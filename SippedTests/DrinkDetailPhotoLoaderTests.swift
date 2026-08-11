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
        XCTAssertEqual(loader.phase, .idle)
        XCTAssertFalse(loader.shouldShowProgress(for: cancelled))
        XCTAssertFalse(loader.isUnavailable(for: cancelled))
    }

    func testMemoryHitCanRenderWithoutAwaitingLoadTask() {
        let loader = DrinkDetailPhotoLoader()
        let cached = request(key: "memory-\(UUID().uuidString)")
        let image = makeImage(color: .second)
        ThumbnailCache.store(image, forKey: cached.cacheKey, persistToDisk: false)

        XCTAssertTrue(loader.displayedPhoto(for: cached)?.image === image)
        XCTAssertEqual(loader.resolvedPhase(for: cached), .ready(key: cached.cacheKey, source: .memory))
    }

    func testUnavailableAssetCanBeRetriedAfterHydration() async {
        let loader = DrinkDetailPhotoLoader()
        let delayed = request(key: "delayed-hydration")
        let hydratedImage = makeImage(color: .second)

        await loader.load(delayed) { _ in nil }
        XCTAssertTrue(loader.isUnavailable(for: delayed))
        XCTAssertNil(loader.loadedPhoto)
        XCTAssertEqual(loader.phase, .unavailable(key: delayed.cacheKey))

        await loader.load(delayed) { _ in hydratedImage }

        XCTAssertFalse(loader.isUnavailable(for: delayed))
        XCTAssertTrue(loader.loadedPhoto?.image === hydratedImage)
        XCTAssertEqual(loader.phase, .ready(key: delayed.cacheKey, source: .provided))
    }

    func testFastResultNeverPublishesProgress() async {
        let progressGate = AsyncTestGate()
        let loader = DrinkDetailPhotoLoader(waitBeforeShowingProgress: {
            await progressGate.wait()
            return true
        })
        let fast = request(key: "fast-result")
        let image = makeImage(color: .first)

        await loader.load(fast) { _ in image }
        XCTAssertEqual(loader.phase, .ready(key: fast.cacheKey, source: .provided))
        XCTAssertFalse(loader.shouldShowProgress(for: fast))

        // Release the cancelled threshold task so the test does not retain a suspended
        // continuation; its cancellation/key checks must still prevent a late spinner.
        await progressGate.open()
        await Task.yield()
        XCTAssertFalse(loader.shouldShowProgress(for: fast))
    }

    func testGenuineMissPublishesProgressOnlyAfterThresholdGate() async {
        let progressGate = AsyncTestGate()
        let imageGate = AsyncTestGate()
        let loader = DrinkDetailPhotoLoader(waitBeforeShowingProgress: {
            await progressGate.wait()
            return true
        })
        let slow = request(key: "slow-result")
        let image = makeImage(color: .second)

        let task = Task {
            await loader.load(slow) { _ in
                await imageGate.wait()
                return image
            }
        }
        await progressGate.waitUntilSuspended()
        XCTAssertEqual(loader.phase, .loading(key: slow.cacheKey))
        XCTAssertFalse(loader.shouldShowProgress(for: slow))

        await progressGate.open()
        await waitUntil { loader.phase == .progress(key: slow.cacheKey) }
        XCTAssertTrue(loader.shouldShowProgress(for: slow))

        await imageGate.open()
        await task.value
        XCTAssertEqual(loader.phase, .ready(key: slow.cacheKey, source: .provided))
        XCTAssertFalse(loader.shouldShowProgress(for: slow))
    }

    func testCancellationClearsAlreadyVisibleProgressWithoutAReplacementRequest() async {
        let progressGate = AsyncTestGate()
        let imageGate = AsyncTestGate()
        let loader = DrinkDetailPhotoLoader(waitBeforeShowingProgress: {
            await progressGate.wait()
            return true
        })
        let cancelled = request(key: "cancel-visible-progress")

        let task = Task {
            await loader.load(cancelled) { _ in
                await imageGate.wait()
                return nil
            }
        }
        await progressGate.waitUntilSuspended()
        await progressGate.open()
        await waitUntil { loader.phase == .progress(key: cancelled.cacheKey) }

        task.cancel()
        await waitUntil { loader.phase == .idle }
        XCTAssertFalse(loader.shouldShowProgress(for: cancelled))
        XCTAssertFalse(loader.isUnavailable(for: cancelled))

        // The fake decode deliberately ignores cancellation. Releasing its gate proves that a late
        // nil result cannot turn the cancelled request into an unavailable retry state.
        await imageGate.open()
        await task.value
        XCTAssertEqual(loader.phase, .idle)
        XCTAssertFalse(loader.isUnavailable(for: cancelled))
    }

    func testCancelledAttemptCannotClearANewerRetryForTheSameCacheKey() async {
        let progressGate = AsyncTestGate()
        let oldImageGate = AsyncTestGate()
        let retryImageGate = AsyncTestGate()
        let loader = DrinkDetailPhotoLoader(waitBeforeShowingProgress: {
            await progressGate.wait()
            return true
        })
        let retried = request(key: "same-key-retry")
        let retryImage = makeImage(color: .second)

        let oldTask = Task {
            await loader.load(retried) { _ in
                // This provider models a decode that ignores cancellation and returns after the
                // replacement attempt has already claimed the same cache key.
                await oldImageGate.wait()
                return nil
            }
        }
        await oldImageGate.waitUntilSuspended()
        oldTask.cancel()

        let retryTask = Task {
            await loader.load(retried) { _ in
                await retryImageGate.wait()
                return retryImage
            }
        }
        await retryImageGate.waitUntilSuspended()

        await oldImageGate.open()
        await oldTask.value
        XCTAssertEqual(loader.activeKey, retried.cacheKey)
        XCTAssertEqual(loader.phase, .loading(key: retried.cacheKey))

        await retryImageGate.open()
        await retryTask.value
        XCTAssertTrue(loader.loadedPhoto?.image === retryImage)
        XCTAssertEqual(loader.phase, .ready(key: retried.cacheKey, source: .provided))

        // Release both cancelled anti-flicker workers; their load-generation and cancellation
        // checks must keep them from republishing progress after the successful retry.
        await progressGate.open()
        await Task.yield()
        XCTAssertFalse(loader.shouldShowProgress(for: retried))
    }

    func testNoPhotoIsAnImmediateTerminalPhase() async {
        let loader = DrinkDetailPhotoLoader()

        await loader.load(nil)

        XCTAssertEqual(loader.phase, .noPhoto)
        XCTAssertEqual(loader.resolvedPhase(for: nil), .noPhoto)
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

    private func waitUntil(
        _ predicate: @MainActor () -> Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        for _ in 0..<100 {
            if predicate() { return }
            await Task.yield()
        }
        XCTFail("Condition did not become true", file: file, line: line)
    }
}

// Tests open this continuation explicitly, making progress/cancellation ordering deterministic and
// avoiding assertions that depend on the host's wall-clock scheduling precision.
private actor AsyncTestGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var suspensionObservers: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
            let observers = suspensionObservers
            suspensionObservers.removeAll(keepingCapacity: false)
            observers.forEach { $0.resume() }
        }
    }

    func waitUntilSuspended() async {
        guard !isOpen, waiters.isEmpty else { return }
        await withCheckedContinuation { continuation in
            suspensionObservers.append(continuation)
        }
    }

    func open() {
        guard !isOpen else { return }
        isOpen = true
        let continuations = waiters
        waiters.removeAll(keepingCapacity: false)
        continuations.forEach { $0.resume() }
        let observers = suspensionObservers
        suspensionObservers.removeAll(keepingCapacity: false)
        observers.forEach { $0.resume() }
    }
}
