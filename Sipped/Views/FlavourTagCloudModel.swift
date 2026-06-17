import Foundation
import SwiftData

enum FlavourTagCloudMode: String, CaseIterable, Identifiable {
    case collection
    case sipped
    case recent

    var id: String { rawValue }

    var title: String {
        switch self {
        case .collection: "Collection"
        case .sipped: "Sipped"
        case .recent: "Recent"
        }
    }

    var emptyMessage: String {
        switch self {
        case .collection: "No flavour tags yet"
        case .sipped: "No sipped flavour tags yet"
        case .recent: "No recent flavour tags yet"
        }
    }
}

enum FlavourTagCloudDisplayStyle: String, CaseIterable, Identifiable {
    case chips
    case wordCloud

    static let storageKey = "flavourTagCloudDisplayStyle"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .chips: "Chips"
        case .wordCloud: "Word Cloud"
        }
    }
}

struct FlavourTagCloudItem: Identifiable {
    let name: String
    let count: Int
    let matchingCanIDs: Set<PersistentIdentifier>
    let prominence: Double

    var id: String { name }
}

enum FlavourTagCloudCalculator {
    static func items(
        for mode: FlavourTagCloudMode,
        cans: [Can],
        now: Date = .now,
        calendar: Calendar = .current
    ) -> [FlavourTagCloudItem] {
        let sourceCans = filteredSourceCans(for: mode, cans: cans, now: now, calendar: calendar)
        var countsByName: [String: Int] = [:]
        var canIDsByName: [String: Set<PersistentIdentifier>] = [:]

        for can in sourceCans {
            // A Set prevents a single drink from counting the same flavour twice if duplicate tags ever exist.
            let uniqueTagNames = Set(can.flavourTags.map(\.name).map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }.filter { !$0.isEmpty })
            for tagName in uniqueTagNames {
                countsByName[tagName, default: 0] += 1
                canIDsByName[tagName, default: []].insert(can.persistentModelID)
            }
        }

        guard let maxCount = countsByName.values.max(), maxCount > 0 else { return [] }
        let minCount = countsByName.values.min() ?? maxCount
        let countRange = max(maxCount - minCount, 1)

        return countsByName.map { name, count in
            let relative = Double(count - minCount) / Double(countRange)
            return FlavourTagCloudItem(
                name: name,
                count: count,
                matchingCanIDs: canIDsByName[name, default: []],
                prominence: relative
            )
        }
        .sorted {
            if $0.count == $1.count {
                return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            return $0.count > $1.count
        }
    }

    static func matchingCans(for item: FlavourTagCloudItem, in cans: [Can]) -> [Can] {
        cans
            .filter { item.matchingCanIDs.contains($0.persistentModelID) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func filteredSourceCans(
        for mode: FlavourTagCloudMode,
        cans: [Can],
        now: Date,
        calendar: Calendar
    ) -> [Can] {
        switch mode {
        case .collection:
            return cans
        case .sipped:
            return cans.filter { $0.status == .drank }
        case .recent:
            let start = calendar.date(byAdding: .day, value: -30, to: now) ?? now
            return cans.filter { can in
                guard can.status == .drank, let dateDrank = can.dateDrank else { return false }
                return dateDrank >= start && dateDrank <= now
            }
        }
    }
}
