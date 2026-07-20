import Foundation
import SwiftData

// The field and direction are separate so the filter sheet can present one concise
// sort picker plus a dedicated direction button instead of duplicating every option.
nonisolated enum CollectionSortField: String, CaseIterable, Identifiable, Hashable, Sendable {
    case dateDrank
    case dateBought
    case name
    case rating

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .dateDrank: "Date Drank"
        case .dateBought: "Date Bought"
        case .name: "Name"
        case .rating: "Rating"
        }
    }

}

// Ascending means oldest, A–Z, or lowest rating; descending means newest,
// Z–A, or highest rating, depending on the selected field.
nonisolated enum CollectionSortDirection: String, CaseIterable, Hashable, Sendable {
    case ascending
    case descending

    mutating func toggle() {
        self = self == .ascending ? .descending : .ascending
    }
}

struct CollectionFilter: Equatable {
    var statuses: Set<CanStatus> = []
    var buyAgain: BuyAgain?
    var flavourTagIDs: Set<PersistentIdentifier> = []
    var editionTagIDs: Set<PersistentIdentifier> = []
    var specialTagIDs: Set<PersistentIdentifier> = []
    var tagMatchAll: Bool = false
    var minimumRating: Double = 0
    var dateDrankAfter: Date? = nil
    var dateDrankBefore: Date? = nil
    var favouritesOnly: Bool = false
    var sortField: CollectionSortField = .dateDrank
    var sortDirection: CollectionSortDirection = .descending

    var isActive: Bool {
        !statuses.isEmpty
            || buyAgain != nil
            || !flavourTagIDs.isEmpty
            || !editionTagIDs.isEmpty
            || !specialTagIDs.isEmpty
            || minimumRating > 0
            || dateDrankAfter != nil
            || dateDrankBefore != nil
            || favouritesOnly
    }

    // Sorting changes what the user sees even when no filtering criterion is selected.
    var hasAppliedCriteria: Bool {
        isActive
            || sortField != CollectionFilter().sortField
            || sortDirection != CollectionFilter().sortDirection
    }

    // The combined label keeps collection banners readable while the controls stay separate.
    var sortDescription: String {
        let directionLabel: String
        switch (sortField, sortDirection) {
        case (.name, .ascending): directionLabel = "A–Z"
        case (.name, .descending): directionLabel = "Z–A"
        case (.rating, .ascending): directionLabel = "Lowest"
        case (.rating, .descending): directionLabel = "Highest"
        case (_, .ascending): directionLabel = "Oldest"
        case (_, .descending): directionLabel = "Newest"
        }
        return "\(sortField.displayName) (\(directionLabel))"
    }

    var activeFilterCount: Int {
        var count = 0
        if !statuses.isEmpty { count += 1 }
        if buyAgain != nil { count += 1 }
        if !flavourTagIDs.isEmpty { count += 1 }
        if !editionTagIDs.isEmpty { count += 1 }
        if !specialTagIDs.isEmpty { count += 1 }
        if minimumRating > 0 { count += 1 }
        if dateDrankAfter != nil { count += 1 }
        if dateDrankBefore != nil { count += 1 }
        if favouritesOnly { count += 1 }
        return count
    }

    @MainActor
    func apply(to cans: [Can]) -> [Can] {
        // Every collection consumer now uses the same value-only evaluator as the detached grid
        // pipeline, preventing Random, match counts, and visible results from drifting apart.
        let backupIDCounts = Dictionary(grouping: cans, by: \.backupID).mapValues(\.count)
        let snapshots = cans.enumerated().map { indexedCan in
            CollectionSnapshot(
                indexedCan,
                backupIDCount: backupIDCounts[indexedCan.element.backupID, default: 0],
                brandSearchTerms: []
            )
        }
        return CollectionFilterSnapshot(self).apply(to: snapshots).compactMap { snapshot in
            cans.indices.contains(snapshot.sourceIndex) ? cans[snapshot.sourceIndex] : nil
        }
    }
}
