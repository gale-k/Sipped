import Foundation
import Combine
import SwiftData

@MainActor
final class CollectionDerivedResults: ObservableObject {
    @Published private(set) var visibleCans: [Can] = []
    @Published private(set) var statusCounts: [CanStatus: Int] = [:]
    @Published private(set) var totalCount: Int = 0
    @Published private(set) var barcodeConflict: BrandBarcodeConflict?

    private var lastSignature: CollectionSignature?
    private var pendingUpdateTask: Task<Void, Never>?

    func update(
        cans: [Can],
        searchText: String,
        filter: CollectionFilter,
        dataSignature: Int,
        brandSearchTerms: [BrandID: [String]],
        wishlistFeaturesEnabled: Bool = WishlistFeaturePreference.defaultValue
    ) {
        var visibleFilter = filter
        // The worker never receives a criterion for a hidden status, even during the render pass
        // where an open collection first observes the preference change.
        visibleFilter.statuses = WishlistFeatureVisibility.sanitisedStatuses(
            visibleFilter.statuses,
            isEnabled: wishlistFeaturesEnabled
        )
        let signature = CollectionSignature(
            searchText: searchText,
            filter: visibleFilter,
            dataSignature: dataSignature,
            brandSearchTerms: brandSearchTerms,
            wishlistFeaturesEnabled: wishlistFeaturesEnabled
        )
        guard signature != lastSignature else { return }
        lastSignature = signature

        pendingUpdateTask?.cancel()
        // SwiftData models remain main-actor-owned. The detached worker receives only immutable,
        // Sendable values and returns indices that are mapped back to this exact model array.
        let backupIDCounts = Dictionary(grouping: cans, by: \.backupID).mapValues(\.count)
        let snapshot = cans.enumerated().map { indexedCan in
            CollectionSnapshot(
                indexedCan,
                backupIDCount: backupIDCounts[indexedCan.element.backupID, default: 0],
                brandSearchTerms: brandSearchTerms[indexedCan.element.resolvedBrandID, default: []],
                wishlistFeaturesEnabled: wishlistFeaturesEnabled
            )
        }
        let filterSnapshot = CollectionFilterSnapshot(visibleFilter)

        pendingUpdateTask = Task(priority: .userInitiated) { [signature, snapshot, filterSnapshot, searchText, cans] in
            let startedAt = CFAbsoluteTimeGetCurrent()
            let searchResponse = await BrandSearchIndexRepository.shared.search(
                query: searchText,
                documents: snapshot.map(\.searchDocument),
                activeBrandID: snapshot.first?.brandID
            )
            guard !Task.isCancelled else { return }
            let worker = Task.detached(priority: .userInitiated) {
                Self.compute(
                    snapshot: snapshot,
                    searchText: searchText,
                    rankedIdentities: searchResponse.results.map(\.id),
                    filter: filterSnapshot
                )
            }
            let computed = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                // Rapid searches and filter changes should not leave obsolete sorting work competing
                // with the newest result for CPU time.
                worker.cancel()
            }

            guard !Task.isCancelled, self.lastSignature == signature else { return }
            totalCount = computed.totalCount
            statusCounts = Dictionary(uniqueKeysWithValues: CanStatus.allCases.map { status in
                (status, computed.statusCounts[status.rawValue, default: 0])
            })
            visibleCans = computed.visibleIndices.compactMap { index in
                cans.indices.contains(index) ? cans[index] : nil
            }
            barcodeConflict = searchResponse.barcodeConflict

            #if DEBUG
            let duration = (CFAbsoluteTimeGetCurrent() - startedAt) * 1000
            if duration > 4 {
                print("CollectionDerivedResults recomputed \(visibleCans.count)/\(cans.count) cans in \(String(format: "%.1f", duration))ms")
            }
            #endif
        }
    }

    nonisolated private static func compute(
        snapshot: [CollectionSnapshot],
        searchText: String,
        rankedIdentities: [BrandSearchIdentity],
        filter: CollectionFilterSnapshot
    ) -> CollectionComputation {
        guard !Task.isCancelled else {
            return CollectionComputation(totalCount: snapshot.count, statusCounts: [:], visibleIndices: [])
        }
        let totalCount = snapshot.count
        let statusCounts = Dictionary(grouping: snapshot, by: \.statusRawValue).mapValues(\.count)
        let hasQuery = !BrandSearchNormaliser.text(searchText).isEmpty
        let searched: [CollectionSnapshot]
        if hasQuery {
            let snapshotsByIdentity = Dictionary(uniqueKeysWithValues: snapshot.map {
                ($0.searchIdentity, $0)
            })
            searched = rankedIdentities.compactMap { snapshotsByIdentity[$0] }
        } else {
            searched = snapshot
        }
        guard !Task.isCancelled else {
            return CollectionComputation(totalCount: totalCount, statusCounts: statusCounts, visibleIndices: [])
        }
        let visibleIndices: [Int]
        if hasQuery {
            // Search relevance remains primary. The legacy Monster filter decides eligibility but
            // cannot reorder exact-name and barcode matches behind looser text hits.
            let eligible = Set(filter.filterWithoutSorting(searched).map(\.sourceIndex))
            visibleIndices = searched.map(\.sourceIndex).filter(eligible.contains)
        } else {
            visibleIndices = filter.apply(to: searched).map(\.sourceIndex)
        }
        return CollectionComputation(totalCount: totalCount, statusCounts: statusCounts, visibleIndices: visibleIndices)
    }
}

