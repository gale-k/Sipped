import Foundation
import Combine
import Observation
import SwiftData
import SwiftUI

// A request names every input that can change a Stats result. Theme and navigation state are
// intentionally absent, so appearance-only redraws can reactivate the same cached analysis.
nonisolated struct StatsAnalysisRequest: Hashable, Sendable {
    let scope: BrandScope
    let sourceRevision: StatsSourceRevision
    let preferencesRevision: Int
    let defaultsRevision: Int
    let calendar: Calendar
    let calendarReferenceDay: Date
    let wishlistFeaturesEnabled: Bool
    let selectedStatus: CanStatus?
    let selectedEditionName: String
    let selectedSpecialName: String
    let selectedFlavourName: String
}

// Membership uses order-independent fingerprints because SwiftData does not promise fetch order.
// Separate sync and persistent-identity folds catch both logical membership changes and a recovered
// row replacement that reuses its sync UUID, without sorting or touching any relationship.
nonisolated struct StatsMembershipFingerprint: Hashable, Sendable {
    private(set) var count = 0
    private(set) var syncExclusiveOr = 0
    private(set) var syncWrappingSum = 0
    private(set) var persistentExclusiveOr = 0
    private(set) var persistentWrappingSum = 0

    mutating func include(syncID: UUID, persistentID: PersistentIdentifier) {
        let syncValue = syncID.hashValue
        let persistentValue = persistentID.hashValue
        count += 1
        syncExclusiveOr ^= syncValue
        syncWrappingSum &+= syncValue
        persistentExclusiveOr ^= persistentValue
        persistentWrappingSum &+= persistentValue
    }
}

nonisolated struct StatsBrandSourceRevision: Hashable, Sendable {
    let brandID: BrandID
    let canMembership: StatsMembershipFingerprint
    let tagMembership: StatsMembershipFingerprint
    let observedMutation: UInt64
}

// Per-brand components let a Summit edit invalidate combined Stats without discarding an Aurora-only
// result. Global special tags remain one explicit shared component by product contract.
nonisolated struct StatsSourceRevision: Hashable, Sendable {
    let brands: [StatsBrandSourceRevision]
    let globalSpecialMembership: StatsMembershipFingerprint
    let globalSpecialMutation: UInt64
}

// Relationship values are copied once on the main actor, after the first material frame. The pure
// calculator can then aggregate and sort them without retaining or crossing actors with SwiftData.
nonisolated struct StatsAnalysisTagReference: Hashable, Sendable {
    let persistentModelID: PersistentIdentifier
    let syncID: UUID
    let name: String
    let brandID: BrandID?
    let caffeineMilligrams: Int?
    let taurineMilligrams: Int?
    let sugarGrams: Int?
}

nonisolated struct StatsAnalysisTag: Hashable, Sendable {
    let syncID: UUID
    let name: String
    let kindRaw: String
    let brandID: BrandID?
    let completionTotal: Int?
}

