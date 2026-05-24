import Foundation
import SwiftData

enum CollectionSortOrder: String, CaseIterable, Identifiable {
    case dateAddedNewest
    case dateAddedOldest
    case nameAZ
    case nameZA
    case ratingHighest
    case ratingLowest

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .dateAddedNewest: "Newest first"
        case .dateAddedOldest: "Oldest first"
        case .nameAZ: "Name (A–Z)"
        case .nameZA: "Name (Z–A)"
        case .ratingHighest: "Highest rated"
        case .ratingLowest: "Lowest rated"
        }
    }

    func sort(_ cans: [Can]) -> [Can] {
        switch self {
        case .dateAddedNewest: return cans.sorted { $0.dateAdded > $1.dateAdded }
        case .dateAddedOldest: return cans.sorted { $0.dateAdded < $1.dateAdded }
        case .nameAZ: return cans.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .nameZA: return cans.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedDescending }
        case .ratingHighest: return cans.sorted { $0.rating > $1.rating }
        case .ratingLowest: return cans.sorted { $0.rating < $1.rating }
        }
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
    var sortOrder: CollectionSortOrder = .dateAddedNewest

    var isActive: Bool {
        !statuses.isEmpty
            || buyAgain != nil
            || !flavourTagIDs.isEmpty
            || !editionTagIDs.isEmpty
            || !specialTagIDs.isEmpty
            || minimumRating > 0
            || dateDrankAfter != nil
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
        return count
    }

    func apply(to cans: [Can]) -> [Can] {
        let filtered = cans.filter { can in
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
            return true
        }
        return sortOrder.sort(filtered)
    }
}
