import Foundation
import SwiftData

// The field and direction are separate so the filter sheet can present one concise
// sort picker plus a dedicated direction button instead of duplicating every option.
enum CollectionSortField: String, CaseIterable, Identifiable {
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

    func sort(_ cans: [Can], direction: CollectionSortDirection) -> [Can] {
        switch self {
        case .dateDrank:
            return sortByOptionalDate(cans, date: { $0.dateDrank }, newestFirst: direction == .descending)
        case .dateBought:
            return sortByOptionalDate(cans, date: { $0.displayDateBought }, newestFirst: direction == .descending)
        case .name:
            return cans.sorted {
                let comparison = $0.name.localizedCaseInsensitiveCompare($1.name)
                return direction == .ascending ? comparison == .orderedAscending : comparison == .orderedDescending
            }
        case .rating:
            // Keep the app's richer tie-breakers for the familiar highest-rated order.
            return direction == .descending
                ? cans.sorted(by: Can.topRatedPrecedes)
                : cans.sorted {
                    if $0.rating == $1.rating {
                        return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                    }
                    return $0.rating < $1.rating
                }
        }
    }

    private func sortByOptionalDate(_ cans: [Can], date: (Can) -> Date?, newestFirst: Bool) -> [Can] {
        cans.sorted { lhs, rhs in
            let lhsDate = date(lhs)
            let rhsDate = date(rhs)
            switch (lhsDate, rhsDate) {
            case let (lhsDate?, rhsDate?):
                if lhsDate == rhsDate {
                    return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
                }
                return newestFirst ? lhsDate > rhsDate : lhsDate < rhsDate
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            case (nil, nil):
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        }
    }
}

// Ascending means oldest, A–Z, or lowest rating; descending means newest,
// Z–A, or highest rating, depending on the selected field.
enum CollectionSortDirection: String, CaseIterable {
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

    func apply(to cans: [Can]) -> [Can] {
        let filtered = cans.filter { can in
            if favouritesOnly, !can.isFavourite { return false }
            if !statuses.isEmpty, !statuses.contains(can.status) { return false }
            guard buyAgain == nil || can.buyAgain == buyAgain else { return false }
            if !flavourTagIDs.isEmpty {
                let ids = Set(can.flavourTags.map(\.persistentModelID))
                if tagMatchAll {
                    if !flavourTagIDs.isSubset(of: ids) { return false }
                } else {
                    if ids.isDisjoint(with: flavourTagIDs) { return false }
                }
            }
            if !editionTagIDs.isEmpty {
                let ids = Set(can.editionTags.map(\.persistentModelID))
                if tagMatchAll {
                    if !editionTagIDs.isSubset(of: ids) { return false }
                } else {
                    if ids.isDisjoint(with: editionTagIDs) { return false }
                }
            }
            if !specialTagIDs.isEmpty {
                let ids = Set(can.specialTags.map(\.persistentModelID))
                if tagMatchAll {
                    if !specialTagIDs.isSubset(of: ids) { return false }
                } else {
                    if ids.isDisjoint(with: specialTagIDs) { return false }
                }
            }
            if minimumRating > 0, can.rating < minimumRating { return false }
            if let after = dateDrankAfter {
                guard let dateDrank = can.dateDrank, dateDrank >= after else { return false }
            }
            if let before = dateDrankBefore {
                // Treat "before" as inclusive of the selected calendar day, even when a
                // drink was logged later than midnight on that date.
                let calendar = Calendar.current
                let nextDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: before)) ?? before
                guard let dateDrank = can.dateDrank, dateDrank < nextDay else { return false }
            }
            return true
        }
        return sortField.sort(filtered, direction: sortDirection)
    }
}