nonisolated struct StatsAnalysisRecord: Hashable, Sendable {
    let persistentModelID: PersistentIdentifier
    let brandID: BrandID
    let backupID: UUID
    let catalogueDrinkID: String?
    let name: String
    let status: CanStatus
    let rating: Double
    let isFavourite: Bool
    let buyAgain: BuyAgain?
    let tasteRating: Double?
    let canDesignRating: Double?
    let chaosRating: Double?
    let emotionalAttachmentRating: Double?
    let dateAdded: Date
    let dateBought: Date?
    let dateDrank: Date?
    let price: Double?
    let priceSource: TasteDNAValueSource?
    let caffeineMilligrams: Int?
    let caffeineSource: TasteDNAValueSource?
    let taurineMilligrams: Int?
    let taurineSource: TasteDNAValueSource?
    let sugarGrams: Int?
    let sugarSource: TasteDNAValueSource?
    let sizeMillilitres: Int?
    let tasteDNASizeMillilitres: Int?
    let sizeSource: TasteDNAValueSource?
    let temperature: DrinkTemperature?
    let editionTags: [StatsAnalysisTagReference]
    let flavourTags: [StatsAnalysisTagReference]
    let specialTags: [StatsAnalysisTagReference]
    let moodNames: [String]
    let occasionNames: [String]

    @MainActor
    init(can: Can) {
        let brandID = can.resolvedBrandID
        let editionTags = can.editionTags.map(StatsAnalysisTagReference.init(tag:))
        let nutritionTag = editionTags
            .filter { $0.brandID == brandID }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            .first
        let usesLegacyMonsterDefaults = brandID == .monsterEnergy
        let brandDefaults = BrandDefaultsStore.values(for: brandID)

        persistentModelID = can.persistentModelID
        self.brandID = brandID
        backupID = can.backupID
        catalogueDrinkID = can.catalogueDrinkIDRaw
        name = can.name
        status = can.status
        rating = can.rating
        isFavourite = can.isFavourite
        buyAgain = can.buyAgain
        tasteRating = can.tasteRating
        canDesignRating = can.canDesignRating
        chaosRating = can.chaosRating
        emotionalAttachmentRating = can.emotionalAttachmentRating
        dateAdded = can.dateAdded
        dateBought = can.dateBought
        dateDrank = can.dateDrank
        price = can.estimatedPrice
        priceSource = can.customPrice == nil ? .brandDefault : .explicit
        caffeineMilligrams = can.customCaffeineMilligrams
            ?? nutritionTag?.caffeineMilligrams
            ?? (usesLegacyMonsterDefaults ? Tag.defaultCaffeineMilligrams : nil)
        caffeineSource = Self.valueSource(
            hasExplicitValue: can.customCaffeineMilligrams != nil,
            hasEditionValue: nutritionTag?.caffeineMilligrams != nil,
            hasDefaultValue: usesLegacyMonsterDefaults
        )
        taurineMilligrams = can.customTaurineMilligrams
            ?? nutritionTag?.taurineMilligrams
            ?? (usesLegacyMonsterDefaults ? Tag.defaultTaurineMilligrams : nil)
        taurineSource = Self.valueSource(
            hasExplicitValue: can.customTaurineMilligrams != nil,
            hasEditionValue: nutritionTag?.taurineMilligrams != nil,
            hasDefaultValue: usesLegacyMonsterDefaults
        )
        sugarGrams = can.customSugarGrams
            ?? nutritionTag?.sugarGrams
            ?? (usesLegacyMonsterDefaults ? Tag.defaultSugarGrams : nil)
        sugarSource = Self.valueSource(
            hasExplicitValue: can.customSugarGrams != nil,
            hasEditionValue: nutritionTag?.sugarGrams != nil,
            hasDefaultValue: usesLegacyMonsterDefaults
        )
        // Keep the established Brand Statistics size contract unchanged: its legacy fallback is
        // Monster-only. Taste DNA separately records the resolved per-brand default so it can
        // explain why inherited serving metadata was excluded from preference signals.
        sizeMillilitres = can.customSizeMilliliters
            ?? can.size?.volumeMilliliters
            ?? (usesLegacyMonsterDefaults ? Can.defaultSize.volumeMilliliters : nil)
        tasteDNASizeMillilitres = can.customSizeMilliliters
            ?? can.size?.volumeMilliliters
            ?? brandDefaults.size.volumeMilliliters
        sizeSource = can.customSizeMilliliters != nil || can.size != nil ? .explicit : .brandDefault
        temperature = can.temperature
        self.editionTags = editionTags
        flavourTags = can.flavourTags.map(StatsAnalysisTagReference.init(tag:))
        specialTags = can.specialTags.map(StatsAnalysisTagReference.init(tag:))
        moodNames = can.displayMoodTags.sorted()
        occasionNames = can.displayOccasionTags.sorted()
    }

    private static func valueSource(
        hasExplicitValue: Bool,
        hasEditionValue: Bool,
        hasDefaultValue: Bool
    ) -> TasteDNAValueSource? {
        // Match the value resolution order above so evidence never attributes a default to an
        // edition or a directly entered value to inherited metadata.
        if hasExplicitValue { return .explicit }
        if hasEditionValue { return .edition }
        if hasDefaultValue { return .brandDefault }
        return nil
    }

    var tasteDNARecord: TasteDNARecord {
        TasteDNARecord(
            stableID: backupID,
            brandID: brandID,
            eventDate: dateDrank,
            status: status,
            rating: rating,
            isFavourite: isFavourite,
            buyAgain: buyAgain,
            tasteRating: tasteRating,
            canDesignRating: canDesignRating,
            chaosRating: chaosRating,
            emotionalAttachmentRating: emotionalAttachmentRating,
            flavourTags: flavourTags.map {
                TasteDNATagValue(syncID: $0.syncID, name: $0.name, brandID: $0.brandID)
            },
            editionTags: editionTags.map {
                TasteDNATagValue(syncID: $0.syncID, name: $0.name, brandID: $0.brandID)
            },
            specialTags: specialTags.map {
                TasteDNATagValue(syncID: $0.syncID, name: $0.name, brandID: $0.brandID)
            },
            sizeMillilitres: tasteDNASizeMillilitres,
            sizeSource: sizeSource,
            temperature: temperature,
            price: price,
            priceSource: priceSource,
            caffeineMilligrams: caffeineMilligrams,
            caffeineSource: caffeineSource,
            sugarGrams: sugarGrams,
            sugarSource: sugarSource,
            taurineMilligrams: taurineMilligrams,
            taurineSource: taurineSource,
            moodNames: moodNames,
            occasionNames: occasionNames
        )
    }

    var brandStatisticsRecord: BrandStatisticsRecordSnapshot {
        BrandStatisticsRecordSnapshot(
            persistentModelID: persistentModelID,
            brandID: brandID,
            backupID: backupID,
            catalogueDrinkID: catalogueDrinkID,
            name: name,
            status: status,
            rating: rating,
            isFavourite: isFavourite,
            dateAdded: dateAdded,
            dateBought: dateBought,
            dateDrank: dateDrank,
            price: price,
            caffeineMilligrams: caffeineMilligrams,
            taurineMilligrams: taurineMilligrams,
            sugarGrams: sugarGrams,
            sizeMillilitres: sizeMillilitres,
            editionNames: editionTags.map(\.name).sorted(),
            flavourNames: flavourTags.map(\.name).sorted(),
            specialNames: specialTags.map(\.name).sorted(),
            moodNames: moodNames,
            occasionNames: occasionNames
        )
    }

    var contextLog: ContextInsightsLog {
        ContextInsightsLog(
            persistentModelID: persistentModelID,
            name: name,
            status: status,
            rating: rating,
            moodNames: moodNames,
            occasionNames: occasionNames
        )
    }

    var ratingCalibrationRecord: RatingCalibrationRecord {
        RatingCalibrationRecord(
            persistentModelID: persistentModelID,
            stableID: backupID,
            brandID: brandID,
            eventDate: dateDrank,
            status: status,
            rating: rating,
            isFavourite: isFavourite,
            buyAgain: buyAgain
        )
    }

    var tasteEvolutionRecord: TasteEvolutionRecord {
        TasteEvolutionRecord(
            persistentModelID: persistentModelID,
            tasteDNARecord: tasteDNARecord
        )
    }
}

extension StatsAnalysisTagReference {
    @MainActor
    init(tag: Tag) {
        persistentModelID = tag.persistentModelID
        syncID = tag.syncID
        name = tag.name
        brandID = tag.resolvedBrandID
        caffeineMilligrams = tag.caffeineMilligrams
        taurineMilligrams = tag.taurineMilligrams
        sugarGrams = tag.sugarGrams
    }
}

extension StatsAnalysisTag {
    @MainActor
    init(tag: Tag) {
        syncID = tag.syncID
        name = tag.name
        kindRaw = tag.kind.rawValue
        brandID = tag.resolvedBrandID
        completionTotal = tag.completionTotal
    }
}

nonisolated struct StatsAnalysisInput: Sendable {
    let request: StatsAnalysisRequest
    let records: [StatsAnalysisRecord]
    let tags: [StatsAnalysisTag]
    let brandNames: [BrandID: String]
    let allTagSelection: String
}

