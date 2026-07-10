import Foundation
import Combine
import SwiftData

@MainActor
final class CollectionDerivedResults: ObservableObject {
    @Published private(set) var visibleCans: [Can] = []
    @Published private(set) var statusCounts: [CanStatus: Int] = [:]
    @Published private(set) var totalCount: Int = 0

    private var lastSignature: CollectionSignature?
    private var pendingUpdateTask: Task<Void, Never>?

    func update(cans: [Can], searchText: String, filter: CollectionFilter, dataSignature: Int) {
        let signature = CollectionSignature(searchText: searchText, filter: filter, dataSignature: dataSignature)
        guard signature != lastSignature else { return }
        lastSignature = signature

        pendingUpdateTask?.cancel()
        // SwiftData models remain main-actor-owned. The detached worker receives only immutable,
        // Sendable values and returns indices that are mapped back to this exact model array.
        let snapshot = cans.enumerated().map(CollectionSnapshot.init)
        let filterSnapshot = CollectionFilterSnapshot(filter)

        pendingUpdateTask = Task(priority: .userInitiated) { [signature, snapshot, filterSnapshot, searchText, cans] in
            let startedAt = CFAbsoluteTimeGetCurrent()
            let worker = Task.detached(priority: .userInitiated) {
                Self.compute(snapshot: snapshot, searchText: searchText, filter: filterSnapshot)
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
        filter: CollectionFilterSnapshot
    ) -> CollectionComputation {
        guard !Task.isCancelled else {
            return CollectionComputation(totalCount: snapshot.count, statusCounts: [:], visibleIndices: [])
        }
        let totalCount = snapshot.count
        let statusCounts = Dictionary(grouping: snapshot, by: \.statusRawValue).mapValues(\.count)
        let trimmedSearch = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let searched = trimmedSearch.isEmpty
            ? snapshot
            : snapshot.filter { $0.searchableText.contains(trimmedSearch.localizedLowercase) }
        guard !Task.isCancelled else {
            return CollectionComputation(totalCount: totalCount, statusCounts: statusCounts, visibleIndices: [])
        }
        let visibleIndices = filter.apply(to: searched).map(\.sourceIndex)
        return CollectionComputation(totalCount: totalCount, statusCounts: statusCounts, visibleIndices: visibleIndices)
    }
}

private struct CollectionSignature: Equatable {
    let searchText: String
    let filter: CollectionFilter
    let dataSignature: Int
}

private struct CollectionSnapshot: Sendable {
    let sourceIndex: Int
    let name: String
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
    let searchableText: String

    init(_ indexedCan: EnumeratedSequence<[Can]>.Element) {
        let (sourceIndex, can) = indexedCan
        self.sourceIndex = sourceIndex
        self.name = can.name
        self.statusRawValue = can.status.rawValue
        self.buyAgainRawValue = can.buyAgain?.rawValue
        self.isFavourite = can.isFavourite
        self.rating = can.rating
        self.averageSillyRating = can.averageSillyRating ?? 0
        self.dateAdded = can.dateAdded
        self.displayDateBought = can.displayDateBought
        self.dateDrank = can.dateDrank
        self.flavourTagIDs = Set(can.flavourTags.map { String(describing: $0.persistentModelID) })
        self.editionTagIDs = Set(can.editionTags.map { String(describing: $0.persistentModelID) })
        self.specialTagIDs = Set(can.specialTags.map { String(describing: $0.persistentModelID) })
        // Prebuilding the search string once keeps the live grid from re-walking all the related tags
        // every time the derived collection state refreshes.
        self.searchableText = ([can.name, can.notes]
            + can.flavourTags.map(\.name)
            + can.editionTags.map(\.name)
            + can.specialTags.map(\.name)
            + [can.occasionTag?.rawValue, can.moodTag?.rawValue].compactMap { $0 }
        )
        .joined(separator: " ")
        .localizedLowercase
    }
}

private struct CollectionFilterSnapshot: Sendable {
    let statuses: Set<String>
    let buyAgainRawValue: String?
    let flavourTagIDs: Set<String>
    let editionTagIDs: Set<String>
    let specialTagIDs: Set<String>
    let tagMatchAll: Bool
    let minimumRating: Double
    let dateDrankAfter: Date?
    let favouritesOnly: Bool
    let sortOrderRawValue: String

    init(_ filter: CollectionFilter) {
        statuses = Set(filter.statuses.map(\.rawValue))
        buyAgainRawValue = filter.buyAgain?.rawValue
        flavourTagIDs = Set(filter.flavourTagIDs.map { String(describing: $0) })
        editionTagIDs = Set(filter.editionTagIDs.map { String(describing: $0) })
        specialTagIDs = Set(filter.specialTagIDs.map { String(describing: $0) })
        tagMatchAll = filter.tagMatchAll
        minimumRating = filter.minimumRating
        dateDrankAfter = filter.dateDrankAfter
        favouritesOnly = filter.favouritesOnly
        sortOrderRawValue = filter.sortOrder.rawValue
    }

    nonisolated func apply(to snapshots: [CollectionSnapshot]) -> [CollectionSnapshot] {
        let filtered = snapshots.filter { snapshot in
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
            return true
        }
        return sort(filtered)
    }

    nonisolated private func matches(selected: Set<String>, available: Set<String>) -> Bool {
        guard !selected.isEmpty else { return true }
        return tagMatchAll ? selected.isSubset(of: available) : !available.isDisjoint(with: selected)
    }

    nonisolated private func sort(_ snapshots: [CollectionSnapshot]) -> [CollectionSnapshot] {
        // Use persisted raw values in detached work so this value-only path never reaches
        // main-actor-isolated app model types under the project's default isolation setting.
        switch sortOrderRawValue {
        case "dateAddedNewest": return snapshots.sorted { $0.dateAdded > $1.dateAdded }
        case "dateAddedOldest": return snapshots.sorted { $0.dateAdded < $1.dateAdded }
        case "dateDrankNewest": return sortByOptionalDate(snapshots, date: \.dateDrank, newestFirst: true)
        case "dateDrankOldest": return sortByOptionalDate(snapshots, date: \.dateDrank, newestFirst: false)
        case "dateBoughtNewest": return sortByOptionalDate(snapshots, date: \.displayDateBought, newestFirst: true)
        case "dateBoughtOldest": return sortByOptionalDate(snapshots, date: \.displayDateBought, newestFirst: false)
        case "nameAZ": return snapshots.sorted { compareNames($0, $1) == .orderedAscending }
        case "nameZA": return snapshots.sorted { compareNames($0, $1) == .orderedDescending }
        case "ratingHighest": return snapshots.sorted(by: topRatedPrecedes)
        case "ratingLowest": return snapshots.sorted { $0.rating < $1.rating }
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
