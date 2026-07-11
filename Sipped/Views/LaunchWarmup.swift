import Foundation
import SwiftData
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

enum LaunchWarmup {
    // Keep the latest warm-up signature alive so release builds cannot discard the work as unused.
    private static var lastSignature: Int = 0

    static func run(using container: ModelContainer) throws {
        let context = ModelContext(container)
        let cans = try context.fetch(FetchDescriptor<Can>())

        var signature = 0
        // Keep launch-time warmup focused on the screens users are most likely to hit first.
        // The heavier stats, detail, and achievement caches now build lazily on demand so they
        // do not pin the loading overlay near the opening progress marker for several seconds.
        signature ^= warmCollectionAndRandom(cans)
        signature ^= warmDrinkLog(cans)

        lastSignature = signature
    }

    private static func warmCollectionAndRandom(_ cans: [Can]) -> Int {
        // Collection and Random both start from the unfiltered default collection ordering.
        let defaultFilteredCans = CollectionFilter().apply(to: cans)

        let thumbnailJobs = defaultFilteredCans.compactMap { can -> ThumbnailWarmJob? in
            guard let photoData = can.photoData,
                  let gridKey = ThumbnailCache.key(
                    for: can.persistentModelID,
                    photoRevision: can.photoRevision,
                    photoData: photoData,
                    variant: "grid"
                  ) else {
                return nil
            }

            // The collection grid is the first screen most launches land on, so we stage its work
            // in the background instead of making launch wait for a long serial thumbnail chain.
            return ThumbnailWarmJob(
                photoData: photoData,
                baseKey: gridKey,
                maxPixelSize: 360
            )
        }

        scheduleThumbnailWarmup(jobs: thumbnailJobs)

        var signature = defaultFilteredCans.count
        for can in defaultFilteredCans {
            signature ^= can.name.hashValue
            signature ^= can.status.rawValue.hashValue
            signature ^= can.occasionTag?.rawValue.hashValue ?? 0
            signature ^= can.moodTag?.rawValue.hashValue ?? 0
            signature ^= can.displayOccasionTags.hashValue
            signature ^= can.displayMoodTags.hashValue
            signature ^= can.flavourTags.count
            signature ^= can.editionTags.count
            signature ^= can.specialTags.count
        }
        return signature
    }

    private static func warmDrinkLog(_ cans: [Can]) -> Int {
        // Drink Log's first render needs the drank drinks sorted newest-first.
        let loggedDrinks = cans
            .filter { $0.status == .drank && $0.dateDrank != nil }
            .sorted { ($0.dateDrank ?? .distantPast) > ($1.dateDrank ?? .distantPast) }

        return loggedDrinks.reduce(loggedDrinks.count) { signature, can in
            signature ^ can.name.hashValue ^ (can.dateDrank?.hashValue ?? 0)
        }
    }

    private static func scheduleThumbnailWarmup(jobs: [ThumbnailWarmJob]) {
        guard !jobs.isEmpty else { return }

        // Detached work keeps launch responsive while the cache fills in the background.
        Task.detached(priority: .utility) {
            await warmThumbnailJobs(jobs)
        }
    }

    private static func warmThumbnailJobs(_ jobs: [ThumbnailWarmJob]) async {
        // Warm one photo at a time so a first launch after a cache-key migration never lets
        // background image decoding contend with scrolling across several CPU cores at once.
        let batchSize = 1

        for batch in jobs.chunked(into: batchSize) {
            if Task.isCancelled { return }

            await withTaskGroup(of: Void.self) { group in
                for job in batch {
                    group.addTask(priority: .utility) {
                        await warmThumbnail(job)
                    }
                }

                await group.waitForAll()
            }

            // Yield between batches so this never turns back into a single, long-running chain.
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(80))
        }
    }

    private static func warmThumbnail(_ job: ThumbnailWarmJob) async {
        // Tint is applied live by the image view, so launch only warms the reusable base grid image.
        guard ThumbnailCache.cachedImage(forKey: job.baseKey) == nil else { return }
        guard let baseThumbnail = await ThumbnailCache.generatedThumbnail(
            for: job.photoData,
            maxPixelSize: CGFloat(job.maxPixelSize)
        ) else {
            return
        }

        let shouldPersist = await launchThumbnailWriteMonitor.shouldPersistRemaining()
        let baseDiskWriteMs = ThumbnailCache.store(
            baseThumbnail.image,
            forKey: job.baseKey,
            persistToDisk: shouldPersist
        )

        #if DEBUG
        if shouldPersist {
            await launchThumbnailWriteMonitor.recordPersistedThumbnail(
                decodeMs: baseThumbnail.decodeMs,
                resizeMs: baseThumbnail.resizeMs,
                diskWriteMs: baseDiskWriteMs
            )
        }
        #endif
    }

    private struct ThumbnailWarmJob: Sendable {
        let photoData: Data
        let baseKey: String
        let maxPixelSize: Double
    }

    actor LaunchThumbnailWriteMonitor {
        private var persistedSamples: Int = 0
        private var totalComputeMs: Double = 0
        private var totalDiskWriteMs: Double = 0
        private var persistRemaining: Bool = true

        func shouldPersistRemaining() -> Bool {
            persistRemaining
        }

        func recordPersistedThumbnail(decodeMs: Double, resizeMs: Double, diskWriteMs: Double) {
            guard persistRemaining else { return }

            persistedSamples += 1
            totalComputeMs += decodeMs + resizeMs
            totalDiskWriteMs += diskWriteMs

            guard persistedSamples >= 3 else { return }

            let averageComputeMs = totalComputeMs / Double(persistedSamples)
            let averageDiskWriteMs = totalDiskWriteMs / Double(persistedSamples)
            let diskIsDominant = averageDiskWriteMs >= max(averageComputeMs * 0.9, 18)

            if diskIsDominant {
                persistRemaining = false

                #if DEBUG
                let compute = String(format: "%.1f", averageComputeMs)
                let write = String(format: "%.1f", averageDiskWriteMs)
                print("LaunchWarmup switching thumbnail warmup to memory-only because disk writes dominate (compute=\(compute)ms write=\(write)ms)")
                #endif
            }
        }
    }
}

private let launchThumbnailWriteMonitor = LaunchWarmup.LaunchThumbnailWriteMonitor()

private extension Array {
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0, !isEmpty else { return [] }

        var chunks: [[Element]] = []
        chunks.reserveCapacity((count + size - 1) / size)

        var index = startIndex
        while index < endIndex {
            let nextIndex = self.index(index, offsetBy: size, limitedBy: endIndex) ?? endIndex
            chunks.append(Array(self[index..<nextIndex]))
            index = nextIndex
        }
        return chunks
    }
}
