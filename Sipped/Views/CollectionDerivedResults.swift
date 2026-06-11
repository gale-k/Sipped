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
        let snapshot = cans.map(CollectionSnapshot.init)

        pendingUpdateTask = Task(priority: .userInitiated) { [signature] in
            // Do the heavier filtering work off the main thread, then publish the finished result in one
            // shot so the first collection frame can stay responsive while the data settles.
            let startedAt = CFAbsoluteTimeGetCurrent()
            let computed = Self.compute(snapshot: snapshot, searchText: searchText, filter: filter)

            await MainActor.run {
                guard !Task.isCancelled, self.lastSignature == signature else { return }
                totalCount = computed.totalCount
                statusCounts = computed.statusCounts
                visibleCans = computed.visibleCans

                #if DEBUG
                let duration = (CFAbsoluteTimeGetCurrent() - startedAt) * 1000
                if duration > 4 {
                    print("CollectionDerivedResults recomputed \(visibleCans.count)/\(cans.count) cans in \(String(format: "%.1f", duration))ms")
                }
                #endif
            }
        }
    }

    private static func compute(snapshot: [CollectionSnapshot], searchText: String, filter: CollectionFilter) -> CollectionComputation {
        let totalCount = snapshot.count
        let statusCounts = Dictionary(grouping: snapshot, by: \.status).mapValues(\.count)
        let trimmedSearch = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let searched = trimmedSearch.isEmpty
            ? snapshot
            : snapshot.filter { $0.searchableText.contains(trimmedSearch.localizedLowercase) }
        let visibleCans = filter.apply(to: searched.map(\.can))
        return CollectionComputation(totalCount: totalCount, statusCounts: statusCounts, visibleCans: visibleCans)
    }
}

private struct CollectionSignature: Equatable {
    let searchText: String
    let filter: CollectionFilter
    let dataSignature: Int
}

private struct CollectionSnapshot {
    let can: Can
    let status: CanStatus
    let searchableText: String

    init(_ can: Can) {
        self.can = can
        self.status = can.status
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

private struct CollectionComputation {
    let totalCount: Int
    let statusCounts: [CanStatus: Int]
    let visibleCans: [Can]
}