private struct CollectionSignature: Equatable {
    let searchText: String
    let filter: CollectionFilter
    let dataSignature: Int
    let brandSearchTerms: [BrandID: [String]]
    let wishlistFeaturesEnabled: Bool
}

struct CollectionSnapshot: Sendable {
    let sourceIndex: Int
    let brandID: BrandID
    let backupID: UUID
    let searchIdentity: BrandSearchIdentity
    let name: String
    let aliases: [String]
    let manuallyStoredBarcodes: [String]
    let statusRawValue: String
    let buyAgainRawValue: String?
    let isFavourite: Bool
    let rating: Double
    let averageSillyRating: Double
    let dateAdded: Date
    let displayDateBought: Date?
    let dateDrank: Date?
    let flavourTagIDs: Set<String>
    let editionTagIDs: Set<String>
    let specialTagIDs: Set<String>
    let flavourNames: [String]
    let editionNames: [String]
    let specialTagNames: [String]
    let notes: String
    let story: String
    let contextNames: [String]
    let occasionNames: [String]
    let moodNames: [String]
    let sizeMillilitres: Int

    @MainActor
    init(
        _ indexedCan: EnumeratedSequence<[Can]>.Element,
        backupIDCount: Int,
        brandSearchTerms: [String],
        wishlistFeaturesEnabled: Bool = WishlistFeaturePreference.defaultValue
    ) {
        let (sourceIndex, can) = indexedCan
        self.sourceIndex = sourceIndex
        self.brandID = can.resolvedBrandID
        self.backupID = can.backupID
        self.searchIdentity = backupIDCount == 1
            ? .record(brandID: can.resolvedBrandID, backupID: can.backupID)
            : .ambiguousRecord(
                brandID: can.resolvedBrandID,
                backupID: can.backupID,
                occurrence: sourceIndex
            )
        self.name = can.name
        self.aliases = can.aliases ?? []
        self.manuallyStoredBarcodes = can.manuallyStoredBarcodes ?? []
        self.statusRawValue = can.status.rawValue
        self.buyAgainRawValue = can.buyAgain?.rawValue
        self.isFavourite = can.isFavourite
        self.rating = can.rating
        self.averageSillyRating = can.averageSillyRating ?? 0
        self.dateAdded = can.dateAdded
        self.displayDateBought = can.displayDateBought
        self.dateDrank = can.dateDrank
        self.flavourNames = can.flavourTags.map(\.name)
        self.editionNames = can.editionTags.map(\.name)
        self.specialTagNames = can.specialTags.map(\.name)
        self.flavourTagIDs = Set(can.flavourTags.map { String(describing: $0.persistentModelID) })
        self.editionTagIDs = Set(can.editionTags.map { String(describing: $0.persistentModelID) })
        self.specialTagIDs = Set(can.specialTags.map { String(describing: $0.persistentModelID) })
        self.notes = can.notes
        // Preserve story data on the model while excluding dormant text from the legacy/global
        // collection search document whenever this individual physical can opts out.
        self.story = can.hasStory ? can.story : ""
        self.contextNames = can.displayContextTags
        self.occasionNames = can.displayOccasionTags
        self.moodNames = can.displayMoodTags
        self.sizeMillilitres = can.displaySizeMilliliters
        self.brandSearchTerms = brandSearchTerms
        self.includesStatusSearchTerm = WishlistFeatureVisibility.presents(
            status: can.status,
            isEnabled: wishlistFeaturesEnabled
        )
    }