// This value-only result is what the bounded cache retains. Live model objects are rebound by
// persistent identity only when a selected StatsView needs navigation or a popover.
nonisolated struct StatsAnalysisOutput: Sendable {
    let request: StatsAnalysisRequest
    let filteredCanIDs: [PersistentIdentifier]
    let drankCanIDs: [PersistentIdentifier]
    let brandStatisticsRecords: [BrandStatisticsRecordSnapshot]
    let flavourNames: [String]
    let editionNames: [String]
    let specialNames: [String]
    let drankCount: Int
    let boughtCount: Int
    let wishlistCount: Int
    let flavourTagCount: Int
    let editionTagCount: Int
    let specialTagCount: Int
    // nil marks invalid persisted nutrition or an unrepresentable total, distinct from zero.
    let totalCaffeineMilligrams: Int?
    let totalTaurineMilligrams: Int?
    let totalSugarGrams: Int?
    let totalEstimatedSpend: Double
    let statusBreakdown: [StatusBucket]
    let flavourBreakdown: [CategoryBucket]
    let editionRatingBreakdown: [AverageRatingBucket]
    let flavourRatingBreakdown: [AverageRatingBucket]
    let growthTimeline: [GrowthPoint]
    let drankGrowthTimeline: [GrowthPoint]
    let ratingHistogram: [RatingBucket]
    let editionCompletionRows: [EditionCompletionRow]
    let calendarProjections: [Int: StatsCalendarProjection]
    let contextInsights: ContextInsightsSummary
    let tasteDNA: TasteDNAProfile
    let ratingCalibration: RatingCalibrationProfile
    let tasteEvolution: TasteEvolutionAnalysis
}

struct StatsSnapshot {
    let request: StatsAnalysisRequest
    let scope: BrandScope
    let filteredCans: [Can]
    let flavourNames: [String]
    let editionNames: [String]
    let specialNames: [String]
    let drankCount: Int
    let boughtCount: Int
    let wishlistCount: Int
    let flavourTagCount: Int
    let editionTagCount: Int
    let specialTagCount: Int
    // Preserve unavailable values when rebinding cached analysis to live model identities.
    let totalCaffeineMilligrams: Int?
    let totalTaurineMilligrams: Int?
    let totalSugarGrams: Int?
    let totalEstimatedSpend: Double
    let statusBreakdown: [StatusBucket]
    let flavourBreakdown: [CategoryBucket]
    let editionRatingBreakdown: [AverageRatingBucket]
    let flavourRatingBreakdown: [AverageRatingBucket]
    let drankCansForStats: [Can]
    let growthTimeline: [GrowthPoint]
    let drankGrowthTimeline: [GrowthPoint]
    let ratingHistogram: [RatingBucket]
    let editionCompletionRows: [EditionCompletionRow]
    let calendarProjections: [Int: StatsCalendarProjection]
    let contextInsights: ContextInsightsSummary
    let tasteDNA: TasteDNAProfile
    let ratingCalibration: RatingCalibrationProfile
    let tasteEvolution: TasteEvolutionAnalysis
    let brandStatisticsRecords: [BrandStatisticsRecordSnapshot]
    let sourceCaptureMilliseconds: Double
    let analysisMilliseconds: Double
    let wasCacheHit: Bool

    var signature: Int { request.hashValue }
}

