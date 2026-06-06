import Foundation
import SwiftData

struct StatsPreloadSnapshot {
    let ratingHistogram: [RatingBucket]
    let ratedCanIDsByRating: [Double: [PersistentIdentifier]]
    let calendarCountsByDay: [Date: Int]
    let calendarCanIDsByDay: [Date: [PersistentIdentifier]]
    let calendarEarliestYear: Int
}

enum StatsPreloadCache {
    // This cache is intentionally process-local: launch warmup fills it before RootView appears,
    // then the first default Stats screen can paint from already-computed values.
    private static var snapshot: StatsPreloadSnapshot?

    static func store(_ snapshot: StatsPreloadSnapshot) {
        self.snapshot = snapshot
    }

    static func currentSnapshot() -> StatsPreloadSnapshot? {
        snapshot
    }
}