    let brandSearchTerms: [String]
    let includesStatusSearchTerm: Bool

    var searchDocument: BrandSearchDocument {
        return BrandSearchDocument(
            identity: searchIdentity,
            kind: .trackedDrink,
            canonicalName: name,
            aliases: aliases,
            brandTerms: [brandID.rawValue] + brandSearchTerms,
            detailTerms: flavourNames
                + editionNames
                + specialTagNames
                + contextNames
                + occasionNames
                + moodNames
                + (includesStatusSearchTerm ? [statusRawValue] : [])
                + ["\(sizeMillilitres) ml", "\(sizeMillilitres)ml"],
            privateTerms: [notes, story],
            barcodes: manuallyStoredBarcodes,
            isCollected: true,
            isFavourite: isFavourite
        )
    }
}

struct CollectionFilterSnapshot: Sendable {
    let statuses: Set<String>
    let buyAgainRawValue: String?
    let flavourTagIDs: Set<String>
    let editionTagIDs: Set<String>
    let specialTagIDs: Set<String>
    let tagMatchAll: Bool
    let minimumRating: Double
    let dateDrankAfter: Date?
    let dateDrankBefore: Date?
    let favouritesOnly: Bool
    let sortFieldRawValue: String
    let sortDirectionRawValue: String

    init(_ filter: CollectionFilter) {
        statuses = Set(filter.statuses.map(\.rawValue))
        buyAgainRawValue = filter.buyAgain?.rawValue
        flavourTagIDs = Set(filter.flavourTagIDs.map { String(describing: $0) })
        editionTagIDs = Set(filter.editionTagIDs.map { String(describing: $0) })
        specialTagIDs = Set(filter.specialTagIDs.map { String(describing: $0) })
        tagMatchAll = filter.tagMatchAll
        minimumRating = filter.minimumRating
        dateDrankAfter = filter.dateDrankAfter
        dateDrankBefore = filter.dateDrankBefore
        favouritesOnly = filter.favouritesOnly
        sortFieldRawValue = filter.sortField.rawValue
        sortDirectionRawValue = filter.sortDirection.rawValue
    }

    nonisolated func apply(to snapshots: [CollectionSnapshot]) -> [CollectionSnapshot] {
        sort(filterWithoutSorting(snapshots))
    }

