import Foundation
import Combine
import SwiftData

@MainActor
final class CollectionDerivedResults: ObservableObject {
    @Published private(set) var visibleCans: [Can] = []
    @Published private(set) var statusCounts: [CanStatus: Int] = [:]
    @Published private(set) var totalCount: Int = 0

    private var lastSignature: CollectionSignature?

    func update(cans: [Can], searchText: String, filter: CollectionFilter, dataSignature: Int) {
        let signature = CollectionSignature(searchText: searchText, filter: filter, dataSignature: dataSignature)
        guard signature != lastSignature else { return }
        lastSignature = signature

        let startedAt = CFAbsoluteTimeGetCurrent()
        totalCount = cans.count
        statusCounts = Dictionary(grouping: cans, by: \.status).mapValues(\.count)

        let trimmedSearch = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let searchedCans: [Can]
        if trimmedSearch.isEmpty {
            searchedCans = cans
        } else {
            let needle = trimmedSearch.localizedLowercase
            // Search strings are built once for this recompute instead of inside multiple body reads.
            searchedCans = cans.filter { searchableText(for: $0).contains(needle) }
        }

        visibleCans = filter.apply(to: searchedCans)

        #if DEBUG
        let duration = (CFAbsoluteTimeGetCurrent() - startedAt) * 1000
        if duration > 4 {
            print("CollectionDerivedResults recomputed \(visibleCans.count)/\(cans.count) cans in \(String(format: "%.1f", duration))ms")
        }
        #endif
    }

    private func searchableText(for can: Can) -> String {
        ([can.name, can.notes]
            + can.flavourTags.map(\.name)
            + can.editionTags.map(\.name)
            + can.specialTags.map(\.name)
            + [can.occasionTag?.rawValue, can.moodTag?.rawValue].compactMap { $0 }
        )
        .joined(separator: " ")
        .localizedLowercase
    }
}

private struct CollectionSignature: Equatable {
    let searchText: String
    let filter: CollectionFilter
    let dataSignature: Int
}
