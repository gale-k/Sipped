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
    var status: CanStatus?
    var flavourTagIDs: Set<PersistentIdentifier> = []
    var editionTagIDs: Set<PersistentIdentifier> = []
    var minimumRating: Double = 0
    var dateBoughtAfter: Date? = nil
    var dateDrankAfter: Date? = nil
    var sortOrder: CollectionSortOrder = .dateAddedNewest

    var isActive: Bool {
        status != nil
            || !flavourTagIDs.isEmpty
            || !editionTagIDs.isEmpty
            || minimumRating > 0
            || dateBoughtAfter != nil
            || dateDrankAfter != nil
    }

    var activeFilterCount: Int {
        var count = 0
        if status != nil { count += 1 }
        if !flavourTagIDs.isEmpty { count += 1 }
        if !editionTagIDs.isEmpty { count += 1 }
        if minimumRating > 0 { count += 1 }
        if dateBoughtAfter != nil { count += 1 }
        if dateDrankAfter != nil { count += 1 }
        return count
    }

    func apply(to cans: [Can]) -> [Can] {
        let filtered = cans.filter { can in
            guard status == nil || can.status == status else { return false }
            if !flavourTagIDs.isEmpty {
                let ids = Set(can.flavourTags.map(\.persistentModelID))
                if ids.isDisjoint(with: flavourTagIDs) { return false }
            }
            if !editionTagIDs.isEmpty {
                let ids = Set(can.editionTags.map(\.persistentModelID))
                if ids.isDisjoint(with: editionTagIDs) { return false }
            }
            if minimumRating > 0, can.rating < minimumRating { return false }
            if let after = dateBoughtAfter {
                guard let dateBought = can.dateBought, dateBought >= after else { return false }
            }
            if let after = dateDrankAfter {
                guard let dateDrank = can.dateDrank, dateDrank >= after else { return false }
            }
            return true
        }
        return sortOrder.sort(filtered)
    }
}