// The canonical calculator has no SwiftUI, SwiftData or actor dependency. Unit tests can compare a
// cold calculation with cached activation using the exact production algorithm.
nonisolated enum StatsAnalysisCalculator {
    static let ratingBreakdownValues = Array(stride(from: 0.5, through: 5.0, by: 0.5))

    static func calculate(_ input: StatsAnalysisInput) -> StatsAnalysisOutput {
        // Canonical tests and synchronous callers always complete; runtime work uses the
        // cancellation-aware sibling so obsolete filter requests can stop between phases.
        guard let output = calculate(input, honoursCancellation: false) else {
            preconditionFailure("A non-cancellable Stats calculation unexpectedly stopped.")
        }
        return output
    }

    static func calculateCancellable(_ input: StatsAnalysisInput) -> StatsAnalysisOutput? {
        calculate(input, honoursCancellation: true)
    }

    private static func calculate(
        _ input: StatsAnalysisInput,
        honoursCancellation: Bool
    ) -> StatsAnalysisOutput? {
        func isCancelled() -> Bool { honoursCancellation && Task.isCancelled }
        guard !isCancelled() else { return nil }
        let request = input.request
        let labelsBrands = request.scope.brandID == nil
        let filteredRecords = input.records.filter { record in
            if isCancelled() { return false }
            if let selectedStatus = request.selectedStatus, record.status != selectedStatus {
                return false
            }
            if request.selectedFlavourName != input.allTagSelection,
               !record.flavourTags.contains(where: {
                   categoryLabel($0.name, record: record, labelsBrands: labelsBrands, brandNames: input.brandNames)
                       == request.selectedFlavourName
               }) {
                return false
            }
            if request.selectedEditionName != input.allTagSelection,
               !record.editionTags.contains(where: {
                   categoryLabel($0.name, record: record, labelsBrands: labelsBrands, brandNames: input.brandNames)
                       == request.selectedEditionName
               }) {
                return false
            }
            if request.selectedSpecialName != input.allTagSelection,
               !record.specialTags.contains(where: { $0.name == request.selectedSpecialName }) {
                return false
            }
            return true
        }
        guard !isCancelled() else { return nil }

        let drankRecords = filteredRecords.filter { $0.status == .drank }
        let trackingSnapshots = input.records.map(\.brandStatisticsRecord)
        let consumedSnapshots = filteredRecords.map(\.brandStatisticsRecord).filter { $0.status == .drank }
        let baselineDate = timelineBaselineDate(in: filteredRecords)
        let flavourNames = tagNames(
            for: TagKind.flavour.rawValue,
            tags: input.tags,
            labelsBrands: labelsBrands,
            brandNames: input.brandNames
        )
        let editionNames = tagNames(
            for: TagKind.edition.rawValue,
            tags: input.tags,
            labelsBrands: labelsBrands,
            brandNames: input.brandNames
        )
        let specialNames = tagNames(
            for: TagKind.special.rawValue,
            tags: input.tags,
            labelsBrands: false,
            brandNames: input.brandNames
        )
        guard !isCancelled() else { return nil }

        let statusBreakdown = CanStatus.allCases.map { status in
            StatusBucket(status: status, count: filteredRecords.filter { $0.status == status }.count)
        }
        let flavourBreakdown = Array(bucket(
            records: filteredRecords,
            tags: \StatsAnalysisRecord.flavourTags,
            labelsBrands: labelsBrands,
            brandNames: input.brandNames
        ).prefix(5))
        guard !isCancelled() else { return nil }
        let editionRatingBreakdown = averageRatingBuckets(
            records: filteredRecords,
            tags: \StatsAnalysisRecord.editionTags,
            color: .editionTag,
            labelsBrands: labelsBrands,
            brandNames: input.brandNames
        )
        let flavourRatingBreakdown = Array(averageRatingBuckets(
            records: filteredRecords,
            tags: \StatsAnalysisRecord.flavourTags,
            color: .flavourTag,
            labelsBrands: labelsBrands,
            brandNames: input.brandNames
        ).prefix(5))
        guard !isCancelled() else { return nil }
        let growthTimeline = growthTimeline(in: filteredRecords, baselineDate: baselineDate)
        let drankGrowthTimeline = drankGrowthTimeline(in: filteredRecords, baselineDate: baselineDate)
        let ratingHistogram = ratingHistogram(records: drankRecords)
        let completionRows = editionCompletionRows(
            records: input.records,
            tags: input.tags,
            editionNames: editionNames,
            selectedStatus: request.selectedStatus
        )
        guard !isCancelled() else { return nil }
        // Calendar dates and unique-day membership are value-only work. Preparing every selectable
        // year here keeps 365 date operations and grouping off the main thread during scrolling.
        let calendarProjections = StatsCalendarProjector.makeProjections(
            records: drankRecords.compactMap { record in
                guard let date = record.dateDrank else { return nil }
                return StatsCalendarRecord(
                    persistentModelID: record.persistentModelID,
                    date: date
                )
            },
            referenceDate: request.calendarReferenceDay,
            calendar: request.calendar
        )
        guard !isCancelled() else { return nil }
        let contextInsights = ContextInsightsBuilder.build(from: drankRecords.map(\.contextLog))
        guard !isCancelled() else { return nil }
        let tasteDNA = TasteDNACalculator.calculate(
            records: filteredRecords.map(\.tasteDNARecord),
            scope: request.scope,
            brandNames: input.brandNames
        )
        guard !isCancelled() else { return nil }
        let ratingCalibration = RatingCalibrationCalculator.calculate(
            records: filteredRecords.map(\.ratingCalibrationRecord)
        )
        guard !isCancelled() else { return nil }
        let tasteEvolution = TasteEvolutionCalculator.calculate(
            records: filteredRecords.map(\.tasteEvolutionRecord),
            scope: request.scope,
            brandNames: input.brandNames,
            calendar: request.calendar,
            referenceDay: request.calendarReferenceDay,
            isCancelled: isCancelled
        )
        guard !isCancelled() else { return nil }

        return StatsAnalysisOutput(
            request: request,
            filteredCanIDs: filteredRecords.map(\.persistentModelID),
            drankCanIDs: drankRecords.map(\.persistentModelID),
            brandStatisticsRecords: trackingSnapshots,
            flavourNames: flavourNames,
            editionNames: editionNames,
            specialNames: specialNames,
            drankCount: drankRecords.count,
            boughtCount: filteredRecords.filter { $0.status == .bought }.count,
            wishlistCount: filteredRecords.filter { $0.status == .wishlist }.count,
            // Persistent identifiers preserve the pre-#189 definition of a distinct saved tag,
            // including a recoverable legacy store that happens to contain duplicate sync UUIDs.
            flavourTagCount: Set(filteredRecords.flatMap {
                $0.flavourTags.map(\.persistentModelID)
            }).count,
            editionTagCount: Set(filteredRecords.flatMap {
                $0.editionTags.map(\.persistentModelID)
            }).count,
            specialTagCount: Set(filteredRecords.flatMap {
                $0.specialTags.map(\.persistentModelID)
            }).count,
            // Validate saved inputs as well as the sum, so old malformed backups cannot trap Stats.
            totalCaffeineMilligrams: NutritionMetric.caffeine.total(consumedSnapshots.map(\.caffeineMilligrams)),
            totalTaurineMilligrams: NutritionMetric.taurine.total(consumedSnapshots.map(\.taurineMilligrams)),
            totalSugarGrams: NutritionMetric.sugar.total(consumedSnapshots.map(\.sugarGrams)),
            totalEstimatedSpend: filteredRecords.filter { $0.status != .wishlist }
                .compactMap(\.price).reduce(0, +),
            statusBreakdown: statusBreakdown,
            flavourBreakdown: flavourBreakdown,
            editionRatingBreakdown: editionRatingBreakdown,
            flavourRatingBreakdown: flavourRatingBreakdown,
            growthTimeline: growthTimeline,
            drankGrowthTimeline: drankGrowthTimeline,
            ratingHistogram: ratingHistogram,
            editionCompletionRows: completionRows,
            calendarProjections: calendarProjections,
            contextInsights: contextInsights,
            tasteDNA: tasteDNA,
            ratingCalibration: ratingCalibration,
            tasteEvolution: tasteEvolution
        )
    }

    private static func tagNames(
        for kindRaw: String,
        tags: [StatsAnalysisTag],
        labelsBrands: Bool,
        brandNames: [BrandID: String]
    ) -> [String] {
        Set(tags.filter { $0.kindRaw == kindRaw }.map { tag in
            guard labelsBrands, let brandID = tag.brandID else { return tag.name }
            return "\(brandNames[brandID] ?? "Unknown brand") · \(tag.name)"
        })
        .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    private static func bucket(
        records: [StatsAnalysisRecord],
        tags keyPath: KeyPath<StatsAnalysisRecord, [StatsAnalysisTagReference]>,
        labelsBrands: Bool,
        brandNames: [BrandID: String]
    ) -> [CategoryBucket] {
        var counts: [String: Int] = [:]
        for record in records {
            let tags = record[keyPath: keyPath]
            if tags.isEmpty {
                counts[categoryLabel(
                    "Unspecified",
                    record: record,
                    labelsBrands: labelsBrands,
                    brandNames: brandNames
                ), default: 0] += 1
            } else {
                for tag in tags {
                    counts[categoryLabel(
                        tag.name,
                        record: record,
                        labelsBrands: labelsBrands,
                        brandNames: brandNames
                    ), default: 0] += 1
                }
            }
        }
        return counts.map { CategoryBucket(category: $0.key, count: $0.value) }
            .sorted {
                if $0.count == $1.count {
                    return $0.category.localizedCaseInsensitiveCompare($1.category) == .orderedAscending
                }
                return $0.count > $1.count
            }
    }

    private static func averageRatingBuckets(
        records: [StatsAnalysisRecord],
        tags keyPath: KeyPath<StatsAnalysisRecord, [StatsAnalysisTagReference]>,
        color: SippedThemeColor.Role,
        labelsBrands: Bool,
        brandNames: [BrandID: String]
    ) -> [AverageRatingBucket] {
        var ratingsByTag: [String: [Double]] = [:]
        for record in records where record.status == .drank && record.rating > 0 {
            for tag in record[keyPath: keyPath] {
                ratingsByTag[categoryLabel(
                    tag.name,
                    record: record,
                    labelsBrands: labelsBrands,
                    brandNames: brandNames
                ), default: []].append(record.rating)
            }
        }
        return ratingsByTag.compactMap { name, ratings in
            guard !ratings.isEmpty else { return nil }
            return AverageRatingBucket(
                category: name,
                average: ratings.reduce(0, +) / Double(ratings.count),
                count: ratings.count,
                color: color
            )
        }
        .sorted {
            if $0.average == $1.average {
                if $0.count == $1.count {
                    return $0.category.localizedCaseInsensitiveCompare($1.category) == .orderedAscending
                }
                return $0.count > $1.count
            }
            return $0.average > $1.average
        }
    }

    private static func categoryLabel(
        _ name: String,
        record: StatsAnalysisRecord,
        labelsBrands: Bool,
        brandNames: [BrandID: String]
    ) -> String {
        guard labelsBrands else { return name }
        return "\(brandNames[record.brandID] ?? "Unknown brand") · \(name)"
    }

    private static func timelineBaselineDate(in records: [StatsAnalysisRecord]) -> Date? {
        let boughtFirst = records.filter { $0.status == .bought || $0.status == .drank }
            .map(\.dateAdded).min()
        let drankFirst = records.filter { $0.status == .drank }.compactMap(\.dateDrank).min()
        return [boughtFirst, drankFirst].compactMap { $0 }.min()
    }

    private static func growthTimeline(
        in records: [StatsAnalysisRecord],
        baselineDate: Date?
    ) -> [GrowthPoint] {
        let points = records
            .filter { $0.status == .bought || $0.status == .drank }
            .sorted { $0.dateAdded < $1.dateAdded }
            .enumerated()
            .map { GrowthPoint(id: "bought-\($0.offset)", date: $0.element.dateAdded, count: $0.offset + 1) }
        return withBaseline(points, prefix: "bought", baselineDate: baselineDate)
    }

    private static func drankGrowthTimeline(
        in records: [StatsAnalysisRecord],
        baselineDate: Date?
    ) -> [GrowthPoint] {
        let points = records.filter { $0.status == .drank }
            .compactMap(\.dateDrank)
            .sorted()
            .enumerated()
            .map { GrowthPoint(id: "drank-\($0.offset)", date: $0.element, count: $0.offset + 1) }
        return withBaseline(points, prefix: "drank", baselineDate: baselineDate)
    }

    private static func withBaseline(
        _ points: [GrowthPoint],
        prefix: String,
        baselineDate: Date?
    ) -> [GrowthPoint] {
        guard let baselineDate else { return points }
        return [GrowthPoint(id: "\(prefix)-baseline", date: baselineDate, count: 0)] + points
    }

    private static func ratingHistogram(records: [StatsAnalysisRecord]) -> [RatingBucket] {
        let counts = Dictionary(grouping: records.filter { $0.rating > 0 }, by: \.rating)
            .mapValues(\.count)
        return ratingBreakdownValues.map { RatingBucket(rating: $0, count: counts[$0, default: 0]) }
    }

    private static func editionCompletionRows(
        records: [StatsAnalysisRecord],
        tags: [StatsAnalysisTag],
        editionNames: [String],
        selectedStatus: CanStatus?
    ) -> [EditionCompletionRow] {
        editionNames.map { editionName in
            let tag = tags.first { $0.name == editionName && $0.kindRaw == TagKind.edition.rawValue }
            let recordsInEdition = records.filter {
                $0.editionTags.contains { $0.name == editionName }
            }
            let tried = recordsInEdition.filter { $0.status == (selectedStatus ?? .drank) }.count
            let total = tag?.completionTotal.map { max($0, tried) }
                ?? max(recordsInEdition.count, tried, 1)
            return EditionCompletionRow(name: editionName, tried: tried, total: total)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

// Each Observation registration is one-shot. A retained chunk rearms only itself after a change,
// which avoids accumulating stale callbacks when one record changes repeatedly. The callback keeps
// the chunk weakly, breaking the model registrar -> callback -> store lifetime cycle.
@MainActor
private final class StatsObservationChunk {
    enum Target {
        case brand(BrandID)
        case globalSpecial
    }

    weak var owner: StatsDerivedResults?
    let target: Target
    let generation: UUID
    let cans: [Can]
    let tags: [Tag]

    init(
        owner: StatsDerivedResults,
        target: Target,
        generation: UUID,
        cans: [Can],
        tags: [Tag]
    ) {
        self.owner = owner
        self.target = target
        self.generation = generation
        self.cans = cans
        self.tags = tags
    }

    func arm() {
        guard let owner, owner.isObservationGenerationActive(generation) else { return }
        withObservationTracking {
            StatsDerivedResults.readObservedValues(cans: cans, tags: tags)
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.recordChangeAndRearm()
            }
        }
    }

    private func recordChangeAndRearm() {
        guard let owner, owner.isObservationGenerationActive(generation) else { return }
        // The onChange callback already reached a later main-actor turn after the mutation. Arm the
        // settled values before publishing a revision, so a recalculation can never begin while
        // this chunk has an observation gap.
        arm()
        switch target {
        case .brand(let brandID):
            owner.recordObservedBrandChange(brandID, generation: generation)
        case .globalSpecial:
            owner.recordObservedSpecialTagChange(generation: generation)
        }
    }
}

@MainActor
final class StatsDerivedResults: ObservableObject {
    @Published private(set) var snapshot: StatsSnapshot?
    @Published private(set) var brandObservedRevisions: [BrandID: UInt64] = [:]
    @Published private(set) var globalSpecialObservedRevision: UInt64 = 0

    private static let maximumCacheEntries = 16
    private static let maximumBrandStatisticsCacheEntries = 16
    private static let captureChunkSize = 50
    private var cache: [StatsAnalysisRequest: StatsAnalysisOutput] = [:]
    private var cacheOrder: [StatsAnalysisRequest] = []
    // Scoped Overview results are immutable values. A small Root-owned cache lets an unchanged
    // re-entry publish synchronously instead of waiting to enter and resume from the actor cache.
    private var brandStatisticsCache: [BrandStatisticsRequestIdentity: BrandStatisticsResult] = [:]
    private var brandStatisticsCacheOrder: [BrandStatisticsRequestIdentity] = []
    private var updateGeneration = UUID()
    private var observationInstallationTask: Task<Void, Never>?
    private var observationChunks: [StatsObservationChunk] = []
    private var activeObservationGenerations: Set<UUID> = []
    private var buildingObservationGeneration: UUID?
    private var installedObservationMembership: StatsSourceRevision?
    private(set) var calculationCount = 0
    private(set) var cacheHitCount = 0
    private(set) var sourceCaptureCount = 0
    private(set) var observationInstallationCount = 0

    func deactivatePresentation() {
        // Explicit callers can still invalidate an abandoned presentation without discarding
        // immutable cached outputs or field observers. Ordinary tab switches retain Stats and no
        // longer call this method because clearing an equivalent snapshot caused two broad redraws.
        updateGeneration = UUID()
        snapshot = nil
    }

    func sourceRevision(cans: [Can], tags: [Tag]) -> StatsSourceRevision {
        makeSourceRevision(cans: cans, tags: tags, includesObservedMutations: true)
    }

    func cachedBrandStatistics(
        for request: BrandStatisticsRequestIdentity
    ) -> BrandStatisticsResult? {
        guard let result = brandStatisticsCache[request] else { return nil }
        touchBrandStatisticsCacheKey(request)
        return result
    }

    func cacheBrandStatistics(
        _ result: BrandStatisticsResult,
        for request: BrandStatisticsRequestIdentity
    ) {
        if brandStatisticsCache[request] == nil,
           brandStatisticsCache.count >= Self.maximumBrandStatisticsCacheEntries,
           let oldest = brandStatisticsCacheOrder.first {
            brandStatisticsCache.removeValue(forKey: oldest)
            brandStatisticsCacheOrder.removeFirst()
        }
        brandStatisticsCache[request] = result
        touchBrandStatisticsCacheKey(request)
    }

    private func touchBrandStatisticsCacheKey(_ request: BrandStatisticsRequestIdentity) {
        brandStatisticsCacheOrder.removeAll { $0 == request }
        brandStatisticsCacheOrder.append(request)
    }

    fileprivate func isObservationGenerationActive(_ generation: UUID) -> Bool {
        activeObservationGenerations.contains(generation)
    }

    private func makeSourceRevision(
        cans: [Can],
        tags: [Tag],
        includesObservedMutations: Bool
    ) -> StatsSourceRevision {
        var canMembership: [BrandID: StatsMembershipFingerprint] = [:]
        var tagMembership: [BrandID: StatsMembershipFingerprint] = [:]
        var specialMembership = StatsMembershipFingerprint()

        // This is the only per-render source scan. It reads stable scalar identity and ownership,
        // never a relationship or a large editable field.
        for can in cans {
            canMembership[can.resolvedBrandID, default: StatsMembershipFingerprint()]
                .include(syncID: can.syncID, persistentID: can.persistentModelID)
        }
        for tag in tags {
            if tag.kind == .special {
                specialMembership.include(syncID: tag.syncID, persistentID: tag.persistentModelID)
            } else if let brandID = tag.resolvedBrandID {
                tagMembership[brandID, default: StatsMembershipFingerprint()]
                    .include(syncID: tag.syncID, persistentID: tag.persistentModelID)
            }
        }

        let brandIDs = Set(canMembership.keys).union(tagMembership.keys)
        let brands = brandIDs.map { brandID in
            StatsBrandSourceRevision(
                brandID: brandID,
                canMembership: canMembership[brandID] ?? StatsMembershipFingerprint(),
                tagMembership: tagMembership[brandID] ?? StatsMembershipFingerprint(),
                observedMutation: includesObservedMutations
                    ? brandObservedRevisions[brandID, default: 0]
                    : 0
            )
        }
        .sorted { $0.brandID.rawValue < $1.brandID.rawValue }

        return StatsSourceRevision(
            brands: brands,
            globalSpecialMembership: specialMembership,
            globalSpecialMutation: includesObservedMutations ? globalSpecialObservedRevision : 0
        )
    }

    // A cache hit performs only an O(n) live-ID rebind. No relationship, tag-name or analytical
    // scan is repeated when Stats is selected again unchanged.
    @discardableResult
    func activateCached(
        request: StatsAnalysisRequest,
        liveCans: [Can],
        liveTags: [Tag],
        allCans: [Can],
        allTags: [Tag],
        sourceCaptureMilliseconds: Double = 0
    ) async -> Bool {
        guard let output = cache[request] else { return false }
        // Reconcile observer ownership from scalar membership before publishing a hit. Normally
        // this is a no-op; an off-tab insert, delete or brand move rebuilds chunks without reading
        // relationships and cannot leave later edits attributed to the model's former brand.
        scheduleObservationInstallation(cans: allCans, tags: allTags)
        await observationInstallationTask?.value
        guard !Task.isCancelled,
              sourceRevision(cans: liveCans, tags: liveTags) == request.sourceRevision else {
            return false
        }
        cacheHitCount += 1
        touchCacheKey(request)
        snapshot = makeSnapshot(
            output: output,
            liveCans: liveCans,
            sourceCaptureMilliseconds: sourceCaptureMilliseconds,
            analysisMilliseconds: 0,
            wasCacheHit: true
        )
        return true
    }

    func update(
        request: StatsAnalysisRequest,
        scopedCans: [Can],
        scopedTags: [Tag],
        allCans: [Can],
        allTags: [Tag],
        brandNames: [BrandID: String],
        allTagSelection: String
    ) async {
        if await activateCached(
            request: request,
            liveCans: scopedCans,
            liveTags: scopedTags,
            allCans: allCans,
            allTags: allTags
        ) {
            return
        }

        let generation = UUID()
        updateGeneration = generation
        // Install one-shot field observers before copying values. Any edit that overlaps capture or
        // structured background analysis changes the request revision and prevents a mixed snapshot from
        // being published under the old cache key.
        scheduleObservationInstallation(cans: allCans, tags: allTags)
        await observationInstallationTask?.value
        guard updateGeneration == generation, !Task.isCancelled else { return }
        let sourceTrace = StatsPerformanceTrace.beginSourceCapture()
        let captureStarted = CFAbsoluteTimeGetCurrent()
        sourceCaptureCount += 1
        guard let input = await captureInput(
            request: request,
            cans: scopedCans,
            tags: scopedTags,
            brandNames: brandNames,
            allTagSelection: allTagSelection
        ) else {
            StatsPerformanceTrace.endSourceCapture(sourceTrace)
            return
        }
        let captureMilliseconds = (CFAbsoluteTimeGetCurrent() - captureStarted) * 1_000
        StatsPerformanceTrace.endSourceCapture(sourceTrace)
        guard updateGeneration == generation, !Task.isCancelled else { return }

        let analysisTrace = StatsPerformanceTrace.beginAnalysis()
        let analysisStarted = CFAbsoluteTimeGetCurrent()
        let output = await withTaskGroup(of: StatsAnalysisOutput?.self) { group in
            // A structured child runs the Sendable value-only calculator away from MainActor. If
            // the view task is cancelled, the child sees cancellation between analytical phases
            // instead of continuing as an orphaned detached calculation.
            group.addTask(priority: .userInitiated) {
                StatsAnalysisCalculator.calculateCancellable(input)
            }
            return await group.next() ?? nil
        }
        let analysisMilliseconds = (CFAbsoluteTimeGetCurrent() - analysisStarted) * 1_000
        StatsPerformanceTrace.endAnalysis(analysisTrace)
        guard let output,
              updateGeneration == generation,
              !Task.isCancelled,
              sourceRevision(cans: scopedCans, tags: scopedTags) == request.sourceRevision else {
            return
        }

        calculationCount += 1
        insert(output, for: request)
        snapshot = makeSnapshot(
            output: output,
            liveCans: scopedCans,
            sourceCaptureMilliseconds: captureMilliseconds,
            analysisMilliseconds: analysisMilliseconds,
            wasCacheHit: false
        )

        #if DEBUG
        if captureMilliseconds + analysisMilliseconds > 5 {
            print(
                "StatsSnapshot request=\(request.hashValue) records=\(scopedCans.count) "
                    + "capture=\(String(format: "%.1f", captureMilliseconds))ms "
                    + "analysis=\(String(format: "%.1f", analysisMilliseconds))ms"
            )
        }
        #endif
    }

    private func captureInput(
        request: StatsAnalysisRequest,
        cans: [Can],
        tags: [Tag],
        brandNames: [BrandID: String],
        allTagSelection: String
    ) async -> StatsAnalysisInput? {
        var records: [StatsAnalysisRecord] = []
        records.reserveCapacity(cans.count)
        for start in stride(from: 0, to: cans.count, by: Self.captureChunkSize) {
            guard !Task.isCancelled else { return nil }
            let end = min(start + Self.captureChunkSize, cans.count)
            records.append(contentsOf: cans[start..<end].map(StatsAnalysisRecord.init(can:)))
            // Bounded chunks prevent relationship faulting from occupying one complete display frame.
            await Task.yield()
        }

        var tagSnapshots: [StatsAnalysisTag] = []
        tagSnapshots.reserveCapacity(tags.count)
        for start in stride(from: 0, to: tags.count, by: Self.captureChunkSize) {
            guard !Task.isCancelled else { return nil }
            let end = min(start + Self.captureChunkSize, tags.count)
            tagSnapshots.append(contentsOf: tags[start..<end].map(StatsAnalysisTag.init(tag:)))
            await Task.yield()
        }
        return StatsAnalysisInput(
            request: request,
            records: records,
            tags: tagSnapshots,
            brandNames: brandNames,
            allTagSelection: allTagSelection
        )
    }

    private func makeSnapshot(
        output: StatsAnalysisOutput,
        liveCans: [Can],
        sourceCaptureMilliseconds: Double,
        analysisMilliseconds: Double,
        wasCacheHit: Bool
    ) -> StatsSnapshot {
        let cansByID = Dictionary(uniqueKeysWithValues: liveCans.map { ($0.persistentModelID, $0) })
        return StatsSnapshot(
            request: output.request,
            scope: output.request.scope,
            filteredCans: output.filteredCanIDs.compactMap { cansByID[$0] },
            flavourNames: output.flavourNames,
            editionNames: output.editionNames,
            specialNames: output.specialNames,
            drankCount: output.drankCount,
            boughtCount: output.boughtCount,
            wishlistCount: output.wishlistCount,
            flavourTagCount: output.flavourTagCount,
            editionTagCount: output.editionTagCount,
            specialTagCount: output.specialTagCount,
            totalCaffeineMilligrams: output.totalCaffeineMilligrams,
            totalTaurineMilligrams: output.totalTaurineMilligrams,
            totalSugarGrams: output.totalSugarGrams,
            totalEstimatedSpend: output.totalEstimatedSpend,
            statusBreakdown: output.statusBreakdown,
            flavourBreakdown: output.flavourBreakdown,
            editionRatingBreakdown: output.editionRatingBreakdown,
            flavourRatingBreakdown: output.flavourRatingBreakdown,
            drankCansForStats: output.drankCanIDs.compactMap { cansByID[$0] },
            growthTimeline: output.growthTimeline,
            drankGrowthTimeline: output.drankGrowthTimeline,
            ratingHistogram: output.ratingHistogram,
            editionCompletionRows: output.editionCompletionRows,
            calendarProjections: output.calendarProjections,
            contextInsights: output.contextInsights,
            tasteDNA: output.tasteDNA,
            ratingCalibration: output.ratingCalibration,
            tasteEvolution: output.tasteEvolution,
            brandStatisticsRecords: output.brandStatisticsRecords,
            sourceCaptureMilliseconds: sourceCaptureMilliseconds,
            analysisMilliseconds: analysisMilliseconds,
            wasCacheHit: wasCacheHit
        )
    }

    private func insert(_ output: StatsAnalysisOutput, for key: StatsAnalysisRequest) {
        if cache[key] == nil, cache.count >= Self.maximumCacheEntries, let oldest = cacheOrder.first {
            cache.removeValue(forKey: oldest)
            cacheOrder.removeFirst()
        }
        cache[key] = output
        touchCacheKey(key)
    }

    private func touchCacheKey(_ key: StatsAnalysisRequest) {
        cacheOrder.removeAll { $0 == key }
        cacheOrder.append(key)
    }

    private func scheduleObservationInstallation(cans: [Can], tags: [Tag]) {
        let membership = makeSourceRevision(
            cans: cans,
            tags: tags,
            includesObservedMutations: false
        )
        // Filter, theme and value-only request changes reuse the already-armed field observers.
        // Only insertion, deletion or ownership changes rebuild the bounded chunks.
        guard installedObservationMembership != membership else { return }
        installedObservationMembership = membership
        observationInstallationCount += 1
        let generation = UUID()
        if let buildingObservationGeneration {
            // A newer membership supersedes only the partial replacement. The last complete
            // generation remains active until the new replacement is fully armed.
            activeObservationGenerations.remove(buildingObservationGeneration)
        }
        buildingObservationGeneration = generation
        activeObservationGenerations.insert(generation)
        observationInstallationTask?.cancel()
        observationInstallationTask = Task { @MainActor [weak self, cans, tags] in
            let performanceInterval = StatsPerformanceTrace.beginObservationInstallation()
            let replacement = await self?.makeObservationChunks(
                generation: generation,
                cans: cans,
                tags: tags
            )
            StatsPerformanceTrace.endObservationInstallation(performanceInterval)
            guard let self,
                  self.buildingObservationGeneration == generation,
                  !Task.isCancelled,
                  let replacement else {
                self?.activeObservationGenerations.remove(generation)
                return
            }
            // The old complete set observed every existing model throughout construction. Swap
            // only after every replacement chunk is armed, then invalidate all older callbacks.
            self.observationChunks = replacement
            self.buildingObservationGeneration = nil
            self.activeObservationGenerations = [generation]
        }
    }

    private func makeObservationChunks(
        generation: UUID,
        cans: [Can],
        tags: [Tag]
    ) async -> [StatsObservationChunk]? {
        var replacement: [StatsObservationChunk] = []
        let cansByBrand = Dictionary(grouping: cans, by: \.resolvedBrandID)
        let ownedTagsByBrand = Dictionary(grouping: tags.filter { $0.kind != .special }) {
            $0.resolvedBrandID ?? BrandID(rawValue: "stats-unresolved-tag")
        }
        let brandIDs = Set(cansByBrand.keys).union(ownedTagsByBrand.keys)

        for brandID in brandIDs.sorted(by: { $0.rawValue < $1.rawValue }) {
            let cans = cansByBrand[brandID, default: []]
            let tags = ownedTagsByBrand[brandID, default: []]
            for start in stride(from: 0, to: max(cans.count, tags.count), by: Self.captureChunkSize) {
                guard activeObservationGenerations.contains(generation),
                      !Task.isCancelled else { return nil }
                let canEnd = min(start + Self.captureChunkSize, cans.count)
                let tagEnd = min(start + Self.captureChunkSize, tags.count)
                let canChunk = start < canEnd ? Array(cans[start..<canEnd]) : []
                let tagChunk = start < tagEnd ? Array(tags[start..<tagEnd]) : []
                let chunk = StatsObservationChunk(
                    owner: self,
                    target: .brand(brandID),
                    generation: generation,
                    cans: canChunk,
                    tags: tagChunk
                )
                replacement.append(chunk)
                chunk.arm()
                await Task.yield()
            }
        }

        let specialTags = tags.filter { $0.kind == .special }
        for start in stride(from: 0, to: specialTags.count, by: Self.captureChunkSize) {
            guard activeObservationGenerations.contains(generation),
                  !Task.isCancelled else { return nil }
            let end = min(start + Self.captureChunkSize, specialTags.count)
            let chunk = Array(specialTags[start..<end])
            let observation = StatsObservationChunk(
                owner: self,
                target: .globalSpecial,
                generation: generation,
                cans: [],
                tags: chunk
            )
            replacement.append(observation)
            observation.arm()
            await Task.yield()
        }
        return replacement
    }

    fileprivate static func readObservedValues(cans: [Can], tags: [Tag]) {
        for can in cans {
            _ = can.brandIDRaw
            _ = can.backupID
            _ = can.catalogueDrinkIDRaw
            _ = can.name
            _ = can.statusRaw
            _ = can.rating
            _ = can.isFavourite
            _ = can.buyAgainRaw
            _ = can.tasteRating
            _ = can.canDesignRating
            _ = can.chaosRating
            _ = can.emotionalAttachmentRating
            _ = can.dateAdded
            _ = can.dateBought
            _ = can.dateDrank
            _ = can.customPrice
            _ = can.customCaffeineMilligrams
            _ = can.customTaurineMilligrams
            _ = can.customSugarGrams
            _ = can.customSizeMilliliters
            _ = can.sizeRaw
            _ = can.temperatureRaw
            _ = can.moodTagRaw
            _ = can.occasionTagRaw
            _ = can.moodTags
            _ = can.occasionTags
            // Can chunks own relationship membership only. Tag-owned chunks below observe scalar
            // fields once, preventing a popular tag rename from firing once per referencing chunk.
            _ = can.flavourTags.map(\.persistentModelID)
            _ = can.editionTags.map(\.persistentModelID)
            _ = can.specialTags.map(\.persistentModelID)
        }
        for tag in tags {
            _ = tag.syncID
            _ = tag.name
            _ = tag.kindRaw
            _ = tag.brandIDRaw
            _ = tag.caffeineMilligrams
            _ = tag.taurineMilligrams
            _ = tag.sugarGrams
            _ = tag.completionTotal
        }
    }

    fileprivate func recordObservedBrandChange(_ brandID: BrandID, generation: UUID) {
        guard activeObservationGenerations.contains(generation) else { return }
        var revisions = brandObservedRevisions
        revisions[brandID, default: 0] &+= 1
        brandObservedRevisions = revisions
    }

    fileprivate func recordObservedSpecialTagChange(generation: UUID) {
        guard activeObservationGenerations.contains(generation) else { return }
        globalSpecialObservedRevision &+= 1
    }
}