    nonisolated func filterWithoutSorting(
        _ snapshots: [CollectionSnapshot]
    ) -> [CollectionSnapshot] {
        snapshots.filter { snapshot in
            if favouritesOnly, !snapshot.isFavourite { return false }
            if !statuses.isEmpty, !statuses.contains(snapshot.statusRawValue) { return false }
            if let buyAgainRawValue, snapshot.buyAgainRawValue != buyAgainRawValue { return false }
            if !matches(selected: flavourTagIDs, available: snapshot.flavourTagIDs) { return false }
            if !matches(selected: editionTagIDs, available: snapshot.editionTagIDs) { return false }
            if !matches(selected: specialTagIDs, available: snapshot.specialTagIDs) { return false }
            if minimumRating > 0, snapshot.rating < minimumRating { return false }
            if let dateDrankAfter {
                guard let dateDrank = snapshot.dateDrank, dateDrank >= dateDrankAfter else { return false }
            }
            if let dateDrankBefore {
                // The upper bound includes the whole selected date rather than stopping at midnight.
                let calendar = Calendar.current
                let nextDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: dateDrankBefore)) ?? dateDrankBefore
                guard let dateDrank = snapshot.dateDrank, dateDrank < nextDay else { return false }
            }
            return true
        }
    }

    nonisolated private func matches(selected: Set<String>, available: Set<String>) -> Bool {
        guard !selected.isEmpty else { return true }
        return tagMatchAll ? selected.isSubset(of: available) : !available.isDisjoint(with: selected)
    }

    nonisolated private func sort(_ snapshots: [CollectionSnapshot]) -> [CollectionSnapshot] {
        // Use persisted raw values in detached work so this value-only path never reaches
        // main-actor-isolated app model types under the project's default isolation setting.
        let isAscending = sortDirectionRawValue == "ascending"
        switch sortFieldRawValue {
        case "dateDrank": return sortByOptionalDate(snapshots, date: \.dateDrank, newestFirst: !isAscending)
        case "dateBought": return sortByOptionalDate(snapshots, date: \.displayDateBought, newestFirst: !isAscending)
        case "name":
            return snapshots.sorted {
                let comparison = compareNames($0, $1)
                return isAscending ? comparison == .orderedAscending : comparison == .orderedDescending
            }
        case "rating":
            return isAscending
                ? snapshots.sorted {
                    if $0.rating == $1.rating { return compareNames($0, $1) == .orderedAscending }
                    return $0.rating < $1.rating
                }
                : snapshots.sorted(by: topRatedPrecedes)
        default: return snapshots
        }
    }

    nonisolated private func sortByOptionalDate(
        _ snapshots: [CollectionSnapshot],
        date: KeyPath<CollectionSnapshot, Date?>,
        newestFirst: Bool
    ) -> [CollectionSnapshot] {
        snapshots.sorted { lhs, rhs in
            switch (lhs[keyPath: date], rhs[keyPath: date]) {
            case let (lhsDate?, rhsDate?):
                if lhsDate == rhsDate { return compareNames(lhs, rhs) == .orderedAscending }
                return newestFirst ? lhsDate > rhsDate : lhsDate < rhsDate
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return compareNames(lhs, rhs) == .orderedAscending
            }
        }
    }

    nonisolated private func topRatedPrecedes(_ lhs: CollectionSnapshot, _ rhs: CollectionSnapshot) -> Bool {
        if lhs.rating != rhs.rating { return lhs.rating > rhs.rating }
        let lhsBuyAgainRank = buyAgainRank(lhs.buyAgainRawValue)
        let rhsBuyAgainRank = buyAgainRank(rhs.buyAgainRawValue)
        if lhsBuyAgainRank != rhsBuyAgainRank { return lhsBuyAgainRank > rhsBuyAgainRank }
        if lhs.isFavourite != rhs.isFavourite { return lhs.isFavourite }
        if lhs.averageSillyRating != rhs.averageSillyRating { return lhs.averageSillyRating > rhs.averageSillyRating }
        let nameComparison = compareNames(lhs, rhs)
        if nameComparison != .orderedSame { return nameComparison == .orderedAscending }
        return lhs.dateAdded < rhs.dateAdded
    }

    nonisolated private func buyAgainRank(_ rawValue: String?) -> Int {
        switch rawValue {
        case "Would Buy Again": return 3
        case "Unsure": return 2
        case "Wouldn't Buy Again": return 1
        default: return 0
        }
    }

    nonisolated private func compareNames(_ lhs: CollectionSnapshot, _ rhs: CollectionSnapshot) -> ComparisonResult {
        lhs.name.localizedCaseInsensitiveCompare(rhs.name)
    }
}

private struct CollectionComputation: Sendable {
    let totalCount: Int
    let statusCounts: [String: Int]
    let visibleIndices: [Int]
}
