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
        let imageTintEnabled = UserDefaults.standard.bool(forKey: SippedImageTintPreference.enabledStorageKey)
        let imageTintIntensity = UserDefaults.standard.double(forKey: SippedImageTintPreference.intensityStorageKey)
        let themeRaw = UserDefaults.standard.string(forKey: SippedAppTheme.storageKey) ?? SippedAppTheme.classic.rawValue
        let activeTheme = SippedAppTheme(rawValue: themeRaw) ?? .classic
        let tintCacheSignature = SippedImageTintPreference.cacheSignature(
            theme: activeTheme,
            isEnabled: imageTintEnabled,
            intensity: imageTintIntensity
        )

        let thumbnailJobs = defaultFilteredCans.compactMap { can -> ThumbnailWarmJob? in
            guard let photoData = can.photoData,
                  let gridKey = ThumbnailCache.key(for: can.persistentModelID, photoData: photoData, variant: "grid") else {
                return nil
            }

            // The collection grid is the first screen most launches land on, so we stage its work
            // in the background instead of making launch wait for a long serial thumbnail chain.
            let tintedKey = tintCacheSignature.map { "\(gridKey)-tint-\($0)" }
            return ThumbnailWarmJob(
                photoData: photoData,
                baseKey: gridKey,
                tintedKey: tintedKey,
                themeRaw: themeRaw,
                tintScale: SippedImageTintPreference.tintScale(for: imageTintIntensity),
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

    private static func warmStats(cans: [Can], tags: [Tag]) -> Int {
        // Stats is the heaviest first-use screen, so this mirrors its default all-drinks analytics.
        let filteredCans = cans
        let drankCans = filteredCans.filter { $0.status == .drank }
        let sillyRatedCans = drankCans.filter { !$0.vibeRatings.isEmpty }

        var signature = filteredCans.count
        signature ^= CanStatus.allCases.reduce(0) { result, status in
            result ^ filteredCans.filter { $0.status == status }.count
        }
        signature ^= tagNames(for: .flavour, tags: tags).count
        signature ^= tagNames(for: .edition, tags: tags).count
        signature ^= tagNames(for: .special, tags: tags).count
        signature ^= bucket(cans: filteredCans, by: \.flavourTags).count
        signature ^= averageRatingBuckets(cans: filteredCans, by: \.flavourTags).count
        signature ^= editionCompletionRows(cans: cans, tags: tags).count
        signature ^= monthlyReportRows(cans: drankCans).count
        signature ^= growthTimeline(cans: filteredCans).count
        signature ^= drankGrowthTimeline(cans: filteredCans).count
        let preloadedStats = makeStatsPreloadSnapshot(cans: drankCans)
        StatsPreloadCache.store(preloadedStats)
        signature ^= preloadedStats.ratingHistogram.reduce(0) { $0 ^ $1.count }
        signature ^= sillyRatingComparison(cans: sillyRatedCans).reduce(0) { $0 ^ $1.count }
        signature ^= sillyTopRows(cans: sillyRatedCans).count
        signature ^= sillyCategoryAverages(cans: sillyRatedCans).count

        return signature
    }

    private static func warmCanDetail(_ cans: [Can]) -> Int {
        // Detail warms the first-tap fields here so the navigation transition can reuse cached values
        // instead of materializing the same metadata on demand.
        var displayByID: [PersistentIdentifier: CanDetailDisplayData] = [:]
        var highestRatedDrink: Can?
        var highestPrice: Double = 0
        var highestCaffeine: Int = 0
        var highestSugar: Int = 0
        var signature = cans.count

        for can in cans {
            let display = CanDetailDisplayData(
                name: can.name,
                status: can.status,
                buyAgain: can.buyAgain,
                rating: can.rating,
                averageCatalogueRating: can.averageCatalogueRating,
                tasteRating: can.tasteRating,
                canDesignRating: can.canDesignRating,
                chaosRating: can.chaosRating,
                emotionalAttachmentRating: can.emotionalAttachmentRating,
                editionTags: can.editionTags,
                specialTags: can.specialTags,
                flavourTags: can.flavourTags,
                occasionTag: can.occasionTag,
                moodTag: can.moodTag,
                dateAdded: can.dateAdded,
                dateBought: can.displayDateBought,
                dateDrank: can.dateDrank,
                temperature: can.temperature,
                displaySizeDescription: can.displaySizeDescription,
                estimatedPrice: can.estimatedPrice,
                caffeineMilligrams: can.caffeineMilligrams,
                taurineMilligrams: can.taurineMilligrams,
                sugarGrams: can.sugarGrams,
                notes: can.notes
            )

            displayByID[can.persistentModelID] = display
            signature ^= can.persistentModelID.hashValue
            signature ^= can.name.hashValue
            signature ^= can.occasionTag?.rawValue.hashValue ?? 0
            signature ^= can.moodTag?.rawValue.hashValue ?? 0
            signature ^= display.detailHeaderTags.count

            if can.status == .drank && can.rating > 0 {
                if let currentBest = highestRatedDrink {
                    if Can.topRatedPrecedes(can, currentBest) {
                        highestRatedDrink = can
                    }
                } else {
                    highestRatedDrink = can
                }
            }

            highestPrice = max(highestPrice, can.estimatedPrice)
            highestCaffeine = max(highestCaffeine, can.caffeineMilligrams)
            highestSugar = max(highestSugar, can.sugarGrams)
        }

        CanDetailPreloadCache.store(
            CanDetailPreloadSnapshot(
                displayByID: displayByID,
                highestRatedDrinkID: highestRatedDrink?.persistentModelID,
                highestPrice: highestPrice,
                highestCaffeine: highestCaffeine,
                highestSugar: highestSugar
            )
        )

        signature ^= displayByID.count
        signature ^= highestRatedDrink?.persistentModelID.hashValue ?? 0
        signature ^= highestPrice.hashValue
        signature ^= highestCaffeine.hashValue
        signature ^= highestSugar.hashValue
        return signature
    }

    private static func warmAchievements(cans: [Can], tags: [Tag]) -> Int {
        // Achievements performs many threshold scans, so compute its snapshot before the user opens it.
        let snapshot = AchievementEngine.makeSnapshot(cans: cans, allTags: tags)
        return snapshot.achievements.reduce(snapshot.unlockedCount) { signature, achievement in
            signature ^ achievement.id.hashValue ^ (achievement.unlockedAt?.hashValue ?? 0)
        }
    }

    private static func tagNames(for kind: TagKind, tags: [Tag]) -> [String] {
        tags
            .filter { $0.kind == kind }
            .map(\.name)
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    private static func bucket(cans: [Can], by keyPath: KeyPath<Can, [Tag]>) -> [String: Int] {
        var counts: [String: Int] = [:]
        for can in cans {
            let tags = can[keyPath: keyPath]
            if tags.isEmpty {
                counts["Unspecified", default: 0] += 1
            } else {
                for tag in tags {
                    counts[tag.name, default: 0] += 1
                }
            }
        }
        return counts
    }

    private static func averageRatingBuckets(cans: [Can], by keyPath: KeyPath<Can, [Tag]>) -> [String: Double] {
        var ratingsByTag: [String: [Double]] = [:]
        for can in cans where can.status == .drank && can.rating > 0 {
            for tag in can[keyPath: keyPath] {
                ratingsByTag[tag.name, default: []].append(can.rating)
            }
        }
        return ratingsByTag.mapValues { ratings in
            ratings.reduce(0, +) / Double(ratings.count)
        }
    }

    private static func editionCompletionRows(cans: [Can], tags: [Tag]) -> [String: Int] {
        tagNames(for: .edition, tags: tags).reduce(into: [:]) { rows, editionName in
            let tag = tags.first { $0.name == editionName && $0.kind == .edition }
            let cansInEdition = cans.filter { $0.editionTags.contains { $0.name == editionName } }
            let tried = cansInEdition.filter { $0.status == .drank }.count
            rows[editionName] = max(tag?.completionTotal ?? cansInEdition.count, tried, 1)
        }
    }

    private static func monthlyReportRows(cans: [Can]) -> [Date: Int] {
        let calendar = Calendar.current
        return Dictionary(grouping: cans) { can in
            calendar.dateInterval(of: .month, for: can.dateDrank ?? can.dateAdded)?.start ?? calendar.startOfDay(for: can.dateAdded)
        }
        .mapValues(\.count)
    }

    private static func growthTimeline(cans: [Can]) -> [Date] {
        cans
            .filter { $0.status == .bought || $0.status == .drank }
            .map(\.dateAdded)
            .sorted()
    }

    private static func drankGrowthTimeline(cans: [Can]) -> [Date] {
        cans
            .filter { $0.status == .drank }
            .compactMap(\.dateDrank)
            .sorted()
    }

    private static func ratingHistogram(cans: [Can]) -> [(rating: Double, count: Int)] {
        let rated = cans.filter { $0.rating > 0 }
        return stride(from: 0.5, through: 5.0, by: 0.5).map { rating in
            (rating, rated.filter { $0.rating == rating }.count)
        }
    }

    private static func makeStatsPreloadSnapshot(cans: [Can]) -> StatsPreloadSnapshot {
        let calendar = Calendar.current
        var canIDsByRating: [Double: [PersistentIdentifier]] = [:]
        var calendarCanIDsByDay: [Date: Set<PersistentIdentifier>] = [:]
        var earliestYear = calendar.component(.year, from: .now)

        for can in cans {
            // The rating chart only needs default all-drinks buckets during launch, so group once
            // here instead of making the visible chart scan the full collection ten times.
            if can.rating > 0 {
                canIDsByRating[can.rating, default: []].append(can.persistentModelID)
            }

            guard let dateDrank = can.dateDrank else { continue }
            let day = calendar.startOfDay(for: dateDrank)
            calendarCanIDsByDay[day, default: []].insert(can.persistentModelID)
            earliestYear = min(earliestYear, calendar.component(.year, from: dateDrank))
        }

        let ratingHistogram = StatsView.ratingBreakdownValues.map { rating in
            RatingBucket(rating: rating, count: canIDsByRating[rating, default: []].count)
        }

        return StatsPreloadSnapshot(
            ratingHistogram: ratingHistogram,
            ratedCanIDsByRating: canIDsByRating,
            calendarCountsByDay: calendarCanIDsByDay.mapValues(\.count),
            calendarCanIDsByDay: calendarCanIDsByDay.mapValues { Array($0) },
            calendarEarliestYear: earliestYear
        )
    }

    private static func sillyRatingComparison(cans: [Can]) -> [(rating: Double, count: Int)] {
        stride(from: 0.5, through: 5.0, by: 0.5).map { rating in
            let normalCount = cans.filter { $0.rating == rating }.count
            let sillyCount = cans
                .compactMap { can in sillyAverage(for: can) }
                .filter { round($0 * 2) / 2 == rating }
                .count
            return (rating, normalCount ^ sillyCount)
        }
    }

    private static func sillyTopRows(cans: [Can]) -> [(name: String, score: Double)] {
        cans
            .compactMap { can in
                sillyAverage(for: can).map { (can.name, $0) }
            }
            .sorted {
                if $0.score == $1.score {
                    return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                }
                return $0.score > $1.score
            }
    }

    private static func sillyCategoryAverages(cans: [Can]) -> [String: Double] {
        var values: [String: [Double]] = [:]
        for can in cans {
            let categories = can.editionTags.isEmpty ? ["Unspecified"] : can.editionTags.map(\.name)
            for category in categories {
                values[category, default: []].append(contentsOf: can.vibeRatings)
            }
        }
        return values.mapValues { ratings in
            ratings.reduce(0, +) / Double(ratings.count)
        }
    }

    private static func sillyAverage(for can: Can) -> Double? {
        sillyAverage(can.vibeRatings)
    }

    private static func sillyAverage(_ ratings: [Double]) -> Double? {
        guard !ratings.isEmpty else { return nil }
        return ratings.reduce(0, +) / Double(ratings.count)
    }

    private static func scheduleThumbnailWarmup(jobs: [ThumbnailWarmJob]) {
        guard !jobs.isEmpty else { return }

        // Detached work keeps launch responsive while the cache fills in the background.
        Task.detached(priority: .utility) {
            await warmThumbnailJobs(jobs)
        }
    }

    private static func warmThumbnailJobs(_ jobs: [ThumbnailWarmJob]) async {
        let batchSize = 3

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
            try? await Task.sleep(for: .milliseconds(40))
        }
    }

    private static func warmThumbnail(_ job: ThumbnailWarmJob) async {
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

        guard let tintedKey = job.tintedKey,
              ThumbnailCache.cachedImage(forKey: tintedKey) == nil else {
            return
        }

        let theme = SippedAppTheme(rawValue: job.themeRaw) ?? .classic
        guard let tintedImage = await MainActor.run(body: {
            SippedTintedImageRenderer.render(baseThumbnail.image, accentColor: theme.accent, tintScale: job.tintScale)
        }) else {
            return
        }

        _ = ThumbnailCache.store(tintedImage, forKey: tintedKey, persistToDisk: shouldPersist)
    }

    private struct ThumbnailWarmJob: Sendable {
        let photoData: Data
        let baseKey: String
        let tintedKey: String?
        let themeRaw: String
        let tintScale: Double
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
